# -*- coding: utf-8 -*-
"""Автотести основної логіки конвертера (Python 3.8+, лише стандартна бібліотека).

Що перевіряють: рецепти ffmpeg і правила розпізнавання помилок беруться ПРЯМО з bin/convert.ps1,
а потім проганяються на справжньому ffmpeg на «складних» файлах: непарна роздільність, без звуку,
без відео, битий файл, кирилиця/пробіли/дужки в шляху, HDR, зміна роздільності.

Запуск:  python tests/test_core.py            (ffmpeg і ffprobe беруться з bin/ або з PATH)
         FFMPEG=/шлях/ffmpeg FFPROBE=/шлях/ffprobe python tests/test_core.py
"""
import json, os, re, shutil, subprocess, sys, tempfile, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
PS1 = os.path.join(ROOT, 'bin', 'convert.ps1')
with open(PS1, encoding='utf-8-sig') as _f:
    SRC = _f.read()


def find_tool(name, env):
    if os.environ.get(env):
        return os.environ[env]
    for cand in (os.path.join(ROOT, 'bin', name + '.exe'), os.path.join(ROOT, 'bin', name)):
        if os.path.isfile(cand) and os.access(cand, os.X_OK) and (os.name == 'nt' or not cand.endswith('.exe')):
            return cand
    return shutil.which(name)


FF = find_tool('ffmpeg', 'FFMPEG')
FP = find_tool('ffprobe', 'FFPROBE')


# ---------- значення, витягнуті з convert.ps1 ----------
def ps_func(name):
    m = re.search(r'^function ' + re.escape(name) + r'\b.*?^\}', SRC, re.S | re.M)
    assert m, name
    return m.group(0)


LANG = os.path.join(ROOT, 'lang')
def lang(code):
    with open(os.path.join(LANG, code + '.json'), encoding='utf-8') as f:
        return json.load(f)
UK = lang('uk')

def friendly_rules():
    body = ps_func('Friendly-Error')
    rules = [(p, UK[k]) for p, k in re.findall(r"if \(\$t -match '([^']*)'\) \{ return \(T '([\w.]+)'\) \}", body)]
    default = UK[re.findall(r"return \(T '([\w.]+)'\)\s*\}\s*$", body)[-1]]
    assert len(rules) >= 8, rules
    return rules, default


def friendly_error(text):
    rules, default = friendly_rules()
    for pat, msg in rules:
        if re.search(pat, text, re.I):      # -match у PowerShell не чутливий до регістру
            return msg
    return default


def even_scale():
    return re.search(r"\$scale = '(scale=trunc\(iw/2\)\*2:trunc\(ih/2\)\*2,)'", SRC).group(1)


def res_scale(h):
    s = re.search(r'\$scale = "(scale=\'if\(gte.*?,)"', SRC).group(1)
    return s.replace('$h', str(h))


def hdr_chain():
    return re.search(r"\$tm = @\('(zscale=[^']*)'", SRC).group(1)


def ext_list():
    return re.findall(r"'(\.[a-z0-9]+)'", re.search(r"\$script:exts = (.*)", SRC).group(1))


# ---------- допоміжне ----------
def run(args, timeout=120):
    p = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
    return p.returncode, p.stdout.decode('utf-8', 'replace'), p.stderr.decode('utf-8', 'replace')


def probe(path):
    rc, out, _ = run([FP, '-v', 'error', '-show_entries', 'stream=codec_type,codec_name,width,height', '-of', 'json', path])
    return json.loads(out or '{}').get('streams', [])


def make(path, size='320x240', audio=True, codec='libx265', extra=()):
    args = [FF, '-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=s=%s:r=25:d=1' % size]
    if audio:
        args += ['-f', 'lavfi', '-i', 'sine=f=440:d=1', '-c:a', 'aac']
    args += ['-c:v', codec, '-pix_fmt', 'yuv420p'] + list(extra) + ['-shortest', path]
    rc, _, err = run(args)
    assert rc == 0, err
    return path


