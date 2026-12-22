import struct, zlib, sys, math

# ---------------- Іконка: з готового .ico (branding/icon.ico — 16, 24, 32, 48, 64, 128, 256 px) ----------------
# виклик: python mkexe.py launcher.obj Konvi.exe icon.ico
icodata = open(sys.argv[3], 'rb').read()
_, _, n = struct.unpack_from('<HHH', icodata, 0)
images = []
for k in range(n):
    w, h, _, _, _, _, sz, off = struct.unpack_from('<BBBBHHII', icodata, 6 + 16 * k)
    images.append((w or 256, icodata[off:off + sz]))

# ---------------- COFF ----------------
obj = open(sys.argv[1], 'rb').read()
machine, nsec, _, symptr, nsym, optsz, _ = struct.unpack_from('<HHIIIHH', obj, 0)
assert machine == 0x14c
strtab = symptr + nsym * 18
def name8(b):
    if b[:4] == b'\0\0\0\0':
        o = struct.unpack('<I', b[4:8])[0]; e = obj.index(b'\0', strtab + o); return obj[strtab + o:e].decode()
    return b.rstrip(b'\0').decode()
secs = []
for i in range(nsec):
    o = 20 + optsz + i * 40
    nm = name8(obj[o:o + 8]); vs, va, sz, ptr, rptr, _, nrel, _, ch = struct.unpack_from('<IIIIIIHHI', obj, o + 8)
    secs.append(dict(name=nm, size=sz, ptr=ptr, rptr=rptr, nrel=nrel, ch=ch))
syms = []; i = 0
while i < nsym:
    o = symptr + i * 18
    nm = name8(obj[o:o + 8]); val, sec, typ, scl, naux = struct.unpack_from('<IhHBB', obj, o + 8)
    syms.append(dict(name=nm, val=val, sec=sec, scl=scl))
    for _ in range(naux): syms.append(None)
    i += 1 + naux

# ---------------- Розкладка ----------------
BASE = 0x400000; SALIGN = 0x1000; FALIGN = 0x200
def al(x, a): return (x + a - 1) // a * a
groups = {'.text': [], '.rdata': [], '.data': [], '.bss': []}
for idx, s in enumerate(secs):
    n = s['name'].split('$')[0]
    if n in groups and s['size']: groups[n].append(idx)
place = {}
def build(idxs, start=0, bss=False):
    buf = bytearray(); off = start
    for idx in idxs:
        s = secs[idx]; a = 1 << (((s['ch'] >> 20) & 0xf) - 1) if (s['ch'] >> 20) & 0xf else 16
        off = al(off, a)
        if not bss:
            buf += b'\0' * (off - start - len(buf)); buf += obj[s['ptr']:s['ptr'] + s['size']]
        place[idx] = off; off += s['size']
    return buf, off

text, _ = build(groups['.text'])
rdata, rd_end = build(groups['.rdata'])
data, d_end = build(groups['.data'])
_, bss_end = build(groups['.bss'], al(d_end, 16), bss=True)
if not groups['.data'] and not groups['.bss']: bss_end = 4

RVA_TEXT = 0x1000
RVA_RDATA = al(RVA_TEXT + len(text), SALIGN)

# імпорт
imports = {}
for s in syms:
    if s and s['name'].startswith('__imp__'):
        fn = s['name'][7:].split('@')[0]
        dll = 'USER32.dll' if fn in ('MessageBoxW',) else 'KERNEL32.dll'
        imports.setdefault(dll, [])
        if fn not in imports[dll]: imports[dll].append(fn)
idata_off = al(len(rdata), 16); dlls = list(imports)
idt_size = 20 * (len(dlls) + 1)
cur = idata_off + idt_size
ilt = {}; iat = {}
for d in dlls: ilt[d] = cur; cur += 4 * (len(imports[d]) + 1)
iat_start = cur
for d in dlls: iat[d] = cur; cur += 4 * (len(imports[d]) + 1)
iat_end = cur
hn = {}
for d in dlls:
    for f in imports[d]:
        cur = al(cur, 2); hn[f] = cur; cur += 2 + len(f) + 1
dn = {}
for d in dlls: dn[d] = cur; cur += len(d) + 1
rdata += b'\0' * (cur - len(rdata))
def put(buf, off, fmt, *v): struct.pack_into(fmt, buf, off, *v)
for k, d in enumerate(dlls):
    put(rdata, idata_off + 20 * k, '<IIIII', RVA_RDATA + ilt[d], 0, 0, RVA_RDATA + dn[d], RVA_RDATA + iat[d])
    for j, f in enumerate(imports[d]):
        put(rdata, ilt[d] + 4 * j, '<I', RVA_RDATA + hn[f]); put(rdata, iat[d] + 4 * j, '<I', RVA_RDATA + hn[f])
        rdata[hn[f] + 2:hn[f] + 2 + len(f)] = f.encode()
    rdata[dn[d]:dn[d] + len(d)] = d.encode()
