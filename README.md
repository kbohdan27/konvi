<p align="center"><img src="website/img/banner-uk.png" alt="Konvi" width="720"></p>

<p align="center"><b>Konvi</b> — конвертер відео H.265 (HEVC) → H.264 для Windows і macOS.<br>
Офлайн, без реклами, без втрати якості. · <a href="#english">English below</a></p>

---

## Українською

Телефони знімають у H.265 (HEVC), а старі ноутбуки, телевізори, Windows 7 і багато програм такі відео не відкривають. Konvi перетворює їх у H.264, який відтворюється всюди.

### Можливості
- **Без помітної втрати якості** — програма аналізує кожне відео й сама підбирає якість (CRF); можна налаштувати вручну.
- **Пакетно** — десятки й сотні файлів за раз; порядок, назви й дати зйомки зберігаються.
- **Перетягни й працюй** — кинь відео або цілу папку у вікно; файли можна додавати під час конвертації.
- **Показує час** — скільки залишилось для файлу й для всієї черги.
- **Відеокарта або процесор** — сама вибирає найшвидше (NVIDIA, Intel, AMD) і перевіряє, що результат коректний.
- **HDR і 10-біт** — перетворює у звичайний SDR, щоб кольори не були «вицвілі».
- **Повністю локально** — відео нікуди не відправляються. Інтернет потрібен лише для необов’язкової перевірки оновлень.
- **Мови:** українська, English, polski — перемикається одразу, без перезапуску.
- **Windows 7, 8, 10, 11** (64-біт) і **macOS 12+** (Apple Silicon та Intel).

### Як виглядає
| | |
|---|---|
| ![Черга](website/img/ui-main-uk.png) | ![Порожнє вікно](website/img/ui-empty-uk.png) |

<sub>Ілюстрації інтерфейсу.</sub>

### Встановлення
**Windows** — завантаж з [Releases](../../releases/latest):
- `Konvi-1.0.0-setup.exe` — установник (ярлик на робочому столі, меню «Пуск», видалення через «Програми»). Права адміністратора не потрібні.
- `Konvi-1.0.0-windows-portable.zip` — без установлення: розпакуй будь-куди й запусти `Konvi.exe`.

Windows 7: потрібен SP1 і .NET Framework 3.5 (зазвичай уже є). Якщо Windows попередить «Захист Windows» — «Докладніше» → «Виконати однаково» (програма не підписана платним сертифікатом).

**macOS** — `Konvi-1.0.0-mac.zip`: розпакуй, перенеси `Konvi.app` у «Програми». Перший запуск: правий клік → «Відкрити» → «Відкрити».

### Вимоги
| | Windows | macOS |
|---|---|---|
| Система | 7 SP1 / 8 / 10 / 11, 64-біт | 12 Monterey і новіше |
| Інше | PowerShell 2.0+ і .NET 3.5+ (вбудовані) | — |
| Місце | ~250 МБ + місце під відео | ~330 МБ |