def convert(src, dst, vf='format=yuv420p', audio_copy=True):
    """Та сама команда, яку складає Build-Job (x264-спроба)."""
    args = [FF, '-hide_banner', '-nostdin', '-y', '-loglevel', 'error', '-nostats', '-progress', 'pipe:1', '-i', src,
            '-map', '0:v:0', '-map', '0:a?', '-map_metadata', '0', '-fps_mode', 'passthrough',
            '-vf', vf, '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '23']
    args += ['-c:a', 'copy'] if audio_copy else ['-c:a', 'aac', '-b:a', '192k']
    args += ['-movflags', '+faststart+use_metadata_tags', '-f', 'mp4', dst]
    return run(args)


@unittest.skipUnless(FF and FP, 'ffmpeg/ffprobe не знайдено')
class FfmpegRecipes(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.mkdtemp(prefix='kh264-test-')

    def tearDown(self):
        shutil.rmtree(self.d, ignore_errors=True)

    def p(self, name):
        return os.path.join(self.d, name)

    def test_regular_hevc(self):
        src = make(self.p('a.mp4'))
        rc, out, err = convert(src, self.p('a_x264.mp4'))
        self.assertEqual(rc, 0, err)
        self.assertIn('progress=end', out)
        self.assertEqual(probe(self.p('a_x264.mp4'))[0]['codec_name'], 'h264')

    def test_odd_resolution_needs_even_scale(self):
        src = make(self.p('odd.mp4'), size='321x241', codec='libx264', extra=['-pix_fmt', 'yuv444p'])
        # старі збірки ffmpeg без виправлення падають з «not divisible by 2»; нові можуть впоратись самі —
        # у будь-якому разі з виправленням результат має бути парним
        rc, _, err = convert(src, self.p('ok.mp4'), vf=even_scale() + 'format=yuv420p')
        self.assertEqual(rc, 0, err)
        v = [s for s in probe(self.p('ok.mp4')) if s['codec_type'] == 'video'][0]
        self.assertEqual((v['width'], v['height']), (320, 240))

    def test_no_audio(self):
        src = make(self.p('mute.mp4'), audio=False)
        rc, _, err = convert(src, self.p('mute_x264.mp4'))
        self.assertEqual(rc, 0, err)
        self.assertEqual([s['codec_type'] for s in probe(self.p('mute_x264.mp4'))], ['video'])

    def test_audio_only_is_not_video(self):
        src = self.p('sound.m4a')
        rc, _, err = run([FF, '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'sine=d=1', '-c:a', 'aac', src])
        self.assertEqual(rc, 0, err)
        self.assertEqual([s['codec_type'] for s in probe(src)], ['audio'])   # Prober: VCodec порожній -> «не відео»

    def test_broken_file(self):
        src = self.p('broken.mp4')
        good = make(self.p('g.mp4'))
        with open(good, 'rb') as f:
            data = f.read()
        with open(src, 'wb') as f:
            f.write(data[: len(data) // 3])            # недокопійований файл (без moov)
        self.assertEqual(probe(src), [])
        rc, _, err = convert(src, self.p('x.mp4'))
        self.assertNotEqual(rc, 0)
        self.assertEqual(friendly_error(err), 'Файл пошкоджений або недописаний.')

    def test_garbage_file(self):
        src = self.p('notvideo.mp4')
        with open(src, 'wb') as f:
            f.write(os.urandom(4096))
        rc, _, err = convert(src, self.p('x.mp4'))
        self.assertNotEqual(rc, 0)
        self.assertEqual(friendly_error(err), 'Файл пошкоджений або недописаний.')

    def test_unicode_spaces_brackets_path(self):
        sub = self.p('Відео з телефону [2024] (копія) 100%')
        os.makedirs(sub)
        src = make(os.path.join(sub, 'Мамин день народження #1 [HD].mov'))
        dst = os.path.join(sub, '.tmp_Мамин день народження #1 [HD]_x264.mov')
        rc, _, err = convert(src, dst)
        self.assertEqual(rc, 0, err)
        self.assertTrue(os.path.getsize(dst) > 0)

    def test_resolution_720_landscape_and_portrait(self):
        for size, want in (('1280x720', (1280, 720)), ('1920x1080', (1280, 720)), ('1080x1920', (720, 1280)), ('853x480', (852, 480))):
            src = make(self.p('r%s.mp4' % size), size=size)
            dst = self.p('r%s_x264.mp4' % size)
            rc, _, err = convert(src, dst, vf=res_scale(720) + 'format=yuv420p')
            self.assertEqual(rc, 0, '%s: %s' % (size, err))
            v = [s for s in probe(dst) if s['codec_type'] == 'video'][0]
            self.assertEqual((v['width'], v['height']), want, size)

    def test_hdr_hlg_to_sdr(self):
        # HLG як з iPhone: 10 біт, BT.2020, мітки записані у відеопотік
        src = self.p('hlg.mp4')
        rc, _, err = run([FF, '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=s=640x360:r=25:d=1',
                          '-vf', 'setparams=color_primaries=bt2020:color_trc=arib-std-b67:colorspace=bt2020nc:range=tv,format=yuv420p10le',
                          '-c:v', 'libx265', '-x265-params', 'log-level=error:colorprim=bt2020:transfer=arib-std-b67:colormatrix=bt2020nc', src])
        self.assertEqual(rc, 0, err)
        rc, _, err = run([FF, '-hide_banner', '-filters'])
        if 'zscale' not in _ + err and ' zscale ' not in _:
            self.skipTest('у цій збірці ffmpeg немає zscale')
        rc, _, err = convert(src, self.p('hlg_x264.mp4'), vf=hdr_chain() + 'format=yuv420p')
        self.assertEqual(rc, 0, err)
        v = [s for s in probe(self.p('hlg_x264.mp4')) if s['codec_type'] == 'video'][0]
        self.assertEqual(v['codec_name'], 'h264')

    def test_pcm_audio_copy_into_mp4_falls_back(self):
        src = self.p('pcm.mov')
        rc, _, err = run([FF, '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=s=320x240:d=1', '-f', 'lavfi', '-i', 'sine=d=1',
                          '-c:v', 'libx265', '-c:a', 'pcm_s16le', '-shortest', src])
        self.assertEqual(rc, 0, err)
        # старі ffmpeg не кладуть PCM у MP4 — тому в програмі є друга спроба з AAC; вона мусить працювати завжди
        rc, _, err = convert(src, self.p('pcm_aac.mp4'), audio_copy=False)
        self.assertEqual(rc, 0, err)


class Rules(unittest.TestCase):
    """Логіка без ffmpeg: розпізнавання помилок, розширення, безпечні шляхи."""

    def test_friendly_errors(self):
        cases = {
            'av_interleaved_write_frame(): No space left on device': 'Закінчилося місце',
            'Error opening output file: Permission denied': 'Немає доступу',
            'The process cannot access the file because it is being used by another process.': 'відкритий в іншій програмі',
            'moov atom not found': 'пошкоджений',
            'width not divisible by 2 (321x241)': 'Незвична роздільність',
            'Unrecognized option \'fps_mode\'.': 'застаріла',
            'something unexpected': 'Не вдалося сконвертувати',
        }
        for text, want in cases.items():
            self.assertIn(want, friendly_error(text), text)

    def test_extensions_include_common_formats(self):
        exts = ext_list()
        for e in ('.mov', '.mp4', '.mkv', '.m4v', '.avi', '.mts', '.3gp', '.webm', '.ts'):
            self.assertIn(e, exts)

    def test_no_wildcard_path_cmdlets(self):
        # Move-Item/Copy-Item/New-Item -Path тлумачать [ ] як шаблон — у програмі мають бути лише безпечні виклики
        for bad in ('Move-Item', 'Copy-Item', 'New-Item -ItemType Directory -Force -Path $outDir'):
            self.assertNotIn(bad, SRC)
        self.assertIsNone(re.search(r'Remove-Item (?!-LiteralPath)', SRC))

    def test_no_personal_paths(self):
        files = [PS1, os.path.join(ROOT, 'bin', 'kit.cs'), os.path.join(ROOT, 'tools', 'launcher.c'),
                 os.path.join(ROOT, 'tools', 'mkexe.py'), os.path.join(ROOT, 'installer', 'Konvi.iss')]
        files += [os.path.join(ROOT, 'lang', f) for f in os.listdir(os.path.join(ROOT, 'lang')) if f.endswith('.json')]
        for f in files:
            with open(f, encoding='utf-8-sig') as fh:
                t = fh.read()
            # абсолютні шляхи до чиєїсь домашньої папки та адреси пошти
            self.assertIsNone(re.search(r'/Users/|/home/|C:\\\\Users\\\\[A-Za-z]|[\w.+-]+@[\w-]+\.(com|net|org|ua)', t), f)

    def test_all_exits_return_zero(self):
        self.assertIsNone(re.search(r'\bexit\b(?! 0)', re.sub(r'#.*', '', SRC)))

    def test_single_bom(self):
        # PowerShell 2.0 потребує BOM, але рівно один: другий стає невидимим символом у тексті скрипту
        for f in (PS1, os.path.join(ROOT, 'bin', 'kit.cs')):
            with open(f, 'rb') as fh:
                head = fh.read(6)
            self.assertTrue(head.startswith(b'\xef\xbb\xbf') and not head.startswith(b'\xef\xbb\xbf' * 2), f)

    def test_fps_mode_has_fallback(self):
        self.assertIn("'-vsync', 'passthrough'", SRC)
        self.assertIn('$script:syncOpt', ps_func('Build-Job'))


class Languages(unittest.TestCase):
    """Файли перекладів: усі ключі є, заготовки {0} збігаються, множина має правильну кількість форм."""

    def test_all_languages_complete(self):
        for code in ('en', 'pl'):
            d = lang(code)
            self.assertEqual(set(d), set(UK), code)
            for k, v in UK.items():
                self.assertEqual(sorted(re.findall(r'\{\d[^}]*\}', v)), sorted(re.findall(r'\{\d[^}]*\}', d[k])), code + ' ' + k)
                self.assertTrue(d[k].strip(), code + ' ' + k)

    def test_plural_forms(self):
        for code, n in (('uk', 3), ('pl', 3), ('en', 3)):
            d = lang(code)
            for k in [k for k in d if k.startswith('pl.')]:
                self.assertEqual(len(d[k].split('|')), n, code + ' ' + k)

    def test_every_key_used_exists(self):
        with open(os.path.join(ROOT, 'bin', 'kit.cs'), encoding='utf-8-sig') as f:
            kit = f.read()
        used = set(re.findall(r"\(T '([\w.]+)'\)", SRC)) | set(re.findall(r'L\.T\("([\w.]+)"\)', kit))
        self.assertEqual(sorted(used - set(UK)), [])

    def test_no_cyrillic_left_in_code(self):
        code = '\n'.join(l for l in SRC.split('\n') if not l.lstrip().startswith('#'))
        code = re.sub(r"-match '[^']*'", '', code)
        code = re.sub(r'\s#\s.*', '', code)
        left = [l for l in code.split('\n') if re.search('[А-Яа-яІіЇїЄє]', l) and 'Could not prepare' not in l]
        self.assertEqual(left, [])


if __name__ == '__main__':
    print('ffmpeg:', FF, '| ffprobe:', FP)
    unittest.main(verbosity=2)