impva = {}
for d in dlls:
    for j, f in enumerate(imports[d]): impva[f] = BASE + RVA_RDATA + iat[d] + 4 * j

RVA_DATA = al(RVA_RDATA + len(rdata), SALIGN)
RVA_RSRC = al(RVA_DATA + max(bss_end, 4), SALIGN)

secbase = {}
for idx in groups['.text']: secbase[idx] = RVA_TEXT + place[idx]
for idx in groups['.rdata']: secbase[idx] = RVA_RDATA + place[idx]
for idx in groups['.data'] + groups['.bss']: secbase[idx] = RVA_DATA + place[idx]

def symva(si):
    s = syms[si]
    if s['sec'] > 0:
        return BASE + secbase[s['sec'] - 1] + s['val']
    if s['name'].startswith('__imp__'): return impva[s['name'][7:].split('@')[0]]
    raise SystemExit('невідомий символ: ' + s['name'])

# релокації
outbuf = {'.text': text, '.rdata': rdata, '.data': data}
for idx, s in enumerate(secs):
    if idx not in place or s['name'].split('$')[0] == '.bss': continue
    g = s['name'].split('$')[0]; buf = outbuf[g]
    for r in range(s['nrel']):
        va, si, typ = struct.unpack_from('<IIH', obj, s['rptr'] + 10 * r)
        o = place[idx] + va
        if typ == 6:   # DIR32
            put(buf, o, '<I', (struct.unpack_from('<I', buf, o)[0] + symva(si)) & 0xffffffff)
        elif typ == 7: # DIR32NB
            put(buf, o, '<I', (struct.unpack_from('<I', buf, o)[0] + symva(si) - BASE) & 0xffffffff)
        elif typ == 0x14: # REL32
            P = BASE + secbase[idx] + va
            put(buf, o, '<I', (struct.unpack_from('<i', buf, o)[0] + symva(si) - (P + 4)) & 0xffffffff)
        else: raise SystemExit('невідома релокація %d' % typ)

entry = None
for k, s in enumerate(syms):
    if s and s['name'] == '_start' and s['sec'] > 0: entry = symva(k) - BASE
assert entry

# ---------------- Ресурси: іконка + маніфест ----------------
manifest = b'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <assemblyIdentity type="win32" name="BohdanK.Konvi" version="1.0.0.0"/>
  <description>H.265 to H.264 video converter</description>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3"><security><requestedPrivileges>
    <requestedExecutionLevel level="asInvoker" uiAccess="false"/>
  </requestedPrivileges></security></trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1"><application>
    <supportedOS Id="{35138b9a-5d96-4fbd-8e2d-a2440225f93a}"/>
    <supportedOS Id="{4a2f28e3-53b9-4441-ba9c-d69d4a4a6e38}"/>
    <supportedOS Id="{1f676c76-80e1-4239-95bb-83d0f6d0da78}"/>
    <supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"/>
  </application></compatibility>