### ffmpeg
Конвертацію виконує [FFmpeg](https://ffmpeg.org) — він **уже є в готових пакетах** з Releases, нічого окремо качати не треба.
У репозиторії бінарників немає (вони більші за 100 МБ). Якщо збираєш сам:
- **Windows:** https://www.gyan.dev/ffmpeg/builds/ → *ffmpeg-release-essentials.zip* → поклади `ffmpeg.exe` і `ffprobe.exe` у `windows/bin/`.
- **macOS:** https://ffmpeg.martin-riedl.de → *ffmpeg* і *ffprobe* (release, universal або для свого процесора) → у `mac/ffmpeg-bin/`, потім `mac/source/build.sh`.

### Приватність
Konvi нічого не надсилає. Єдиний мережевий запит — перевірка нової версії на GitHub (`api.github.com`) під час запуску; вимикається в «Налаштування → Додатково».

### Як додати нову мову
1. Скопіюй `windows/lang/en.json` → наприклад `de.json` (код мови — 2 латинські літери).
2. Переклади значення, ключі не чіпай. `{0}`, `{1}` — місця для чисел/назв, їх треба зберегти.
3. `lang.name` — назва мови нею самою (`Deutsch`). Форми множини: `pl.files`, `pl.videos`, `pl.tracks` — через `|` (одна|кілька|багато).
4. Збережи як UTF-8. Мова одразу з’явиться в «Налаштування → Вигляд → Мова інтерфейсу».
5. Щоб вона вмикалась автоматично за мовою системи і була в установнику — додай її в `L.SystemLang()` у `windows/bin/kit.cs` і рядок у `[Languages]` в `windows/installer/Konvi.iss`.
6. Перевір: `python3 windows/tests/test_core.py` (тест перевіряє, що всі ключі на місці).

### Структура
```
windows/   Konvi.exe, bin/ (convert.ps1, kit.cs), lang/, installer/, tests/, tools/
mac/       source/ (main.swift, convert.sh, build.sh)
website/   сайт для GitHub Pages
```

### Ліцензія
Код Konvi — [MIT](LICENSE), © 2026 Bohdan K. FFmpeg у пакетах — GNU GPL v3, див. [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

**Розробник: Bohdan K.**

---

<a id="english"></a>
## English

<p align="center"><img src="website/img/banner-en.png" alt="Konvi" width="720"></p>

Phones record video in H.265 (HEVC), but older laptops, TVs, Windows 7 and many apps can’t play it. Konvi converts those videos to H.264, which plays everywhere.

### Features
- **No visible quality loss** — Konvi analyzes each video and picks the quality (CRF) itself; manual mode is available.
- **Batch conversion** — dozens or hundreds of files at once; order, names and recording dates are kept.
- **Drag and drop** — drop videos or a whole folder onto the window; you can add files while it’s converting.
- **Time left** — for the current file and the whole queue.
- **GPU or CPU** — picks the fastest encoder (NVIDIA, Intel, AMD) and checks that its output is correct.
- **HDR and 10-bit** — converted to regular SDR so colors don’t look washed out.
- **Fully local** — your videos never leave the computer. Internet is only used for the optional update check.
- **Languages:** Ukrainian, English, Polish — switch instantly, no restart.
- **Windows 7, 8, 10, 11** (64-bit) and **macOS 12+** (Apple Silicon and Intel).

### Screenshots
| | |
|---|---|
| ![Queue](website/img/ui-main-en.png) | ![Empty window](website/img/ui-empty-en.png) |

<sub>Interface illustrations.</sub>

### Installation
**Windows** — download from [Releases](../../releases/latest):
- `Konvi-1.0.0-setup.exe` — installer (desktop and Start menu shortcuts, uninstall from “Apps”). No administrator rights needed. Languages: Ukrainian, English, Polish.
- `Konvi-1.0.0-windows-portable.zip` — no installation: unzip anywhere and run `Konvi.exe`.

Windows 7 needs SP1 and .NET Framework 3.5 (usually already there). If “Windows protected your PC” appears, click “More info” → “Run anyway” (the app isn’t signed with a paid certificate).

**macOS** — `Konvi-1.0.0-mac.zip`: unzip and move `Konvi.app` to Applications. First launch: right-click → Open → Open.

### Requirements
| | Windows | macOS |
|---|---|---|
| OS | 7 SP1 / 8 / 10 / 11, 64-bit | 12 Monterey or newer |
| Other | PowerShell 2.0+ and .NET 3.5+ (built in) | — |
| Disk | ~250 MB plus space for videos | ~330 MB |

### FFmpeg
The conversion itself is done by [FFmpeg](https://ffmpeg.org). It is **already included in the release packages**, so there’s nothing extra to download.
The repository doesn’t contain the binaries (they are over 100 MB). If you build Konvi yourself:
- **Windows:** https://www.gyan.dev/ffmpeg/builds/ → *ffmpeg-release-essentials.zip* → put `ffmpeg.exe` and `ffprobe.exe` into `windows/bin/`.
- **macOS:** https://ffmpeg.martin-riedl.de → *ffmpeg* and *ffprobe* (release build) → into `mac/ffmpeg-bin/`, then run `mac/source/build.sh`.

### Privacy
Konvi sends nothing anywhere. The only network request is a check for a new version on GitHub (`api.github.com`) at startup; turn it off in Settings → Advanced.

### Adding a language
1. Copy `windows/lang/en.json` to e.g. `de.json` (two-letter language code).
2. Translate the values, keep the keys. Keep `{0}`, `{1}` placeholders.
3. `lang.name` is the language’s own name (`Deutsch`). Plural forms `pl.files`, `pl.videos`, `pl.tracks` are separated by `|` (one|few|many).
4. Save as UTF-8. The language appears right away in Settings → Appearance → Language.
5. For automatic detection and the installer, add it to `L.SystemLang()` in `windows/bin/kit.cs` and to `[Languages]` in `windows/installer/Konvi.iss`.
6. Check with `python3 windows/tests/test_core.py` (it verifies that every key is present).

### Building
- Windows launcher: `windows/tools/launcher.c` + `mkexe.py` (see comments in the files). The UI itself is `windows/bin/convert.ps1` + `kit.cs`, compiled on the user’s PC by the built-in .NET.
- Installer: `windows/installer/build-installer.bat` (Inno Setup 6).
- macOS: `mac/source/build.sh` (Xcode Command Line Tools).

### License
Konvi code is [MIT](LICENSE), © 2026 Bohdan K. FFmpeg in the packages is GNU GPL v3, see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

**Developer: Bohdan K.**