</assembly>
'''
grp = struct.pack('<HHH', 0, 1, len(images))
for k, (s, d) in enumerate(images):
    grp += struct.pack('<BBBBHHIH', s % 256, s % 256, 0, 0, 1, 32, len(d), k + 1)
# дерево: тип -> id -> мова -> дані
# Версія і автор (видно у «Властивості» -> «Подробиці»)
def vnode(key, value=b'', vtype=0, children=b'', vlen=None):
    k = key.encode('utf-16le') + b'\0\0'
    head = 6 + len(k); pad1 = (4 - head % 4) % 4
    body = k + b'\0' * pad1 + value
    pad2 = (4 - (6 + len(body)) % 4) % 4 if children else 0
    body += b'\0' * pad2 + children
    if vlen is None: vlen = len(value)
    return struct.pack('<HHH', 6 + len(body), vlen, vtype) + body
def vstr(key, val):
    v = val.encode('utf-16le') + b'\0\0'
    n = vnode(key, v, 1, vlen=len(val) + 1)
    return n + b'\0' * ((4 - len(n) % 4) % 4)
strings = [('CompanyName', 'Bohdan K.'), ('FileDescription', 'Konvi — конвертер відео H.265 → H.264'),
           ('FileVersion', '1.0.0.0'), ('InternalName', 'Konvi'),
           ('LegalCopyright', '© 2026 Bohdan K.'),
           ('OriginalFilename', 'Konvi.exe'), ('ProductName', 'Konvi'), ('ProductVersion', '1.0.0.0'), ('Author', 'Bohdan K.'), ('Comments', 'Developer: Bohdan K.')]
table = vnode('042204B0', b'', 1, b''.join(vstr(k, v) for k, v in strings), vlen=0)
sfi = vnode('StringFileInfo', b'', 1, table, vlen=0)
vfi = vnode('VarFileInfo', b'', 1, vnode('Translation', struct.pack('<HH', 0x0422, 1200), 0), vlen=0)
fixed = struct.pack('<13I', 0xFEEF04BD, 0x00010000, (1 << 16) | 0, 0, (1 << 16) | 0, 0, 0x3F, 0, 0x40004, 1, 0, 0, 0)
fixed_node_children = sfi + b'\0' * ((4 - len(sfi) % 4) % 4) + vfi
verinfo = vnode('VS_VERSION_INFO', fixed, 0, fixed_node_children)

types = [(3, [(k + 1, d) for k, (s, d) in enumerate(images)]), (14, [(1, grp)]), (16, [(1, verinfo)]), (24, [(1, manifest)])]
def dirhdr(n): return struct.pack('<IIHHHH', 0, 0, 4, 0, 0, n)
lvl1 = 16 + 8 * len(types)
lvl2_sizes = [16 + 8 * len(e) for _, e in types]
lvl3_count = sum(len(e) for _, e in types)
off2 = lvl1; offs2 = []
for sz in lvl2_sizes: offs2.append(off2); off2 += sz
off3 = off2; lvl3 = []
for _, e in types:
    for _ in e: lvl3.append(off3); off3 += 24
dataent = off3; dataoffs = []
for _ in range(lvl3_count): dataoffs.append(dataent); dataent += 16
rawoff = al(dataent, 8)
rs = bytearray(dirhdr(len(types)))
for (t, e), o2 in zip(types, offs2): rs += struct.pack('<II', t, 0x80000000 | o2)
k = 0
for (t, e) in types:
    rs += dirhdr(len(e))
    for (rid, d) in e: rs += struct.pack('<II', rid, 0x80000000 | lvl3[k]); k += 1
k = 0
for (t, e) in types:
    for _ in e: rs += dirhdr(1) + struct.pack('<II', 0x0409 if t != 24 else 0, dataoffs[k]); k += 1
blob = bytearray(); doffs = []
for (t, e) in types:
    for (rid, d) in e:
        doffs.append(rawoff + len(blob)); blob += d; blob += b'\0' * (al(len(blob), 8) - len(blob))
k = 0
for (t, e) in types:
    for (rid, d) in e: rs += struct.pack('<IIII', RVA_RSRC + doffs[k], len(d), 0, 0); k += 1
rs += b'\0' * (rawoff - len(rs)); rs += blob

# ---------------- PE ----------------
sections = [('.text', text, RVA_TEXT, len(text), 0x60000020),
            ('.rdata', rdata, RVA_RDATA, len(rdata), 0x40000040),
            ('.data', data, RVA_DATA, max(bss_end, 4), 0xC0000040),
            ('.rsrc', bytes(rs), RVA_RSRC, len(rs), 0x40000040)]
hdr_size = al(0x80 + 4 + 20 + 224 + 40 * len(sections), FALIGN)
dos = bytearray(0x80); dos[0:2] = b'MZ'; put(dos, 0x3c, '<I', 0x80)
image_size = al(RVA_RSRC + len(rs), SALIGN)
fileoff = hdr_size; sh = b''; body = b''
code_size = al(len(text), FALIGN)
init_size = sum(al(len(b), FALIGN) for n, b, *_ in sections[1:])
for n, b, rva, vsz, ch in sections:
    raw = al(len(b), FALIGN) if b else 0
    sh += struct.pack('<8sIIIIIIHHI', n.encode(), vsz, rva, raw, fileoff if raw else 0, 0, 0, 0, 0, ch)
    body += bytes(b) + b'\0' * (raw - len(b)); fileoff += raw
coff = struct.pack('<HHIIIHH', 0x14c, len(sections), 0, 0, 0, 224, 0x0103)
opt = struct.pack('<HBBIIIIIIIIIHHHHHHIIIIHHIIIIII', 0x10b, 14, 0, code_size, init_size, al(max(bss_end, 4), FALIGN),
                  entry, RVA_TEXT, RVA_RDATA, BASE, SALIGN, FALIGN, 5, 1, 1, 0, 5, 1, 0, image_size, hdr_size, 0,
                  2, 0x8100, 0x100000, 0x1000, 0x100000, 0x1000, 0, 16)
dd = [(0, 0)] * 16
dd[1] = (RVA_RDATA + idata_off, idt_size)
dd[2] = (RVA_RSRC, len(rs))
dd[12] = (RVA_RDATA + iat_start, iat_end - iat_start)
opt += b''.join(struct.pack('<II', *x) for x in dd)
pe = bytes(dos) + b'PE\0\0' + coff + opt + sh
pe += b'\0' * (hdr_size - len(pe)) + body
open(sys.argv[2], 'wb').write(pe)
print('exe', len(pe), 'bytes; entry RVA 0x%x; imports' % entry, {d: imports[d] for d in dlls})
