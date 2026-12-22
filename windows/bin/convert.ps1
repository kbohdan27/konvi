# Konvi — конвертер H.265 (HEVC) -> H.264 (x264) для Windows — версія 1.0.0, преміум-інтерфейс.
# Працює на Windows 7, 8, 10, 11 (Windows PowerShell 2.0+ і .NET WinForms, вбудовані в систему).
# Логіка конвертації (фільтри, звук, назви «_x264», дати, .tmp-файли) — та сама, що й у версії 2.
# © 2026 Bohdan K.
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:Version = '1.0.0'
# Репозиторій на GitHub для перевірки оновлень («власник/назва»). Порожньо — перевірка вимкнена.
$script:UpdateRepo = 'kbohdan27/konvi'
# Одне головне вікно: друге (наприклад, файли перетягнули на ярлик ще раз) працює, але не прибирає чужі тимчасові файли
$script:firstInstance = $true
try { $script:instMutex = New-Object Threading.Mutex($false, 'Local\Konvi-main', [ref]$script:firstInstance) } catch { $script:firstInstance = $true }
$bin = Split-Path -Parent $MyInvocation.MyCommand.Path
$appRoot = Split-Path -Parent $bin
$script:dataDir = Join-Path $env:APPDATA 'Konvi'
try { if (-not (Test-Path -LiteralPath $script:dataDir)) { New-Item -ItemType Directory -Force -Path $script:dataDir | Out-Null } } catch {}
if (Get-Command Unblock-File -ErrorAction SilentlyContinue) { Get-ChildItem -LiteralPath $bin | Where-Object { -not $_.PSIsContainer } | Unblock-File -ErrorAction SilentlyContinue }
$script:owner = $null
$script:timer = $null

function Show-Msg([string]$text, [string]$title, [string]$icon) { try { [System.Windows.Forms.MessageBox]::Show($text, $title, 'OK', $icon) | Out-Null } catch {} }

# ---- Журнали: папка logs поруч з програмою (якщо туди не можна писати — у %APPDATA%\Konvi\logs) ----
function Pick-LogDir {
  foreach ($d in @((Join-Path $appRoot 'logs'), (Join-Path $script:dataDir 'logs'), (Join-Path $env:TEMP 'Konvi logs'))) {
    try {
      if (-not (Test-Path -LiteralPath $d)) { [void][IO.Directory]::CreateDirectory($d) }
      $probe = Join-Path $d ('.write-test-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
      [IO.File]::WriteAllText($probe, 'ok'); [IO.File]::Delete($probe)
      return $d
    } catch {}
  }
  return $env:TEMP
}
$script:logDir = Pick-LogDir
$script:logFile = Join-Path $script:logDir 'log.txt'
$script:crashFile = Join-Path $script:logDir 'crash.txt'
function Write-Crash([string]$where, $err) {
  try {
    $d = ''
    if ($err -is [System.Management.Automation.ErrorRecord]) {
      $d = [string]$err.Exception.ToString()
      if ($err.InvocationInfo) { $d += "`r`n" + [string]$err.InvocationInfo.PositionMessage }
    } elseif ($err -is [Exception]) { $d = $err.ToString() } else { $d = [string]$err }
    $head = '==== ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' · ' + $where + " ====`r`n"
    $envl = 'Windows ' + [Environment]::OSVersion.VersionString + ', PowerShell ' + $PSVersionTable.PSVersion + ', .NET ' + [Environment]::Version + "`r`n"
    [IO.File]::AppendAllText($script:crashFile, ($head + $envl + $d + "`r`n`r`n"), [Text.Encoding]::UTF8)
  } catch {}
}
# Глобальний обробник: будь-яка помилка скрипту записується в logs\crash.txt, користувач бачить зрозуміле вікно, програма працює далі
$script:trapShown = 0
trap {
  Write-Crash (T 'top.01') $_
  if ($script:trapShown -lt 3) {
    $script:trapShown++
    Show-Msg ((T 'err.trap') -f $script:crashFile) 'Konvi' 'Warning'
  }
  continue
}

# ================= 1. Елементи інтерфейсу (C#), скомпільовані один раз і збережені =================
function Load-Kit {
  $src = [IO.File]::ReadAllText((Join-Path $bin 'kit.cs'), [Text.Encoding]::UTF8)
  $md5 = [Security.Cryptography.MD5]::Create()
  $bytes = [Text.Encoding]::UTF8.GetBytes($src + '|' + [Environment]::Version.ToString() + '|' + $PSVersionTable.PSVersion.ToString())
  $hash = [BitConverter]::ToString($md5.ComputeHash($bytes)).Replace('-', '').Substring(0, 16)
  $dll = Join-Path $script:dataDir ('kit-' + $hash + '.dll')
  if (Test-Path -LiteralPath $dll) {
    try { Add-Type -Path $dll; return } catch {}
  }
  try {
    Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition $src -Language CSharp -OutputAssembly $dll -OutputType Library
    Add-Type -Path $dll
    Get-ChildItem -LiteralPath $script:dataDir -Filter 'kit-*.dll' -ErrorAction SilentlyContinue | Where-Object { $_.FullName -ne $dll } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
    return
  } catch {}
  if (-not ('KH264.Th' -as [type])) {
    Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition $src -Language CSharp
  }
}
try { Load-Kit } catch {
  Write-Crash (T 'kit.01') $_
  Show-Msg ("Не вдалося підготувати вікно програми. / Could not prepare the program window.`n`n" + $_.Exception.Message + "`n`n" + $script:crashFile) 'Konvi' 'Error'
  exit 0
}
# ---- Мова ----
$script:langDir = Join-Path $appRoot 'lang'
function T([string]$k) { try { return [KH264.L]::T($k) } catch { return $k } }
[void][KH264.L]::Load($script:langDir, [KH264.L]::SystemLang())
[KH264.Guard]::CrashFile = $script:crashFile
[KH264.Guard]::Install()
[KH264.Native]::SetAppId('BohdanK.Konvi')

# ================= 2. Налаштування =================
$script:defaults = @{
  mode = 'auto'; preset = 'medium'; crf = 22; audio = 'copy'; res = 'keep'; enc = 'auto'
  autoStart = 1; outMode = 'near'; outDir = ''; advOpen = 0; parallel = 1; lowPrio = 0
  accent = 'gold'; anim = 1; splash = 1; welcomed = 0; watchOn = 0; watchDir = ''; h264 = 'ask'; ffDir = ''
  nAuto = 0; nManual = 0; hPreset = ''; hCrf = ''
  lang = ''; updCheck = 1; updSkip = ''; updLast = ''
  hwVer = 0; cpuFps = ''; gpuEnc = ''; gpuFps = ''; gpuName = ''
}
$script:intKeys = @('crf', 'autoStart', 'advOpen', 'parallel', 'lowPrio', 'anim', 'splash', 'welcomed', 'watchOn', 'nAuto', 'nManual', 'hwVer', 'updCheck')
$script:cfg = @{}
foreach ($k in $script:defaults.Keys) { $script:cfg[$k] = $script:defaults[$k] }
$script:cfgFile = Join-Path $appRoot 'settings.json'
$script:cfgAlt = Join-Path $script:dataDir 'settings.json'

function Load-Settings {
  $f = $null
  if (Test-Path -LiteralPath $script:cfgFile) { $f = $script:cfgFile } elseif (Test-Path -LiteralPath $script:cfgAlt) { $f = $script:cfgAlt; $script:cfgFile = $script:cfgAlt }
  if (-not $f) { return }
  try {
    $t = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8)
    foreach ($m in [regex]::Matches($t, '"(\w+)"\s*:\s*(?:"((?:[^"\\]|\\.)*)"|(-?\d+)|(true|false))')) {
      $k = $m.Groups[1].Value
      if (-not $script:defaults.ContainsKey($k)) { continue }
      if ($m.Groups[2].Success) { $v = $m.Groups[2].Value -replace '\\"', '"' -replace '\\\\', '\' }
      elseif ($m.Groups[3].Success) { $v = [int]$m.Groups[3].Value }
      else { $v = $(if ($m.Groups[4].Value -eq 'true') { 1 } else { 0 }) }
      $script:cfg[$k] = $v
    }
  } catch {}
}
function Clamp-Int([string]$k, [int]$lo, [int]$hi) {
  $n = 0
  if (-not [int]::TryParse([string]$script:cfg[$k], [ref]$n)) { $n = [int]$script:defaults[$k] }
  $script:cfg[$k] = [Math]::Min($hi, [Math]::Max($lo, $n))
}
function Fix-Settings {
  foreach ($k in $script:intKeys) { $n = 0; if (-not [int]::TryParse([string]$script:cfg[$k], [ref]$n)) { $script:cfg[$k] = [int]$script:defaults[$k] } else { $script:cfg[$k] = $n } }
  Clamp-Int 'crf' 18 28
  Clamp-Int 'parallel' 1 3
  $allowed = @{ mode = @('auto', 'manual'); preset = @('veryfast', 'medium', 'slow'); audio = @('copy', 'aac'); res = @('keep', '1080', '720')
                enc = @('auto', 'cpu'); outMode = @('near', 'folder'); accent = @('gold', 'blue'); h264 = @('ask', 'copy', 'skip') }
  foreach ($k in $allowed.Keys) { if ($allowed[$k] -notcontains [string]$script:cfg[$k]) { $script:cfg[$k] = $script:defaults[$k] } }
  if ([string]$script:cfg.lang -notmatch '^[a-z]{2}$') { $script:cfg.lang = '' }
  foreach ($k in @('autoStart', 'advOpen', 'lowPrio', 'anim', 'splash', 'welcomed', 'watchOn', 'updCheck')) { if ($script:cfg[$k] -ne 0) { $script:cfg[$k] = 1 } }
}
function Save-Settings {
  $lines = New-Object System.Collections.ArrayList
  foreach ($k in @($script:defaults.Keys | Sort-Object)) {
    $v = $script:cfg[$k]
    if ($script:intKeys -contains $k) { [void]$lines.Add(('  "{0}": {1}' -f $k, [int]$v)) }
    else { [void]$lines.Add(('  "{0}": "{1}"' -f $k, (([string]$v) -replace '\\', '\\' -replace '"', '\"'))) }
  }
  $json = "{`r`n" + ($lines -join ",`r`n") + "`r`n}"
  foreach ($f in @($script:cfgFile, (Join-Path $appRoot 'settings.json'), $script:cfgAlt)) {
    try {
      $dir = Split-Path -Parent $f
      if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
      [IO.File]::WriteAllText($f, $json, (New-Object Text.UTF8Encoding($false)))
      $script:cfgFile = $f; return
    } catch {}
  }
}
# Звички: що людина обирає найчастіше
function Hist-Add([string]$key, [string]$v) {
  $a = @(([string]$script:cfg[$key]).Split(',') | Where-Object { $_ })
  $a = @($a + $v)
  if ($a.Count -gt 12) { $a = @($a[($a.Count - 12)..($a.Count - 1)]) }
  $script:cfg[$key] = ($a -join ',')
}
function Hist-Top([string]$key) {
  $c = @{}; $best = ''; $bn = 0
  foreach ($x in ([string]$script:cfg[$key]).Split(',')) {
    if (-not $x) { continue }
    $c[$x] = 1 + [int]$c[$x]
    if ($c[$x] -ge $bn) { $bn = $c[$x]; $best = $x }
  }
  if ($bn -ge 2) { return $best }
  return ''
}
Load-Settings
Fix-Settings
# мова: вибрана в налаштуваннях, інакше — мова системи (перший запуск)
if (-not $script:cfg.lang) {
  # мова, яку обрали в установнику (lang\default.txt), інакше — мова системи
  try { $instLang = ([IO.File]::ReadAllText((Join-Path $script:langDir 'default.txt'))).Trim() } catch { $instLang = '' }
  if ($instLang -match '^[a-z]{2}$') { $script:cfg.lang = $instLang }
}
if (-not $script:cfg.lang -or -not (Test-Path -LiteralPath (Join-Path $script:langDir ($script:cfg.lang + '.json')))) { $script:cfg.lang = [KH264.L]::SystemLang() }
[void][KH264.L]::Load($script:langDir, [string]$script:cfg.lang)
$hp = Hist-Top 'hPreset'; if (@('veryfast', 'medium', 'slow') -contains $hp) { $script:cfg.preset = $hp }
$hc = Hist-Top 'hCrf'; $hcn = 0; if ([int]::TryParse($hc, [ref]$hcn) -and $hcn -ge 18 -and $hcn -le 28) { $script:cfg.crf = $hcn }

[KH264.Th]::UseBlueAccent($script:cfg.accent -eq 'blue')
[KH264.Th]::Animations = ($script:cfg.anim -eq 1)

# ================= 3. Діалоги (таймер зупиняється, поки відкрите вікно) =================
function Timer-Pause { if ($script:timer -and $script:timer.Enabled) { $script:timer.Stop(); return $true }; return $false }
function Timer-Resume([bool]$was) { if ($was -and $script:timer) { $script:timer.Start() } }
function Ask([string]$icon, [string]$title, [string]$text, $buttons, [int]$primary, [int]$cancel) {
  $was = Timer-Pause
  $r = $cancel
  try { $r = [KH264.Dlg]::Ask($script:owner, $icon, $title, $text, [string[]]$buttons, $primary, $cancel) } catch {}
  finally { Timer-Resume $was }
  return $r
}
function Say([string]$icon, [string]$title, [string]$text) { [void](Ask $icon $title $text @((T 'dlg.01')) 0 0) }
function Ask-Stats([string]$icon, [string]$title, [string]$text, $keys, $vals, $buttons, [int]$primary, [int]$cancel) {
  $was = Timer-Pause
  $r = $cancel
  try { $r = [KH264.Dlg]::Stats($script:owner, $icon, $title, $text, [string[]]$keys, [string[]]$vals, [string[]]$buttons, $primary, $cancel) } catch {}
  finally { Timer-Resume $was }
  return $r
}

# ================= 4. Заставка =================
$script:splash = $null
$script:splashAt = Get-Date
if ($script:cfg.splash -eq 1) {
  try {
    $script:splash = New-Object KH264.Splash -ArgumentList @([KH264.Brand]::Logo(64), ((T 'splash.01') + $script:Version + '  ·  Bohdan K.'))
    $script:splash.Show()
    [System.Windows.Forms.Application]::DoEvents()
    $script:splashAt = Get-Date
  } catch { $script:splash = $null }
}
function Close-Splash { if ($script:splash) { try { $script:splash.Close() } catch {}; $script:splash = $null } }

# ================= 5. Пошук ffmpeg =================
function FF-Pair([string]$dir) {
  if (-not $dir) { return $false }
  try { return ((Test-Path -LiteralPath (Join-Path $dir 'ffmpeg.exe')) -and (Test-Path -LiteralPath (Join-Path $dir 'ffprobe.exe'))) } catch { return $false }
}
function Find-FF {
  $cands = @($bin, [string]$script:cfg.ffDir) + @(([string]$env:PATH).Split(';'))
  foreach ($d in $cands) { if (FF-Pair $d) { return $d } }
  return $null
}
$ffDir = Find-FF
while (-not $ffDir) {
  Close-Splash
  $r = Ask 'alert' (T 'ff.missing.title') ((T 'ff.missing.text') -f $bin) @((T 'ff.missing.close'), (T 'ff.missing.site'), (T 'ff.missing.pick')) 2 0
  if ($r -eq 1) { try { Start-Process 'https://www.gyan.dev/ffmpeg/builds/' } catch {}; continue }
  if ($r -ne 2) { exit 0 }
  $dlg = New-Object System.Windows.Forms.OpenFileDialog
  $dlg.Title = (T 'ff.01'); $dlg.Filter = (T 'ff.02')
  if ($dlg.ShowDialog() -eq 'OK') {
    $d = Split-Path -Parent $dlg.FileName
    if (FF-Pair $d) { $script:cfg.ffDir = $d; Save-Settings; $ffDir = $d }
    else { Say 'alert' (T 'ff.03') (T 'ff.04') }
  }
}
$script:FF = Join-Path $ffDir 'ffmpeg.exe'
$script:FP = Join-Path $ffDir 'ffprobe.exe'
$okRun = $false
$script:ffVer = ''
try { $script:ffVer = [string](@(& $script:FF -version 2>$null) | Select-Object -First 1); $okRun = ($LASTEXITCODE -eq 0) } catch {}
# ffmpeg старіший за 5.1 не знає -fps_mode — тоді використовуємо старий -vsync
$script:syncOpt = @('-fps_mode', 'passthrough')
if ($script:ffVer -match 'version n?(\d+)\.(\d+)') { if ([int]$matches[1] -lt 5 -or ([int]$matches[1] -eq 5 -and [int]$matches[2] -lt 1)) { $script:syncOpt = @('-vsync', 'passthrough') } }
if (-not $okRun) {
  Close-Splash
  $is64 = ($env:PROCESSOR_ARCHITECTURE -eq 'AMD64') -or ($env:PROCESSOR_ARCHITEW6432 -eq 'AMD64')
  if (-not $is64) { Say 'alert' (T 'ff.05') (T 'ff.06') }
  else {
    Say 'alert' (T 'ff.ucrt.title') (T 'ff.ucrt.text')
  }
  exit 0
}
[KH264.Prober]::FFprobe = $script:FP
[KH264.Prober]::FFmpeg = $script:FF
[KH264.Prober]::ThumbDir = Join-Path $env:TEMP 'Konvi-thumbs'

# ================= 6. Форматування =================
$script:inv = [Globalization.CultureInfo]::InvariantCulture
# Множина: у файлах мов — «форма1|форма2|форма3» (правила для uk, pl, en — у kit.cs, клас L)
function Pl([int]$n, [string]$key) { return [KH264.L]::Plural($n, $key) }
function Fmt-Size([double]$b) {
  if ($b -ge 1GB) { return ((T 'fmt.01') -f ($b / 1GB)) }
  if ($b -ge 1MB) { return ((T 'fmt.02') -f ($b / 1MB)) }
  return ((T 'fmt.03') -f [Math]::Max(1, ($b / 1KB)))
}
function Fmt-Dur([double]$s) {
  if ($s -le 0) { return '—' }
  $t = [TimeSpan]::FromSeconds([Math]::Round($s))
  if ($t.TotalHours -ge 1) { return ('{0}:{1:00}:{2:00}' -f [int][Math]::Floor($t.TotalHours), $t.Minutes, $t.Seconds) }
  return ('{0}:{1:00}' -f $t.Minutes, $t.Seconds)
}
function Fmt-Eta([double]$sec) {
  if ($sec -lt 0 -or [double]::IsInfinity($sec) -or [double]::IsNaN($sec)) { return '…' }
  if ($sec -lt 60) { return (T 'fmt.04') }
  $m = [int][Math]::Ceiling($sec / 60)
  if ($m -lt 60) { return ((T 'fmt.min') -f $m) }
  return ((T 'fmt.05') -f [int][Math]::Floor($m / 60), ($m % 60))
}
function Fmt-Short([double]$sec) {
  if ($sec -le 0 -or [double]::IsNaN($sec) -or [double]::IsInfinity($sec)) { return '' }
  if ($sec -lt 60) { return (T 'fmt.06') }
  return (Fmt-Eta $sec)
}
function Fmt-Elapsed([double]$sec) {
  $s = [int][Math]::Round($sec)
  if ($s -lt 60) { return ((T 'fmt.sec') -f $s) }
  if ($s -lt 3600) { return ((T 'fmt.07') -f [int][Math]::Floor($s / 60), ($s % 60)) }
  return ((T 'fmt.08') -f [int][Math]::Floor($s / 3600), [int][Math]::Floor(($s % 3600) / 60))
}
function Codec-Name([string]$c) {
  switch ($c) {
    'hevc' { return 'H.265' } 'h264' { return 'H.264' } 'av1' { return 'AV1' } 'vp9' { return 'VP9' } 'vp8' { return 'VP8' }
    'prores' { return 'ProRes' } 'mpeg4' { return 'MPEG-4' } 'mpeg2video' { return 'MPEG-2' } 'mjpeg' { return 'MJPEG' }
  }
  if ($c) { return $c.ToUpper() }
  return '—'
}
function Audio-Name($p) {
  if ($p.ACount -le 0) { return (T 'fmt.09') }
  $n = Codec-Name ([string]$p.ACodec)
  switch ([string]$p.ACodec) { 'aac' { $n = 'AAC' } 'mp3' { $n = 'MP3' } 'ac3' { $n = 'AC-3' } 'eac3' { $n = 'E-AC-3' } 'opus' { $n = 'Opus' } 'alac' { $n = 'ALAC' } 'flac' { $n = 'FLAC' } }
  if ([string]$p.ACodec -like 'pcm*') { $n = 'PCM' }
  $ch = ''
  if ($p.AChannels -eq 1) { $ch = (T 'fmt.10') } elseif ($p.AChannels -eq 2) { $ch = (T 'fmt.11') } elseif ($p.AChannels -gt 2) { $ch = ((T 'fmt.12') -f $p.AChannels) }
  $more = ''
  if ($p.ACount -gt 1) { $more = (' (+{0})' -f ($p.ACount - 1)) }
  return ($n + $ch + $more)
}
function Fmt-Rate([double]$bps) {
  if ($bps -le 0) { return '—' }
  if ($bps -ge 10e6) { return ((T 'fmt.13') -f ($bps / 1e6)) }
  if ($bps -ge 1e6) { return ((T 'fmt.14') -f ($bps / 1e6)) }
  return ((T 'fmt.15') -f ($bps / 1e3))
}
function Hdr-Name([string]$t) { if ($t -eq 'arib-std-b67') { return 'HDR (HLG)' }; if ($t -eq 'smpte2084') { return 'HDR10' }; return '' }

# ================= 7. Головне вікно =================
$form = New-Object KH264.ChromeForm
$form.Text = 'Konvi'
$form.Font = [KH264.Th]::UI(9.75)
$form.Size = New-Object System.Drawing.Size(1180, 760)
$form.MinimumSize = New-Object System.Drawing.Size(980, 640)
$wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
if ($form.Height -gt $wa.Height) { $form.Height = $wa.Height }
if ($form.Width -gt $wa.Width) { $form.Width = $wa.Width }
$form.StartPosition = 'CenterScreen'
$form.KeyPreview = $true
$form.AllowDrop = $true
$form.CaptionHeight = 56
$script:owner = $form
[KH264.Guard]::Owner = $form
$script:appIcon = [KH264.Brand]::AppIcon((Join-Path $bin 'konvi.ico'), (Join-Path $appRoot 'Konvi.exe'))
if ($script:appIcon) { $form.Icon = $script:appIcon }
$tip = New-Object KH264.DarkTip

function New-Btn([string]$text, [string]$icon, [int]$kind, [int]$w, [int]$h) {
  $b = New-Object KH264.Btn
  $b.Text = $text; $b.Icon = $icon; $b.Kind = $kind
  $b.Height = $h
  if ($w -gt 0) { $b.Width = $w } else { $b.FitWidth(80) }
  return $b
}
function New-Lbl([string]$text, $font, $color, $back) {
  $l = New-Object System.Windows.Forms.Label
  $l.Text = $text; $l.Font = $font; $l.ForeColor = $color; $l.BackColor = $back
  $l.AutoSize = $false; $l.UseMnemonic = $false
  return $l
}
function Lbl-H($l, [int]$w) {
  if (-not $l.Text) { return 0 }
  $flags = [System.Windows.Forms.TextFormatFlags]::WordBreak -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix
  return ([System.Windows.Forms.TextRenderer]::MeasureText($l.Text, $l.Font, (New-Object System.Drawing.Size($w, 4000)), $flags).Height + 2)
}

# --- Шапка ---
$header = New-Object KH264.HeaderBar
$header.Dock = 'Top'; $header.Height = 56
$header.Title = 'Konvi'; $header.SubTitle = 'H.265  →  H.264'
$header.Logo = [KH264.Brand]::Logo(48)
$btnClose = New-Btn '' 'close' 3 46 40; $btnClose.Radius = 0; $btnClose.IconSize = 14
$btnMax = New-Btn '' 'max' 2 46 40; $btnMax.Radius = 0; $btnMax.IconSize = 14
$btnMin = New-Btn '' 'min' 2 46 40; $btnMin.Radius = 0; $btnMin.IconSize = 14
$btnSet = New-Btn '' 'gear' 2 36 36; $btnSet.IconSize = 18
$btnAbout = New-Btn '' 'info' 2 36 36; $btnAbout.IconSize = 18
foreach ($b in @($btnClose, $btnMax, $btnMin, $btnSet, $btnAbout)) { $header.Controls.Add($b) }
$tip.SetToolTip($btnSet, (T 'main.01'))
$tip.SetToolTip($btnAbout, (T 'main.02'))
$tip.SetToolTip($btnClose, (T 'main.03'))
$tip.SetToolTip($btnMin, (T 'main.04'))
function Layout-Header {
  $W = $header.ClientSize.Width
  $btnClose.Location = New-Object System.Drawing.Point(($W - 46), 0)
  $btnMax.Location = New-Object System.Drawing.Point(($W - 92), 0)
  $btnMin.Location = New-Object System.Drawing.Point(($W - 138), 0)
  $btnSet.Location = New-Object System.Drawing.Point(($W - 138 - 12 - 36), 10)
  $btnAbout.Location = New-Object System.Drawing.Point(($W - 138 - 12 - 36 - 4 - 36), 10)
  $btnMax.Icon = $(if ($form.WindowState -eq 'Maximized') { 'restore' } else { 'max' })
  $btnMax.Invalidate()
}

# --- Низ: статус, прогрес, кнопки ---
$bottom = New-Object KH264.EdgePanel
$bottom.Dock = 'Bottom'; $bottom.Height = 76; $bottom.BackColor = [KH264.Th]::Bg; $bottom.TopLine = $true
$bar = New-Object KH264.Bar
$bar.Height = 3; $bar.Track = [KH264.Th]::Border
$st1 = New-Lbl '' ([KH264.Th]::Semi(10.5)) ([KH264.Th]::Fg) ([KH264.Th]::Bg); $st1.AutoEllipsis = $true
$st2 = New-Lbl '' ([KH264.Th]::UI(9)) ([KH264.Th]::Sub) ([KH264.Th]::Bg); $st2.AutoEllipsis = $true
$btnStart = New-Btn (T 'main.05') 'play' 0 0 38; $btnStart.FitWidth(132)
$btnPause = New-Btn (T 'main.06') 'pause' 1 0 38; $btnPause.FitWidth(124)
$btnStop = New-Btn (T 'main.07') 'stop' 1 0 38; $btnStop.FitWidth(124)
$btnDetails = New-Btn (T 'main.08') 'list' 2 0 38; $btnDetails.FitWidth(96)
$btnOpen = New-Btn (T 'main.09') 'folder' 2 0 38; $btnOpen.FitWidth(120)
foreach ($c in @($bar, $st1, $st2, $btnStart, $btnPause, $btnStop, $btnDetails, $btnOpen)) { $bottom.Controls.Add($c) }
$tip.SetToolTip($btnStart, (T 'main.10'))
$tip.SetToolTip($btnPause, (T 'main.11'))
$tip.SetToolTip($btnStop, (T 'main.12'))
$tip.SetToolTip($btnDetails, (T 'main.13'))
$tip.SetToolTip($btnOpen, (T 'main.14'))

# --- Права колонка ---
$sideWrap = New-Object KH264.EdgePanel
$sideWrap.Dock = 'Right'; $sideWrap.Width = 372; $sideWrap.BackColor = [KH264.Th]::Bg
$sideWrap.Padding = New-Object System.Windows.Forms.Padding(0, 8, 24, 20)
$sideCard = New-Object KH264.RoundPanel
$sideCard.Dock = 'Fill'; $sideCard.Padding = New-Object System.Windows.Forms.Padding(4, 10, 4, 10)
$side = New-Object System.Windows.Forms.Panel
$side.Dock = 'Fill'; $side.BackColor = [KH264.Th]::Panel; $side.AutoScroll = $true
$sideCard.Controls.Add($side)
$sideWrap.Controls.Add($sideCard)

$cPanel = [KH264.Th]::Panel
function Cap([string]$t) { $l = New-Lbl $t ([KH264.Th]::Semi(8.25)) ([KH264.Th]::Faint) $cPanel; $side.Controls.Add($l); return $l }
$capFile = Cap (T 'main.15')
$info = New-Object KH264.InfoView
$side.Controls.Add($info)
$capSet = Cap (T 'main.16')
$segMode = New-Object KH264.Seg; $segMode.SetItems([string[]]@((T 'main.17'), (T 'main.18'))); $side.Controls.Add($segMode)
$autoText = New-Lbl '' ([KH264.Th]::UI(9)) ([KH264.Th]::Sub) $cPanel; $side.Controls.Add($autoText)
$crfText = New-Lbl '' ([KH264.Th]::UI(9.75)) ([KH264.Th]::Fg) $cPanel; $side.Controls.Add($crfText)
$slider = New-Object KH264.Slider; $slider.Minimum = 18; $slider.Maximum = 28; $slider.Inverted = $true; $side.Controls.Add($slider)
$lgL = New-Lbl (T 'main.19') ([KH264.Th]::UI(8.25)) ([KH264.Th]::Faint) $cPanel; $side.Controls.Add($lgL)
$lgR = New-Lbl (T 'main.20') ([KH264.Th]::UI(8.25)) ([KH264.Th]::Faint) $cPanel; $lgR.TextAlign = 'TopRight'; $side.Controls.Add($lgR)
$spdCap = New-Lbl (T 'main.21') ([KH264.Th]::UI(9)) ([KH264.Th]::Sub) $cPanel; $side.Controls.Add($spdCap)
$segSpeed = New-Object KH264.Seg; $segSpeed.SetItems([string[]]@((T 'main.22'), (T 'main.23'), (T 'main.24'))); $side.Controls.Add($segSpeed)
$habit = New-Lbl '' ([KH264.Th]::UI(8.25)) ([KH264.Th]::Faint) $cPanel; $side.Controls.Add($habit)
$accelText = New-Lbl '' ([KH264.Th]::UI(8.25)) ([KH264.Th]::Faint) $cPanel; $side.Controls.Add($accelText)
$btnAdv = New-Btn (T 'main.25') 'chev-right' 2 0 32; $btnAdv.FitWidth(140); $btnAdv.AlignLeft = $true; $btnAdv.IconSize = 14; $side.Controls.Add($btnAdv)
$capAudio = New-Lbl (T 'main.26') ([KH264.Th]::UI(9)) ([KH264.Th]::Sub) $cPanel; $side.Controls.Add($capAudio)
$segAudio = New-Object KH264.Seg; $segAudio.SetItems([string[]]@((T 'main.27'), (T 'main.28'))); $side.Controls.Add($segAudio)
$capRes = New-Lbl (T 'main.29') ([KH264.Th]::UI(9)) ([KH264.Th]::Sub) $cPanel; $side.Controls.Add($capRes)
$segRes = New-Object KH264.Seg; $segRes.SetItems([string[]]@((T 'main.30'), '1080p', '720p')); $side.Controls.Add($segRes)
$capEnc = New-Lbl (T 'main.31') ([KH264.Th]::UI(9)) ([KH264.Th]::Sub) $cPanel; $side.Controls.Add($capEnc)
$segEnc = New-Object KH264.Seg; $segEnc.SetItems([string[]]@((T 'main.32'), (T 'main.33'))); $side.Controls.Add($segEnc)
$capOut = Cap (T 'main.34')
$segOut = New-Object KH264.Seg; $segOut.SetItems([string[]]@((T 'main.35'), (T 'main.36'))); $side.Controls.Add($segOut)
$outPath = New-Lbl '' ([KH264.Th]::UI(8.75)) ([KH264.Th]::Sub) $cPanel; $outPath.AutoEllipsis = $true; $side.Controls.Add($outPath)
$btnChange = New-Btn (T 'main.37') 'folder' 1 0 32; $btnChange.FitWidth(150); $btnChange.IconSize = 15; $side.Controls.Add($btnChange)
$btnAllSet = New-Btn (T 'main.38') 'gear' 2 0 32; $btnAllSet.FitWidth(150); $btnAllSet.IconSize = 15; $btnAllSet.AlignLeft = $true; $side.Controls.Add($btnAllSet)
$tip.SetToolTip($btnAllSet, 'Ctrl+,')

$script:ly = 0
function Place($c, [bool]$show, [int]$x, [int]$w, [int]$h, [int]$after) {
  $c.Visible = $show
  if (-not $show) { return }
  $c.Bounds = New-Object System.Drawing.Rectangle($x, ($script:ly + $side.AutoScrollPosition.Y), $w, $h)
  $script:ly += $h + $after
}
function Layout-Side {
  $side.SuspendLayout()
  try {
    $X = 16; $W = [Math]::Max(200, $side.ClientSize.Width - 32)
    $script:ly = 8
    $man = ($script:cfg.mode -eq 'manual')
    $adv = ($script:cfg.advOpen -eq 1)
    Place $capFile $true $X $W 18 6
    $info.Width = $W
    Place $info $true $X $W ($info.Measure()) 24
    Place $capSet $true $X $W 18 8
    Place $segMode $true $X $W 32 10
    Place $autoText (-not $man) $X $W (Lbl-H $autoText $W) 6
    Place $crfText $man $X $W 22 2
    Place $slider $man ($X - 6) ($W + 12) 26 0
    if ($man) {
      $lgL.Visible = $true; $lgR.Visible = $true
      $lgL.Bounds = New-Object System.Drawing.Rectangle($X, ($script:ly + $side.AutoScrollPosition.Y), [int]($W / 2), 16)
      $lgR.Bounds = New-Object System.Drawing.Rectangle(($X + [int]($W / 2)), ($script:ly + $side.AutoScrollPosition.Y), ($W - [int]($W / 2)), 16)
      $script:ly += 16 + 10
    } else { $lgL.Visible = $false; $lgR.Visible = $false }
    Place $spdCap $man $X $W 18 4
    Place $segSpeed $man $X $W 32 8
    Place $habit ($man -and [bool]$habit.Text) $X $W (Lbl-H $habit $W) 6
    Place $accelText $true $X $W (Lbl-H $accelText $W) 10
    Place $btnAdv $true ($X - 8) ([Math]::Max(140, $btnAdv.Width)) 32 6
    Place $capAudio $adv $X $W 18 4
    Place $segAudio $adv $X $W 32 10
    Place $capRes $adv $X $W 18 4
    Place $segRes $adv $X $W 32 10
    Place $capEnc $adv $X $W 18 4
    Place $segEnc $adv $X $W 32 10
    $script:ly += 14
    Place $capOut $true $X $W 18 8
    Place $segOut $true $X $W 32 8
    Place $outPath $true $X $W 34 4
    Place $btnChange ($script:cfg.outMode -eq 'folder') $X ([Math]::Max(150, $btnChange.Width)) 32 8
    Place $btnAllSet $true ($X - 8) ([Math]::Max(170, $btnAllSet.Width)) 32 8
  } finally { $side.ResumeLayout() }
}

# --- Ліва частина: черга ---
$left = New-Object KH264.EdgePanel
$left.Dock = 'Fill'; $left.BackColor = [KH264.Th]::Bg
$left.Padding = New-Object System.Windows.Forms.Padding(24, 8, 16, 20)
$list = New-Object KH264.FileList
$list.Dock = 'Fill'
$gap = New-Object System.Windows.Forms.Panel; $gap.Dock = 'Top'; $gap.Height = 12; $gap.BackColor = [KH264.Th]::Bg
$drop = New-Object KH264.DropZone
$drop.Dock = 'Top'; $drop.Height = 56
$qHead = New-Object KH264.EdgePanel
$qHead.Dock = 'Top'; $qHead.Height = 44; $qHead.BackColor = [KH264.Th]::Bg
$qTitle = New-Lbl (T 'main.39') ([KH264.Th]::Light(13)) ([KH264.Th]::Fg) ([KH264.Th]::Bg); $qTitle.Bounds = New-Object System.Drawing.Rectangle(0, 4, 70, 30)
$qCount = New-Lbl '' ([KH264.Th]::UI(9)) ([KH264.Th]::Sub) ([KH264.Th]::Bg); $qCount.TextAlign = 'MiddleLeft'
$btnQFiles = New-Btn (T 'main.40') 'plus' 2 0 32; $btnQFiles.IconSize = 15; $btnQFiles.FitWidth(80)
$btnQFolder = New-Btn (T 'main.41') 'folder' 2 0 32; $btnQFolder.IconSize = 15; $btnQFolder.FitWidth(80)
$btnQClear = New-Btn (T 'main.42') 'close' 2 0 32; $btnQClear.IconSize = 13; $btnQClear.FitWidth(90)
foreach ($c in @($qTitle, $qCount, $btnQFiles, $btnQFolder, $btnQClear)) { $qHead.Controls.Add($c) }
$tip.SetToolTip($btnQFiles, (T 'main.43'))
$tip.SetToolTip($btnQFolder, (T 'main.44'))
$tip.SetToolTip($btnQClear, (T 'main.45'))
$btnDFiles = New-Btn (T 'main.46') 'plus' 1 0 36; $btnDFiles.FitWidth(150)
$btnDFolder = New-Btn (T 'main.47') 'folder' 1 0 36; $btnDFolder.FitWidth(150)
$drop.Controls.Add($btnDFiles); $drop.Controls.Add($btnDFolder)
$tip.SetToolTip($btnDFiles, 'Ctrl+O')
$tip.SetToolTip($btnDFolder, 'Ctrl+Shift+O')
$left.Controls.Add($list)
$left.Controls.Add($gap)
$left.Controls.Add($drop)
$left.Controls.Add($qHead)
function Layout-QHead {
  $W = $qHead.ClientSize.Width
  $x = $W
  foreach ($b in @($btnQClear, $btnQFolder, $btnQFiles)) { $x -= $b.Width; $b.Location = New-Object System.Drawing.Point($x, 6); $x -= 4 }
  $tw = [System.Windows.Forms.TextRenderer]::MeasureText($qTitle.Text, $qTitle.Font).Width + 6
  $qTitle.Width = $tw
  $qCount.Bounds = New-Object System.Drawing.Rectangle(($tw + 4), 8, [Math]::Max(10, $x - $tw - 10), 26)
}
function Layout-Drop {
  $cx = [int]($drop.Width / 2)
  $t = $drop.ButtonsTop
  $btnDFiles.Location = New-Object System.Drawing.Point(($cx - $btnDFiles.Width - 4), $t)
  $btnDFolder.Location = New-Object System.Drawing.Point(($cx + 4), $t)
}

# Порядок важливий: спершу заповнення, потім краї
$form.Controls.Add($left)
$form.Controls.Add($sideWrap)
$form.Controls.Add($bottom)
$form.Controls.Add($header)

# ================= 8. Вікно «Деталі» =================
$det = New-Object KH264.ChromeForm
$det.Text = (T 'det.01')
$det.Size = New-Object System.Drawing.Size(820, 600)
$det.MinimumSize = New-Object System.Drawing.Size(620, 440)
$det.StartPosition = 'Manual'
$det.CaptionHeight = 52
$det.ShowInTaskbar = $false
$det.KeyPreview = $true
if ($script:appIcon) { $det.Icon = $script:appIcon }
$detHead = New-Object KH264.HeaderBar; $detHead.Dock = 'Top'; $detHead.Height = 52; $detHead.Title = (T 'main.08'); $detHead.SubTitle = (T 'det.02')
$detClose = New-Btn '' 'close' 3 46 40; $detClose.Radius = 0; $detClose.IconSize = 14; $detHead.Controls.Add($detClose)
$detBody = New-Object KH264.EdgePanel; $detBody.Dock = 'Fill'; $detBody.BackColor = [KH264.Th]::Bg
$detBody.Padding = New-Object System.Windows.Forms.Padding(24, 4, 24, 24)
$hwLbl = New-Lbl (T 'det.03') ([KH264.Th]::UI(9)) ([KH264.Th]::Sub) ([KH264.Th]::Bg); $hwLbl.Dock = 'Top'; $hwLbl.Height = 72
$detBtns = New-Object System.Windows.Forms.Panel; $detBtns.Dock = 'Top'; $detBtns.Height = 48; $detBtns.BackColor = [KH264.Th]::Bg
$btnHw = New-Btn (T 'det.04') 'eye' 1 0 34; $btnHw.FitWidth(150)
$btnCopyLog = New-Btn (T 'det.05') 'file' 1 0 34; $btnCopyLog.FitWidth(140)
$btnClearLog = New-Btn (T 'main.42') 'close' 2 0 34; $btnClearLog.FitWidth(90)
$btnAppDir = New-Btn (T 'det.06') 'folder' 2 0 34; $btnAppDir.FitWidth(120)
$x = 0; foreach ($b in @($btnHw, $btnCopyLog, $btnClearLog, $btnAppDir)) { $b.Location = New-Object System.Drawing.Point($x, 4); $x += $b.Width + 8; $detBtns.Controls.Add($b) }
$cmdCap = New-Lbl (T 'det.07') ([KH264.Th]::UI(8.25)) ([KH264.Th]::Faint) ([KH264.Th]::Bg); $cmdCap.Dock = 'Top'; $cmdCap.Height = 22
$cmdBox = New-Object System.Windows.Forms.TextBox
$cmdBox.Dock = 'Top'; $cmdBox.Height = 52; $cmdBox.Multiline = $true; $cmdBox.ReadOnly = $true; $cmdBox.WordWrap = $true
$cmdBox.BorderStyle = 'None'; $cmdBox.BackColor = [KH264.Th]::Inset; $cmdBox.ForeColor = [KH264.Th]::Sub; $cmdBox.Font = New-Object System.Drawing.Font('Consolas', [single](8.5 * 96 / 72), [System.Drawing.GraphicsUnit]::Pixel)
$logCap = New-Lbl (T 'det.08') ([KH264.Th]::UI(8.25)) ([KH264.Th]::Faint) ([KH264.Th]::Bg); $logCap.Dock = 'Top'; $logCap.Height = 30; $logCap.TextAlign = 'BottomLeft'
$logBox = New-Object System.Windows.Forms.TextBox
$logBox.Dock = 'Fill'; $logBox.Multiline = $true; $logBox.ReadOnly = $true; $logBox.ScrollBars = 'Vertical'; $logBox.WordWrap = $true
$logBox.BorderStyle = 'None'; $logBox.BackColor = [KH264.Th]::Inset; $logBox.ForeColor = [KH264.Th]::Sub; $logBox.Font = New-Object System.Drawing.Font('Consolas', [single](9 * 96 / 72), [System.Drawing.GraphicsUnit]::Pixel)
$detBody.Controls.Add($logBox)
$detBody.Controls.Add($logCap)
$detBody.Controls.Add($cmdBox)
$detBody.Controls.Add($cmdCap)
$detBody.Controls.Add($detBtns)
$detBody.Controls.Add($hwLbl)
$det.Controls.Add($detBody)
$det.Controls.Add($detHead)
$detHead.add_Resize({ $detClose.Location = New-Object System.Drawing.Point(($detHead.ClientSize.Width - 46), 0) })
$detClose.add_Click({ $det.Hide() })
$script:quitting = $false
$det.add_FormClosing({ param($s, $e) if (-not $script:quitting) { $e.Cancel = $true; $det.Hide() } })
$det.add_KeyDown({ param($s, $e) if ($e.KeyCode -eq 'Escape') { $det.Hide() } })
function Show-Details {
  if (-not $det.Visible) {
    $x = $form.Left + [int](($form.Width - $det.Width) / 2); $y = $form.Top + [int](($form.Height - $det.Height) / 2)
    $det.Location = New-Object System.Drawing.Point([Math]::Max(0, $x), [Math]::Max(0, $y))
    if (-not $det.Owner) { $det.Owner = $form }
    $det.Show()
  }
  $det.Activate()
  $logBox.SelectionStart = $logBox.TextLength; $logBox.ScrollToCaret()
}

# ================= 9. Журнал =================
# журнал logs\log.txt: понад 2 МБ — стає log.old.txt
try {
  if ((Test-Path -LiteralPath $script:logFile) -and ((Get-Item -LiteralPath $script:logFile).Length -gt 2MB)) {
    $old = Join-Path $script:logDir 'log.old.txt'
    if (Test-Path -LiteralPath $old) { [IO.File]::Delete($old) }
    [IO.File]::Move($script:logFile, $old)
  }
} catch {}
function Log([string]$t) {
  if (-not $t) { return }
  $line = (Get-Date -Format 'HH:mm:ss') + '  ' + $t.TrimEnd()
  $line = ($line -replace "`r?`n", "`r`n          ")
  try {
    if ($logBox.TextLength -gt 300000) { $logBox.Text = $logBox.Text.Substring(150000) }
    $logBox.AppendText($line + "`r`n")
  } catch {}
  try { [IO.File]::AppendAllText($script:logFile, ((Get-Date -Format 'yyyy-MM-dd ') + $line + "`r`n"), [Text.Encoding]::UTF8) } catch {}
}

# ================= 10. Відеокарта й швидкість комп'ютера =================
function To-D([string]$s) { $d = 0.0; if ([double]::TryParse($s, [Globalization.NumberStyles]::Float, $script:inv, [ref]$d)) { return $d }; return 0.0 }
function Gpu-Label([string]$enc) {
  switch ($enc) { 'h264_nvenc' { return (T 'hw.01') } 'h264_qsv' { return (T 'hw.02') } 'h264_amf' { return (T 'hw.03') } }
  return ''
}
function Use-Gpu { return (($script:cfg.enc -eq 'auto') -and [bool]([string]$script:cfg.gpuEnc)) }
function Apply-Hw {
  [KH264.Advisor]::CpuFps = (To-D ([string]$script:cfg.cpuFps))
  [KH264.Advisor]::GpuFps = (To-D ([string]$script:cfg.gpuFps))
  [KH264.Advisor]::GpuEnc = [string]$script:cfg.gpuEnc
  $t = @()
  if ($script:cfg.gpuName) { $t += ((T 'hw.04') + $script:cfg.gpuName) }
  if ($script:cfg.gpuEnc) { $t += ((T 'hw.05') + (Gpu-Label $script:cfg.gpuEnc) + (T 'hw.06')) } elseif ($script:cfg.hwVer -eq 1) { $t += (T 'hw.07') }
  if ((To-D ([string]$script:cfg.cpuFps)) -gt 0) { $t += ((T 'hw.08') -f (To-D ([string]$script:cfg.cpuFps))) }
  $t += ('ffmpeg: ' + $script:FF)
  $hwLbl.Text = ($t -join "`r`n")
  Update-AccelText
}
function Update-AccelText {
  if ($script:hw -and -not $script:hw.Done) { $accelText.Text = (T 'hw.09') }
  elseif (Use-Gpu) { $accelText.Text = (T 'hw.10') + (Gpu-Label $script:cfg.gpuEnc) + (T 'hw.11') }
  elseif ($script:cfg.enc -eq 'cpu') { $accelText.Text = (T 'hw.12') }
  else { $accelText.Text = (T 'hw.13') }
}
$script:hw = $null
function Start-HwCheck {
  if ($script:hw -and -not $script:hw.Done) { return }
  $script:hw = [KH264.Hw]::Begin($script:FF, $true, $true)
  Log (T 'hw.14')
  Update-AccelText
}
function On-HwDone {
  $h = $script:hw
  Log ((T 'hw.15') + "`r`n" + $h.Report.ToString().TrimEnd())
  if ($h.CpuFps -gt 0) { $script:cfg.cpuFps = $h.CpuFps.ToString('0.###', $script:inv) }
  $script:cfg.gpuEnc = [string]$h.GpuEnc
  $script:cfg.gpuFps = $h.GpuFps.ToString('0.###', $script:inv)
  $script:cfg.gpuName = [string]$h.GpuName
  $script:cfg.hwVer = 1
  Save-Settings
  Apply-Hw
  Recompute-All
}

# ================= 11. Черга =================
$script:exts = '.mov', '.mp4', '.m4v', '.mkv', '.avi', '.mts', '.m2ts', '.3gp', '.hevc', '.webm', '.ts'
$script:items = New-Object System.Collections.ArrayList
$script:active = New-Object System.Collections.ArrayList
$script:pendingDrop = New-Object System.Collections.ArrayList
$script:pendingAct = $null
$script:running = $false; $script:paused = $false
$script:lastOut = $null; $script:lastSummary = $false
$script:queueDirty = $false; $script:lastQueueText = ''
$script:runH264 = $null
$script:waitProbe = $false

function Is-Video([string]$p) { return ($script:exts -contains ([IO.Path]::GetExtension($p).ToLower())) }
function Get-Fmt($fi) {
  switch ($fi.Extension.ToLower()) {
    '.mov' { return @('mov', $fi.Extension) }
    '.mkv' { return @('matroska', $fi.Extension) }
  }
  return @('mp4', '.mp4')
}
function Can-CopyAudio($it) {
  $pr = $it.Probe
  $fmt = (Get-Fmt $it.Fi)[0]
  $okCopy = @('aac', 'mp3', 'ac3', 'eac3', 'alac', '')
  if ($fmt -eq 'matroska') { $okCopy = @($pr.ACodec) }
  if ($fmt -eq 'mov') { $okCopy += @('pcm_s16le', 'pcm_s24le', 'pcm_s16be', 'pcm_s24be') }
  return (($script:cfg.audio -eq 'copy') -and ($okCopy -contains $pr.ACodec))
}
function Out-DirOk { return ([bool]$script:cfg.outDir -and (Test-Path -LiteralPath $script:cfg.outDir -PathType Container)) }
function Get-OutDir($it) {
  if ($script:cfg.outMode -eq 'folder') {
    if (Out-DirOk) { return [string]$script:cfg.outDir }
    throw 'OUTDIR'
  }
  return $it.Fi.DirectoryName
}

function Update-Advice($it) {
  $p = $it.Probe
  if (-not $p.Done -or -not $p.VCodec) { $it.Adv = $null; return }
  $why = ''
  if ($script:cfg.mode -eq 'auto') {
    $crf = [KH264.Advisor]::Recommend($p, [ref]$why); $preset = 'medium'
  } else {
    $crf = [int]$script:cfg.crf; $preset = [string]$script:cfg.preset
    $why = ((T 'queue.01') -f $crf, (Preset-Name $preset))
  }
  $it.Crf = $crf; $it.Preset = $preset; $it.Why = $why
  $it.Adv = [KH264.Advisor]::Make($p, $crf, $preset, [string]$script:cfg.res, (Can-CopyAudio $it), (Use-Gpu))
  if ($p.VCodec -eq 'h264') { $it.Adv.EstBytes = [double]$it.Fi.Length; $it.Adv.EstSec = [double]$it.Fi.Length / 80MB }
}
function Preset-Name([string]$p) { switch ($p) { 'veryfast' { return (T 'queue.02') } 'slow' { return (T 'queue.03') } }; return (T 'queue.04') }
function Crf-Word([int]$c) {
  if ($c -le 19) { return (T 'queue.05') }
  if ($c -le 21) { return (T 'queue.06') }
  if ($c -le 23) { return (T 'queue.07') }
  if ($c -le 25) { return (T 'queue.08') }
  return (T 'queue.09')
}

function Item-Meta($it) {
  $p = $it.Probe
  $parts = @()
  if ($p.Done -and $p.VCodec) {
    if ($p.Width -gt 0) { $parts += ('{0}×{1}' -f $p.Width, $p.Height) }
    $c = Codec-Name $p.VCodec
    if ($p.BitDepth -gt 8) { $c += ((T 'queue.10') -f $p.BitDepth) }
    $hn = Hdr-Name $p.Transfer; if ($hn) { $c += (' ' + $hn) }
    $parts += $c
    if ($p.Duration -gt 0) { $parts += (Fmt-Dur $p.Duration) }
  }
  $parts += (Fmt-Size $it.Fi.Length)
  return ($parts -join '  ·  ')
}
function Update-Row($it) {
  $r = $it.Row; $p = $it.Probe
  $r.Meta = Item-Meta $it
  $r.Removable = ($it.State -ne 'run')
  switch ($it.State) {
    'wait' {
      if (-not $p.Done) { $r.Kind = 5; $r.Status = (T 'queue.11'); $r.Right = '' }
      elseif (-not $p.VCodec) { $r.Kind = 3; $r.Status = (T 'queue.12'); $r.Right = (T 'queue.13') }
      elseif ($p.VCodec -eq 'h264') { $r.Kind = 0; $r.Status = (T 'queue.14'); $r.Right = (T 'queue.15') }
      else {
        $r.Kind = 0; $r.Status = $(if ($it.InRun) { (T 'queue.16') } else { (T 'queue.17') })
        if ($it.Adv) { $r.Right = ('→ ~{0}  ·  {1}  ·  CRF {2}' -f (Fmt-Size $it.Adv.EstBytes), (Fmt-Short $it.Adv.EstSec), $it.Crf) -replace '  ·    ·', '  ·' } else { $r.Right = '' }
      }
    }
    'run' { $r.Kind = 1 }
    'done' { $r.Kind = 2 }
    'fail' { $r.Kind = 3 }
    'skip' { $r.Kind = 4; $r.Status = (T 'queue.18'); $r.Right = (T 'queue.19') }
    'stopped' { $r.Kind = 4; $r.Status = (T 'queue.20'); $r.Right = (T 'queue.21') }
  }
}
function Sel-Item {
  $r = $list.SelectedRow
  if ($r) { return $r.Tag }
  return $null
}
function Update-Info {
  $it = Sel-Item
  if (-not $it -and $script:items.Count -gt 0) { $it = $script:items[0] }
  if (-not $it) {
    $info.Title = (T 'queue.22')
    $info.Keys = [string[]]@(); $info.Vals = [string[]]@()
    $info.Note = (T 'queue.23'); $info.NoteAccent = $false
  } else {
    $p = $it.Probe
    $info.Title = $it.Fi.Name
    if (-not $p.Done) {
      $info.Keys = [string[]]@((T 'queue.24')); $info.Vals = [string[]]@((Fmt-Size $it.Fi.Length))
      $info.Note = (T 'queue.25'); $info.NoteAccent = $false
    } elseif (-not $p.VCodec) {
      $info.Keys = [string[]]@((T 'queue.24')); $info.Vals = [string[]]@((Fmt-Size $it.Fi.Length))
      $info.Note = (T 'queue.26'); $info.NoteAccent = $false
    } else {
      $res = '—'
      if ($p.Width -gt 0) { $res = ('{0}×{1}' -f $p.Width, $p.Height); if ($p.Fps -gt 0) { $res += ((T 'queue.27') -f $p.Fps) } }
      $v = Codec-Name $p.VCodec
      if ($p.BitDepth -gt 8) { $v += ((T 'queue.28') -f $p.BitDepth) }
      $hn = Hdr-Name $p.Transfer; if ($hn) { $v += (' · ' + $hn + ' → SDR') }
      $vb = $p.VBitrate; if ($vb -le 0) { $vb = $p.FBitrate }
      $subs = (T 'fmt.09'); if ($p.SubCount -gt 0) { $subs = (Pl $p.SubCount 'tracks') + (T 'queue.29') }
      $size = Fmt-Size $it.Fi.Length
      $time = '—'
      if ($it.Adv) {
        $size = ('{0}  →  ~{1}' -f (Fmt-Size $it.Fi.Length), (Fmt-Size $it.Adv.EstBytes))
        $how = $(if ($p.VCodec -eq 'h264') { (T 'how.copy') } elseif ($it.Adv.Gpu) { (T 'queue.30') } else { (T 'queue.31') })
        $time = ((Fmt-Short $it.Adv.EstSec) + ' · ' + $how)
      }
      if ($it.State -eq 'done' -and $it.OutBytes) { $size = ('{0}  →  {1}' -f (Fmt-Size $it.Fi.Length), (Fmt-Size $it.OutBytes)); $time = Fmt-Elapsed $it.Took }
      $info.Keys = [string[]]@((T 'main.29'), (T 'queue.32'), (T 'queue.33'), (T 'queue.34'), (T 'main.26'), (T 'queue.35'), (T 'queue.24'), (T 'queue.36'))
      $info.Vals = [string[]]@($res, $v, (Fmt-Rate $vb), (Fmt-Dur $p.Duration), (Audio-Name $p), $subs, $size, $time)
      if ($p.VCodec -eq 'h264') { $info.Note = (T 'queue.37'); $info.NoteAccent = $false }
      elseif ($it.State -eq 'fail' -and $it.Err) { $info.Note = $it.Err + (T 'queue.38'); $info.NoteAccent = $false }
      else { $info.Note = $it.Why; $info.NoteAccent = ($script:cfg.mode -eq 'auto') }
    }
  }
  $info.Invalidate()
  Layout-Side
}
function Waiting-Items { return @($script:items | Where-Object { $_.State -eq 'wait' -or $_.State -eq 'stopped' }) }
function Update-Summary {
  $n = $script:items.Count
  $qCount.Text = $(if ($n -eq 0) { (T 'queue.39') } else { Pl $n 'files' })
  $btnQClear.Visible = ($n -gt 0)
  if ($script:running) { return }
  $w = @(Waiting-Items)
  $btnStart.Enabled = ($w.Count -gt 0)
  if ($n -eq 0) {
    $st1.Text = (T 'queue.40')
    $st2.Text = (T 'queue.41')
    $bar.Value = 0
    return
  }
  if ($w.Count -eq 0) {
    if (-not $script:lastSummary) { $st1.Text = (T 'queue.42'); $st2.Text = (T 'queue.43') }
    return
  }
  $script:lastSummary = $false
  $bar.Value = 0
  $pend = @($w | Where-Object { -not $_.Probe.Done }).Count
  $inB = 0.0; $outB = 0.0; $sec = 0.0
  foreach ($it in $w) {
    $inB += [double]$it.Fi.Length
    if ($it.Adv) { $outB += $it.Adv.EstBytes; $sec += $it.Adv.EstSec } else { $outB += [double]$it.Fi.Length }
  }
  $st1.Text = ((T 'queue.44') -f (Pl $w.Count 'files'), (Fmt-Size $inB), (Fmt-Size $outB))
  if ($pend -gt 0) { $st2.Text = ((T 'queue.45') -f $pend) }
  else {
    $par = [Math]::Max(1, [int]$script:cfg.parallel)
    $how = $(if (Use-Gpu) { Gpu-Label $script:cfg.gpuEnc } else { (T 'queue.46') })
    $q = $(if ($script:cfg.mode -eq 'auto') { (T 'queue.47') } else { 'CRF ' + $script:cfg.crf })
    $st2.Text = ((T 'queue.48') -f (Fmt-Eta ($sec / [Math]::Min($par, [Math]::Max(1, $w.Count)) * $(if ($par -gt 1) { 1.25 } else { 1 }))), $how, $q)
  }
}
function Update-Empty {
  $empty = ($script:items.Count -eq 0)
  $list.Visible = -not $empty
  $gap.Visible = -not $empty
  if ($empty) { $drop.Dock = 'Fill'; $drop.Compact = $false } else { $drop.Dock = 'Top'; $drop.Height = 56; $drop.Compact = $true }
  $btnDFiles.Visible = $empty; $btnDFolder.Visible = $empty
  Layout-Drop
}
function Recompute-All {
  foreach ($it in $script:items) {
    if ($it.State -eq 'wait' -or $it.State -eq 'stopped') { if ($it.Probe.Done) { Update-Advice $it }; Update-Row $it }
  }
  $list.Changed()
  Update-Info
  Update-Summary
  Update-Habit
  Update-CrfText
  Update-AccelText
}
function Make-Job($fi) {
  $row = New-Object KH264.FRow
  $row.Name = $fi.Name; $row.Meta = (Fmt-Size $fi.Length); $row.Status = (T 'queue.11'); $row.Kind = 5
  $pr = [KH264.Prober]::Begin($fi.FullName)
  $row.Probe = $pr
  $it = @{ Path = $fi.FullName; Fi = $fi; Row = $row; Probe = $pr; State = 'wait'; Shown = $false; InRun = $false; Decision = $null
           Adv = $null; Why = ''; Crf = 0; Preset = 'medium'; K = 0; Runner = $null; LogTail = ''; Err = ''; OutBytes = 0; Took = 0 }
  $row.Tag = $it
  return $it
}
function Add-Paths($paths, [bool]$quiet) {
  $files = New-Object System.Collections.ArrayList
  $tooLong = 0; $unread = 0
  $oldCur = $form.Cursor
  try { $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor } catch {}
  foreach ($p0 in @($paths)) {
    $p = [string]$p0
    if (-not $p) { continue }
    if ($p.Length -ge 260) { $tooLong++; continue }
    try {
      if (Test-Path -LiteralPath $p -PathType Container) {
        $gcErr = $null
        foreach ($f in @(Get-ChildItem -LiteralPath $p -ErrorAction SilentlyContinue -ErrorVariable gcErr | Where-Object { -not $_.PSIsContainer } | Sort-Object Name)) {
          if ((Is-Video $f.Name) -and -not $f.Name.StartsWith('.tmp_')) { [void]$files.Add($f) }
        }
        foreach ($e in @($gcErr)) { if ($e -and $e.Exception -is [IO.PathTooLongException]) { $tooLong++ } elseif ($e) { $unread++ } }
      } elseif ((Test-Path -LiteralPath $p -PathType Leaf) -and (Is-Video $p)) { [void]$files.Add((Get-Item -LiteralPath $p)) }
    } catch {
      if ($_.Exception -is [IO.PathTooLongException]) { $tooLong++ } else { $unread++ }
      Log ((T 'log.addfail') -f $p, $_.Exception.Message)
    }
  }
  try { $form.Cursor = $oldCur } catch {}
  if ($tooLong -gt 0) {
    Log ((T 'log.toolong') -f $tooLong)
    if (-not $quiet) { Say 'alert' (T 'add.toolong.title') ((T 'add.toolong.text') -f (Pl $tooLong 'files')) }
  }
  if ($files.Count -eq 0) {
    if (-not $quiet -and $tooLong -eq 0) {
      if ($unread -gt 0) { Say 'alert' (T 'queue.49') (T 'queue.50') }
      else { Say 'info' (T 'queue.51') (T 'queue.52') }
    }
    return 0
  }
  $have = @{}
  foreach ($it in $script:items) { if (@('wait', 'run', 'stopped') -contains $it.State) { $have[$it.Path.ToLower()] = 1 } }
  $added = 0
  foreach ($fi in $files) {
    $k = $fi.FullName.ToLower()
    if ($have.ContainsKey($k)) { continue }
    $have[$k] = 1
    $it = Make-Job $fi
    if ($script:running) { $it.InRun = $true }
    [void]$script:items.Add($it)
    $list.Rows.Add($it.Row)
    $added++
  }
  if ($added -eq 0) {
    if (-not $quiet) { Say 'info' (T 'queue.53') (T 'queue.54') }
    return 0
  }
  $script:queueDirty = $true
  $script:lastSummary = $false
  Update-Empty
  if ($list.Selected -lt 0) { $list.Selected = $script:items.Count - $added }
  Recompute-All
  if ($script:running) { Log ((T 'queue.55') + (Pl $added 'files') + (T 'queue.56')) }
  else {
    Log ((T 'queue.55') + (Pl $added 'files') + '.')
    if (-not $quiet -and $script:cfg.autoStart -eq 1) { Start-Run $null $true }
  }
  return $added
}
function Remove-Job($it) {
  if (-not $it) { return }
  if ($it.State -eq 'run') { Say 'info' (T 'queue.57') (T 'queue.58'); return }
  [void]$list.Rows.Remove($it.Row)
  $script:items.Remove($it)
  $script:queueDirty = $true
  $list.Changed()
  Update-Empty
  Update-Info; Update-Summary
}
function Clear-Queue {
  foreach ($it in @($script:items)) { if ($it.State -ne 'run') { [void]$list.Rows.Remove($it.Row); $script:items.Remove($it) } }
  $script:queueDirty = $true; $script:lastSummary = $false
  $list.Selected = -1
  $list.Changed(); Update-Empty; Update-Info; Update-Summary
}
function Pick-Files {
  $dlg = New-Object System.Windows.Forms.OpenFileDialog
  $dlg.Multiselect = $true; $dlg.Title = (T 'queue.59')
  $dlg.Filter = (T 'queue.60')
  $was = Timer-Pause
  try { if ($dlg.ShowDialog($form) -eq 'OK') { [void](Add-Paths $dlg.FileNames $false) } } finally { Timer-Resume $was }
}
function Pick-Folder {
  $fb = New-Object System.Windows.Forms.FolderBrowserDialog
  $fb.Description = (T 'queue.61'); $fb.ShowNewFolderButton = $false
  $was = Timer-Pause
  try { if ($fb.ShowDialog($form) -eq 'OK') { [void](Add-Paths @($fb.SelectedPath) $false) } } finally { Timer-Resume $was }
}
function Pick-OutDir {
  $fb = New-Object System.Windows.Forms.FolderBrowserDialog
  $fb.Description = (T 'queue.62'); $fb.ShowNewFolderButton = $true
  if (Out-DirOk) { $fb.SelectedPath = $script:cfg.outDir }
  $was = Timer-Pause
  $ok = $false
  try { $ok = ($fb.ShowDialog($form) -eq 'OK') } finally { Timer-Resume $was }
  if (-not $ok) { return $false }
  $script:cfg.outDir = $fb.SelectedPath; $script:cfg.outMode = 'folder'
  Save-Settings; Update-OutLabel; Refresh-Binds
  return $true
}
function Update-OutLabel {
  if ($script:cfg.outMode -eq 'folder' -and (Out-DirOk)) { $outPath.Text = $script:cfg.outDir + "`r`n" + (T 'out.names') }
  elseif ($script:cfg.outMode -eq 'folder') { $outPath.Text = (T 'out.nofolder') + "`r`n" + (T 'out.names') }
  else { $outPath.Text = (T 'out.near') }
  if ($script:sOutLbl -and -not $script:sOutLbl.IsDisposed) { $script:sOutLbl.Text = $outPath.Text }
  Layout-Side
}
function Update-CrfText { $crfText.Text = ((T 'queue.63') -f $script:cfg.crf, (Crf-Word ([int]$script:cfg.crf))); foreach ($l in @($script:crfLbls)) { if ($l -and -not $l.IsDisposed) { $l.Text = $crfText.Text } } }
function Update-Habit {
  $hp = Hist-Top 'hPreset'; $hc = Hist-Top 'hCrf'
  if ($hp -or $hc) {
    $t = @(); if ($hc) { $t += "CRF $hc" }; if ($hp) { $t += ('«' + (Preset-Name $hp) + '»') }
    $habit.Text = (T 'queue.64') + ($t -join ', ')
  } else { $habit.Text = '' }
  if ($script:cfg.mode -eq 'auto') { $autoText.Text = (T 'queue.65') }
}

# --- Недороблені файли: список .tmp_, які зараз пишуться (щоб прибрати їх, якщо програму закрили аварійно) ---
$script:tmpList = Join-Path $script:dataDir 'active-tmp.txt'
function Save-ActiveTmp {
  $a = @(); foreach ($x in $script:active) { if ($x.Tmp) { $a += [string]$x.Tmp } }
  try { [IO.File]::WriteAllText($script:tmpList, ($a -join "`r`n"), (New-Object Text.UTF8Encoding($false))) } catch {}
}
function Clean-StaleTmp {
  if (-not $script:firstInstance) { return }   # друге вікно програми не чіпає файли першого
  if (-not (Test-Path -LiteralPath $script:tmpList)) { return }
  $lines = @(); try { $lines = @([IO.File]::ReadAllLines($script:tmpList, [Text.Encoding]::UTF8)) } catch { return }
  $n = 0
  foreach ($l in $lines) {
    try {
      if (-not $l -or -not ([IO.Path]::GetFileName($l)).StartsWith('.tmp_')) { continue }
      if ([IO.File]::Exists($l) -and [KH264.Native]::DeleteRetry($l, 1000)) { $n++ }
    } catch {}
  }
  try { [IO.File]::Delete($script:tmpList) } catch {}
  if ($n -gt 0) { Log ((T 'queue.66') + $n) }
}

# --- Збереження черги між запусками ---
$script:queueFile = Join-Path $script:dataDir 'queue.txt'
function Save-Queue([bool]$interrupted) {
  $paths = @($script:items | Where-Object { @('wait', 'run', 'stopped') -contains $_.State } | ForEach-Object { $_.Path })
  $txt = 'interrupted=' + $(if ($interrupted -and $paths.Count -gt 0) { '1' } else { '0' }) + "`r`n" + ($paths -join "`r`n")
  if ($txt -eq $script:lastQueueText) { return }
  try { [IO.File]::WriteAllText($script:queueFile, $txt, (New-Object Text.UTF8Encoding($false))); $script:lastQueueText = $txt } catch {}
}
function Restore-Queue {
  if (-not (Test-Path -LiteralPath $script:queueFile)) { return }
  $lines = @()
  try { $lines = @([IO.File]::ReadAllLines($script:queueFile, [Text.Encoding]::UTF8)) } catch { return }
  if ($lines.Count -lt 2) { return }
  $intr = ($lines[0].Trim() -eq 'interrupted=1')
  $paths = @()
  foreach ($l in $lines[1..($lines.Count - 1)]) { try { if ($l -and (Test-Path -LiteralPath $l -PathType Leaf)) { $paths += $l } } catch {} }
  if ($paths.Count -eq 0) { return }
  $n = Add-Paths $paths $true
  if ($n -le 0) { return }
  if ($intr) {
    $r = Ask 'clock' (T 'queue.67') ((T 'queue.68') + (Pl $n 'videos') + (T 'queue.69')) @((T 'queue.70'), (T 'queue.71')) 1 0
    if ($r -eq 1) { Start-Run $null $true }
  } else {
    Log ((T 'queue.72') + (Pl $n 'files') + '.')
  }
}

# ================= 12. Конвертація =================
function Q($a) { ($a | ForEach-Object { '"' + ([string]$_ -replace '"', '\"') + '"' }) -join ' ' }

function Check-Space([string]$dir, [double]$need) {
  try {
    $free = [double][KH264.Native]::FreeBytes($dir)
    if ($free -ge 0 -and $free -lt ($need + 300MB)) { return ((T 'conv.01') -f (Fmt-Size $need), (Fmt-Size $free)) }
    $root = [IO.Path]::GetPathRoot($dir)
    if ($need -gt 3.9e9 -and $root -match '^[A-Za-z]:') {
      $d = New-Object IO.DriveInfo($root)
      if ($d.DriveFormat -eq 'FAT32') { return (T 'conv.02') }
    }
  } catch {}
  return $null
}
function Gpu-Venc([string]$enc, [int]$crf) {
  switch ($enc) {
    'h264_nvenc' { return @('-c:v', 'h264_nvenc', '-preset', 'p5', '-rc', 'vbr', '-cq', ([string]($crf + 1)), '-b:v', '0', '-profile:v', 'high') }
    'h264_qsv' { return @('-c:v', 'h264_qsv', '-preset', 'medium', '-global_quality', ([string]($crf + 1))) }
    'h264_amf' { return @('-c:v', 'h264_amf', '-quality', 'balanced', '-rc', 'cqp', '-qp_i', ([string]$crf), '-qp_p', ([string]($crf + 2)), '-qp_b', ([string]($crf + 2))) }
  }
  return @()
}
function Build-Job($it) {
  $fi = $it.Fi; $pr = $it.Probe
  $outDir = Get-OutDir $it
  if (-not (Test-Path -LiteralPath $outDir)) { [void][IO.Directory]::CreateDirectory($outDir) }
  $fx = Get-Fmt $fi; $fmt = $fx[0]; $oext = $fx[1]
  if ($pr.VCodec -eq 'h264') { $oext = $fi.Extension }
  $it.Out = Join-Path $outDir ($fi.BaseName + '_x264' + $oext)
  $it.Tmp = Join-Path $outDir ('.tmp_' + $fi.BaseName + '_x264' + $oext)
  $it.OutDir = $outDir
  $it.Dur = [double]$pr.Duration
  $it.Copy = ($pr.VCodec -eq 'h264')
  $it.Names = @()
  if ($it.Copy) {
    $it.Attempts = @(, @('copy'))
    $it.Names = @('copy')
    $it.Need = [double]$fi.Length
    return
  }
  # Відео: фільтри (HDR iPhone -> SDR, роздільність, 8 біт 4:2:0)
  $scale = ''
  if ($script:cfg.res -eq '1080' -or $script:cfg.res -eq '720') {
    $h = $script:cfg.res
    $scale = "scale='if(gte(iw,ih),-2,trunc(min($h,iw)/2)*2)':'if(gte(iw,ih),trunc(min($h,ih)/2)*2,-2)',"
  } elseif (($pr.Width % 2) -ne 0 -or ($pr.Height % 2) -ne 0 -or $pr.Width -le 0 -or $pr.Height -le 0) {
    # непарна (або невідома) ширина чи висота: H.264 4:2:0 потребує парних розмірів
    $scale = 'scale=trunc(iw/2)*2:trunc(ih/2)*2,'
  }
  $tm = @('')
  if (@('arib-std-b67', 'smpte2084') -contains $pr.Transfer) {
    $tm = @('zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,',
            'colorspace=all=bt709:iall=bt2020:itrc=bt2020-10,')
  }
  # Звук: копіювати (якщо контейнер дозволяє) або AAC
  $okCopy = @('aac', 'mp3', 'ac3', 'eac3', 'alac', '')
  if ($fmt -eq 'matroska') { $okCopy = @($pr.ACodec) }
  if ($fmt -eq 'mov') { $okCopy += @('pcm_s16le', 'pcm_s24le', 'pcm_s16be', 'pcm_s24be') }
  $audios = @()
  if ($script:cfg.audio -eq 'copy' -and ($okCopy -contains $pr.ACodec)) { $audios += , @('-c:a', 'copy') }
  $audios += , @('-c:a', 'aac', '-b:a', '192k')
  if ($script:cfg.audio -eq 'copy' -and -not ($okCopy -contains $pr.ACodec)) { Log ((T 'log.audioreenc') -f $fi.Name, $pr.ACodec, $oext.TrimStart('.')) }

  $head = @('-hide_banner', '-nostdin', '-y', '-loglevel', 'error', '-nostats', '-progress', 'pipe:1', '-i', $fi.FullName,
            '-map', '0:v:0', '-map', '0:a?', '-map_metadata', '0') + $script:syncOpt
  $tail = @('-f', $fmt)
  if ($fmt -ne 'matroska') { $tail = @('-movflags', '+faststart+use_metadata_tags', '-f', $fmt) }
  $encs = @()
  if (Use-Gpu) { $encs += [string]$script:cfg.gpuEnc }
  $encs += 'libx264'
  $att = New-Object System.Collections.ArrayList
  $names = New-Object System.Collections.ArrayList
  foreach ($enc in $encs) {
    if ($enc -eq 'libx264') { $venc = @('-c:v', 'libx264', '-preset', [string]$it.Preset, '-crf', ([string][int]$it.Crf)); $pix = 'format=yuv420p'; $nm = 'x264' }
    else { $venc = Gpu-Venc $enc ([int]$it.Crf); $pix = $(if ($enc -eq 'h264_qsv') { 'format=nv12' } else { 'format=yuv420p' }); $nm = $enc -replace '^h264_', '' }
    foreach ($t in $tm) {
      foreach ($a in $audios) {
        [void]$att.Add($head + @('-vf', ($t + $scale + $pix)) + $venc + $a + $tail + @($it.Tmp))
        [void]$names.Add($nm)
      }
    }
  }
  $it.Attempts = $att
  $it.Names = $names
  $est = 0.0; if ($it.Adv) { $est = [double]$it.Adv.EstBytes }
  $it.Need = [Math]::Max($est * 1.25, 50MB)
}
function Start-Attempt($it) {
  $r = New-Object KH264.Runner
  $it.Runner = $r
  $r.OutTimeSec = 0
  if ($it.Copy) {
    $cmdBox.Text = 'copy: "' + $it.Fi.FullName + '" → "' + $it.Tmp + '"'
    [void]$r.StartCopy($it.Fi.FullName, $it.Tmp)
    return
  }
  $exe = $script:FF; $a1 = Q $it.Attempts[$it.K]
  if ($it.K -gt 0) {
    $prev = [string]$it.Names[$it.K - 1]; $cur = [string]$it.Names[$it.K]
    if ($prev -ne 'x264' -and $cur -eq 'x264') { Log ((T 'log.gpufallback') -f $it.Fi.Name) }
    else { Log ((T 'log.retry') -f $it.Fi.Name, ($it.K + 1)) }
  }
  $cmdBox.Text = '"' + $exe + '" ' + $a1
  if (-not $r.Start($exe, $a1, ($script:cfg.lowPrio -eq 1))) { $t = $r.TakeLog(); if ($t) { Log $t } }
}
function Friendly-Error([string]$t) {
  if ($t -match 'No space left|not enough space|There is not enough space|Disk full|недостаточно места|недостатньо місця') { return (T 'conv.03') }
  if ($t -match 'being used by another process|used by another process|занят другим процессом|використовується іншим процесом') { return (T 'conv.04') }
  if ($t -match 'PathTooLong|path is too long|too long') { return (T 'conv.05') }
  if ($t -match 'not divisible by 2|width not divisible|height not divisible') { return (T 'conv.06') }
  if ($t -match 'Unrecognized option|Option not found') { return (T 'conv.07') }
  if ($t -match 'Permission denied|Access is denied|Отказано в доступе|Відмовлено в доступі') { return (T 'conv.08') }
  if ($t -match 'No such file|cannot find the file|не удается найти') { return (T 'conv.09') }
  if ($t -match 'Invalid data found|moov atom not found|could not find codec parameters|Invalid NAL|End of file|corrupt') { return (T 'conv.10') }
  return (T 'conv.11')
}
function Fail-Item($it, [string]$msg) {
  $it.State = 'fail'; $it.Err = $msg; $script:badN++
  $it.Row.Status = (T 'conv.12'); $it.Row.Right = $msg.TrimEnd('.')
  Update-Row $it
}
function Read-Why([string]$w) {
  switch ($w) {
    'busy' { return (T 'conv.04') }
    'denied' { return (T 'conv.13') }
    'missing' { return (T 'conv.09') }
    'long' { return (T 'conv.05') }
  }
  return (T 'conv.14')
}
function Begin-Job($it) {
  try { Build-Job $it } catch {
    $m = [string]$_.Exception.Message
    if ($m -eq 'OUTDIR') { Fail-Item $it (T 'conv.15'); Log ((T 'log.outdir') -f $it.Fi.Name, $script:cfg.outDir); return }
    if ($_.Exception -is [IO.PathTooLongException]) { Fail-Item $it (T 'conv.05'); Log "$($it.Fi.Name): $m"; return }
    if ($_.Exception -is [UnauthorizedAccessException]) { Fail-Item $it (T 'conv.16'); Log "$($it.Fi.Name): $m"; return }
    Fail-Item $it (T 'conv.17'); Log ("$($it.Fi.Name): " + $m); return
  }
  if ($it.Tmp.Length -ge 255 -or $it.Out.Length -ge 250) {
    Fail-Item $it (T 'conv.18'); Log ((T 'log.outlong') -f $it.Fi.Name, $it.Out); return
  }
  $rw = [KH264.Native]::CanRead($it.Fi.FullName)
  if ($rw) { Fail-Item $it (Read-Why $rw); Log ((T 'log.noread') -f $it.Fi.Name, $rw); return }
  $ww = [KH264.Native]::CanWrite($it.OutDir)
  if ($ww) {
    $msg = $(if ($ww -eq 'denied') { (T 'conv.19') + $it.OutDir + (T 'conv.20') } else { (T 'conv.21') + $it.OutDir + '».' })
    Fail-Item $it $msg; Log ((T 'log.nowrite') -f $it.Fi.Name, $ww); return
  }
  $err = Check-Space $it.OutDir $it.Need
  if ($err) { Fail-Item $it ($err + '.'); Log "$($it.Fi.Name): $err"; return }
  $it.State = 'run'; $it.K = 0; $it.T0 = Get-Date; $it.LogTail = ''
  $it.Row.Kind = 1; $it.Row.Progress = 0; $it.Row.Shown = 0; $it.Row.Removable = $false
  $it.Row.Status = $(if ($it.Copy) { (T 'conv.22') } else { (T 'conv.23') }); $it.Row.Right = ''
  [void]$script:active.Add($it)
  Save-ActiveTmp
  $idx = $list.Rows.IndexOf($it.Row); if ($idx -ge 0) { $list.EnsureVisible($idx) }
  if ($it.Copy) { Log ((T 'log.startcopy') -f $it.Fi.Name, [IO.Path]::GetFileName($it.Out)) }
  else {
    $how = $(if ([string]$it.Names[0] -ne 'x264') { Gpu-Label $script:cfg.gpuEnc } else { 'x264, preset ' + $it.Preset })
    Log ((T 'log.start') -f $it.Fi.Name, [IO.Path]::GetFileName($it.Out), $how, $it.Crf, $script:cfg.audio, $script:cfg.res)
  }
  Start-Attempt $it
}
function Ask-H264($it) {
  $r = Ask 'info' (T 'h264.title') ((T 'h264.text') -f $it.Fi.Name) @((T 'h264.copy'), (T 'h264.skip')) 1 1
  if ($r -eq 0) { return 'copy' }
  return 'skip'
}
function Pick-Next {
  $script:waitProbe = $false
  foreach ($it in @($script:items)) {
    if (-not $it.InRun -or $it.State -ne 'wait') { continue }
    if ($script:onlyItem -and -not [object]::ReferenceEquals($it, $script:onlyItem)) { continue }
    if (-not $it.Probe.Done) { $script:waitProbe = $true; continue }
    if (-not $it.Probe.VCodec) { Fail-Item $it (T 'conv.24'); Log ((T 'log.notvideo') -f $it.Fi.Name); continue }
    if ($it.Probe.VCodec -eq 'h264' -and -not $it.Decision) {
      $d = $script:runH264
      if (-not $d) {
        if ($script:cfg.h264 -ne 'ask') { $d = [string]$script:cfg.h264 } else { $d = Ask-H264 $it; $script:runH264 = $d }
      }
      $it.Decision = $d
    }
    if ($it.Decision -eq 'skip') { $it.State = 'skip'; $script:skipN++; Update-Row $it; Log ((T 'log.skipped') -f $it.Fi.Name); continue }
    if (-not $it.Adv) { Update-Advice $it }
    return $it
  }
  return $null
}
function Next-Jobs {
  if (-not $script:running -or $script:paused) { return }
  $slots = [Math]::Max(1, [int]$script:cfg.parallel)
  while ($script:active.Count -lt $slots) {
    $it = Pick-Next
    if (-not $it) { break }
    Begin-Job $it
    if (-not $script:running) { return }
  }
  $list.Changed()
  if ($script:active.Count -eq 0 -and -not $script:waitProbe) { Finish-Run }
}
function Finish-Job($it, [bool]$ok) {
  [void]$script:active.Remove($it)
  $it.Took = ((Get-Date) - $it.T0).TotalSeconds
  if ($ok) {
    try {
      $out = $it.Out; $n = 2
      while (Test-Path -LiteralPath $out) {
        $out = Join-Path ([IO.Path]::GetDirectoryName($it.Out)) ([IO.Path]::GetFileNameWithoutExtension($it.Out) + " ($n)" + [IO.Path]::GetExtension($it.Out)); $n++
      }
      [IO.File]::Move($it.Tmp, $out)
      $o = New-Object IO.FileInfo($out)
      try { $o.CreationTime = $it.Fi.CreationTime; $o.LastWriteTime = $it.Fi.LastWriteTime } catch { Log ((T 'log.nodates') -f $it.Fi.Name, $_.Exception.Message) }
      $o.Refresh()
      $it.State = 'done'; $it.OutPath = $out; $it.OutBytes = [double]$o.Length; $script:okN++
      if (-not $it.Copy) { $script:inBytes += [double]$it.Fi.Length; $script:outBytes += [double]$o.Length }
      $it.Row.Kind = 2; $it.Row.Progress = 1
      $it.Row.Status = $(if ($it.Copy) { (T 'conv.25') } else { (T 'conv.26') })
      $pct = ''
      if (-not $it.Copy -and $it.Fi.Length -gt 0) { $d = [int][Math]::Round((1 - [double]$o.Length / [double]$it.Fi.Length) * 100); if ($d -gt 0) { $pct = "  (−$d%)" } elseif ($d -lt 0) { $pct = ('  (+{0}%)' -f (-$d)) } }
      $it.Row.Right = ('{0} → {1}{2}  ·  {3}' -f (Fmt-Size $it.Fi.Length), (Fmt-Size $o.Length), $pct, (Fmt-Elapsed $it.Took))
      $script:lastOut = $it.OutDir
      Log ((T 'log.done') -f $it.Fi.Name, $out, (Fmt-Size $o.Length), (Fmt-Elapsed $it.Took))
    } catch { $ok = $false; $it.LogTail += "`n" + $_.Exception.Message; Log ((T 'log.savefail') -f $it.Fi.Name, $_.Exception.Message) }
  }
  if (-not $ok) {
    [void][KH264.Native]::DeleteRetry($it.Tmp, 3000)
    Fail-Item $it (Friendly-Error $it.LogTail)
  }
  Save-ActiveTmp
  $it.Row.Removable = $true
  $it.Runner = $null
  $script:queueDirty = $true
  if ([object]::ReferenceEquals((Sel-Item), $it)) { Update-Info }
}
function Set-Running([bool]$on) {
  $script:running = $on
  if (-not $on) { $script:paused = $false; $btnPause.Text = (T 'main.06'); $btnPause.Icon = 'pause'; $script:onlyItem = $null }
  $btnQClear.Enabled = -not $on
  [KH264.Native]::StayAwake($on)
  Layout-Bottom
}
function Start-Run($only, [bool]$quiet) {
  if ($script:running) { return }
  if ($only) { $cands = @($only | Where-Object { @('wait', 'stopped', 'fail', 'skip') -contains $_.State }) }
  else { $cands = @(Waiting-Items) }
  if ($cands.Count -eq 0) {
    if (-not $quiet) {
      if ($script:items.Count -eq 0) { Say 'info' (T 'conv.27') (T 'conv.28') }
      else { Say 'info' (T 'conv.29') (T 'conv.30') }
    }
    return
  }
  if ($script:cfg.outMode -eq 'folder' -and -not (Out-DirOk)) { if (-not (Pick-OutDir)) { return } }
  # Місце на дисках (за прогнозом)
  $need = @{}
  foreach ($it in $cands) {
    $root = [IO.Path]::GetPathRoot((Get-OutDir $it))
    $b = [double]$it.Fi.Length
    if ($it.Adv) { $b = [double]$it.Adv.EstBytes * 1.15 }
    $need[$root] = [double]$need[$root] + $b
  }
  foreach ($root in @($need.Keys)) {
    $free = [double][KH264.Native]::FreeBytes($root)
    if ($free -ge 0 -and $free -lt ($need[$root] + 300MB)) {
      $r = Ask 'alert' (T 'conv.31') ((T 'conv.32') -f $root.TrimEnd('\'), (Fmt-Size $free), (Fmt-Size $need[$root])) @((T 'conv.33'), (T 'conv.34')) 0 0
      if ($r -ne 1) { return }
    }
  }
  foreach ($it in $script:items) { $it.InRun = $false }
  foreach ($it in $cands) {
    $it.State = 'wait'; $it.InRun = $true; $it.Decision = $null; $it.Err = ''
    $it.Row.Progress = 0; $it.Row.Shown = 0
    Update-Row $it
  }
  $script:onlyItem = $(if ($only) { $only } else { $null })
  $script:runH264 = $null
  $script:okN = 0; $script:badN = 0; $script:skipN = 0; $script:inBytes = 0.0; $script:outBytes = 0.0
  $script:runStart = Get-Date; $script:pausedSec = 0.0; $script:pauseAt = $null
  $script:lastSummary = $false
  # Звички
  if ($script:cfg.mode -eq 'manual') { $script:cfg.nManual = [int]$script:cfg.nManual + 1; Hist-Add 'hPreset' ([string]$script:cfg.preset); Hist-Add 'hCrf' ([string]$script:cfg.crf) }
  else { $script:cfg.nAuto = [int]$script:cfg.nAuto + 1 }
  Save-Settings
  Set-Running $true
  $st1.Text = (T 'conv.23'); $st2.Text = ''
  Log ((T 'conv.35') + (Pl $cands.Count 'files') + ' ===')
  $script:queueDirty = $true
  Next-Jobs
}
function Finish-Run {
  if (-not $script:running) { return }
  Set-Running $false
  $elapsed = ((Get-Date) - $script:runStart).TotalSeconds - $script:pausedSec
  $bar.Value = 1
  $saved = $script:inBytes - $script:outBytes
  $t1 = (T 'conv.36') + (Pl $script:okN 'files')
  if ($script:badN -gt 0) { $t1 += ((T 'conv.37') -f $script:badN) }
  if ($script:skipN -gt 0) { $t1 += ((T 'conv.38') -f $script:skipN) }
  $t2 = (T 'conv.39') + (Fmt-Elapsed $elapsed)
  if ($saved -gt 1MB) { $t2 = ((T 'conv.40') -f (Fmt-Size $saved)) + $t2 }
  $st1.Text = $t1; $st2.Text = $t2
  $script:lastSummary = $true
  $script:queueDirty = $true
  Log "=== $t1, $t2 ==="
  Recompute-All
  [System.Media.SystemSounds]::Asterisk.Play()
  if ($form.WindowState -eq 'Minimized' -or -not $form.ContainsFocus) {
    try { $script:tray.Visible = $true; $script:tray.ShowBalloonTip(8000, 'Konvi', ($t1 + "`n" + $t2), 'Info') } catch {}
  }
  if ($form.WindowState -ne 'Minimized') {
    $keys = @((T 'conv.41'), (T 'conv.42'), (T 'queue.18'), (T 'conv.43'), (T 'conv.44'))
    $savedTxt = $(if ($saved -gt 0) { Fmt-Size $saved } else { '—' })
    $vals = @([string]$script:okN, [string]$script:badN, [string]$script:skipN, $savedTxt, (Fmt-Elapsed $elapsed))
    $text = $(if ($script:badN -gt 0) { (T 'conv.45') } else { (T 'conv.46') })
    $icon = $(if ($script:badN -gt 0) { 'alert' } else { 'check' })
    $btns = @((T 'conv.26')); $prim = 0
    if ($script:lastOut) { $btns = @((T 'main.09'), (T 'conv.26')); $prim = 1 }
    $r = Ask-Stats $icon (T 'conv.47') $text $keys $vals $btns $prim $prim
    if ($script:lastOut -and $r -eq 0) { Open-OutFolder }
  }
}
function Stop-Run {
  foreach ($it in @($script:active)) {
    if ($it.Runner) { $it.Runner.Kill() }
    if (-not [KH264.Native]::DeleteRetry($it.Tmp, 5000)) { Log ((T 'log.tmpleft') -f $it.Tmp) }
    $it.State = 'stopped'; $it.Runner = $null; $it.Row.Removable = $true
    Update-Row $it
    Log ((T 'log.stopped') -f $it.Fi.Name)
  }
  $script:active.Clear()
  Save-ActiveTmp
  foreach ($it in $script:items) { $it.InRun = $false }
  Set-Running $false
  $st1.Text = (T 'queue.20')
  $st2.Text = (T 'conv.48')
  $script:lastSummary = $true
  $bar.Value = 0
  $script:queueDirty = $true
  $list.Changed()
}
function Toggle-Pause {
  if (-not $script:running) { return }
  if ($script:paused) {
    foreach ($it in $script:active) { if ($it.Runner) { $it.Runner.Resume() } }
    if ($script:pauseAt) { $script:pausedSec += ((Get-Date) - $script:pauseAt).TotalSeconds }
    $script:paused = $false; $btnPause.Text = (T 'main.06'); $btnPause.FitWidth(124); $btnPause.Icon = 'pause'; Log (T 'conv.49'); Layout-Bottom
    Next-Jobs
  } else {
    foreach ($it in $script:active) { if ($it.Runner) { $it.Runner.Pause() } }
    $script:pauseAt = Get-Date
    $script:paused = $true; $btnPause.Text = (T 'queue.71'); $btnPause.FitWidth(124); $btnPause.Icon = 'play'; Log (T 'conv.50'); Layout-Bottom
    $st1.Text = (T 'main.06'); $st2.Text = (T 'conv.51')
  }
  $btnPause.Invalidate()
}
function Open-OutFolder { if ($script:lastOut -and (Test-Path -LiteralPath $script:lastOut)) { Start-Process explorer.exe -ArgumentList ('"' + $script:lastOut + '"') } }
function Confirm-Stop {
  if (-not $script:running) { return }
  $r = Ask 'alert' (T 'conv.52') (T 'conv.53') @((T 'conv.54'), (T 'main.07')) 0 0
  if ($r -eq 1) { Stop-Run }
}

# ================= Оновлення =================
$script:upd = $null; $script:updManual = $false
function Repo-Ok { return ([bool]$script:UpdateRepo -and $script:UpdateRepo -match '^[\w.-]+/[\w.-]+$' -and $script:UpdateRepo -notmatch 'YOUR-GITHUB-NAME') }
function Start-UpdateCheck([bool]$manual) {
  if ($script:upd -and -not $script:upd.Done) { return }
  if (-not (Repo-Ok)) { if ($manual) { Say 'info' (T 'upd.title.none') (T 'upd.norepo') }; return }
  $script:updManual = $manual
  $script:upd = [KH264.Updater]::Begin($script:UpdateRepo, $script:Version)
}
function On-UpdateDone {
  $u = $script:upd; $script:upd = $null
  if (-not $u.Ok) {
    Log ((T 'upd.log.fail') -f $u.Error)
    if ($script:updManual) { Say 'alert' (T 'upd.title.none') (T 'upd.offline') }
    return
  }
  $script:cfg.updLast = $u.Latest; Save-Settings
  if (-not $u.HasUpdate) {
    Log ((T 'upd.log.latest') -f $script:Version)
    if ($script:updManual) { Say 'check' (T 'upd.title.none') ((T 'upd.latest') -f $script:Version) }
    return
  }
  Log ((T 'upd.log.new') -f $u.Latest)
  $notes = ([string]$u.Notes).Trim()
  $notes = ($notes -replace '\r', '' -replace '(?m)^#+\s*', '' -replace '\*\*', '')
  if ($notes.Length -gt 700) { $notes = $notes.Substring(0, 700).TrimEnd() + '…' }
  if (-not $notes) { $notes = (T 'upd.nonotes') }
  $r = Ask 'info' ((T 'upd.title') -f $u.Latest) ((T 'upd.text') -f $script:Version, $notes) @((T 'upd.later'), (T 'upd.download')) 1 0
  if ($r -eq 1) { try { Start-Process $u.Url } catch { Say 'alert' (T 'upd.title.none') ((T 'upd.openfail') -f $u.Url) } }
}

# ================= 13. Таймер: прогрес, аналіз, черга, папка-спостерігач =================
$script:tick = 0
function Item-Weight($it) {
  if ($it.Adv -and $it.Adv.EstSec -gt 0) { return [double]$it.Adv.EstSec }
  return [Math]::Max(1.0, [double]$it.Probe.Duration)
}
function Update-Progress {
  $tot = 0.0; $doneW = 0.0
  foreach ($it in $script:items) {
    if (-not $it.InRun) { continue }
    $w = Item-Weight $it
    $tot += $w
    if (@('done', 'fail', 'skip') -contains $it.State) { $doneW += $w }
  }
  $actRemain = 0.0; $label = ''
  foreach ($it in $script:active) {
    $r = $it.Runner; if (-not $r) { continue }
    $w = Item-Weight $it
    $frac = 0.0
    if ($it.Copy) { $frac = [Math]::Min(1.0, [double]$r.CopyFrac) }
    elseif ($it.Dur -gt 0) { $frac = [Math]::Min(1.0, [double]$r.OutTimeSec / $it.Dur) }
    $doneW += $w * $frac
    $it.Row.Progress = $frac
    $sp = [double]$r.SpeedX
    $eta = ''
    if (-not $it.Copy -and $sp -gt 0) { $sec = ($it.Dur - [double]$r.OutTimeSec) / $sp; $actRemain += $sec; $eta = Fmt-Eta $sec }
    if ($it.Copy) { $it.Row.Status = ((T 'prog.01') -f [int]($frac * 100)) }
    elseif ($script:paused) { $it.Row.Status = ((T 'prog.02') -f [int]($frac * 100)) }
    elseif ($eta) { $it.Row.Status = ((T 'prog.03') -f [int]($frac * 100), $eta) }
    else { $it.Row.Status = ('{0}%' -f [int]($frac * 100)) }
    $nm = [string]$it.Names[$it.K]
    $how = $(if ($nm -eq 'x264') { 'x264' } elseif ($nm -eq 'copy') { (T 'how.copy') } else { $nm.ToUpper() })
    if (-not $it.Copy) { $it.Row.Right = ('{0}  ·  CRF {1}{2}' -f $how, $it.Crf, $(if ($sp -gt 0) { ('  ·  {0:0.0}x' -f $sp) } else { '' })) }
    if (-not $label) { $label = $it.Fi.Name }
  }
  $frac = 0.0; if ($tot -gt 0) { $frac = [Math]::Min(1.0, $doneW / $tot) }
  $bar.Value = $frac
  if ($script:paused) { return }
  $elapsed = ((Get-Date) - $script:runStart).TotalSeconds - $script:pausedSec
  $etaAll = -1
  if ($frac -gt 0.04 -and $elapsed -gt 8) { $etaAll = $elapsed * (1 - $frac) / $frac }
  else {
    $rest = 0.0
    foreach ($it in $script:items) { if ($it.InRun -and $it.State -eq 'wait') { $rest += (Item-Weight $it) } }
    $etaAll = ($rest / [Math]::Max(1, [int]$script:cfg.parallel)) + $actRemain
    if ($actRemain -le 0 -and $rest -le 0) { $etaAll = -1 }
  }
  $doneN = 0; $allN = 0
  foreach ($x in $script:items) { if ($x.InRun) { $allN++; if ($x.State -eq 'done' -or $x.State -eq 'fail' -or $x.State -eq 'skip') { $doneN++ } } }
  $cur = [Math]::Min($allN, $doneN + [Math]::Max(1, $script:active.Count))
  if ($script:active.Count -gt 1) { $st1.Text = ((T 'prog.04') -f $script:active.Count, $cur, $allN) }
  elseif ($label) { $st1.Text = ((T 'prog.05') -f $label, $cur, $allN) }
  $st2.Text = ((T 'prog.06') -f [int]($frac * 100), (Fmt-Eta $etaAll), (Fmt-Elapsed $elapsed))
}

function On-Tick {
  $script:tick++
  foreach ($l in [KH264.Guard]::Take()) { Log $l }
  # перетягнуті файли — уже після того, як Провідник відпустив мишку
  if ($script:pendingDrop.Count -gt 0) {
    $pd = @($script:pendingDrop); $script:pendingDrop.Clear()
    $was = Timer-Pause
    try { [void](Add-Paths $pd $false) } finally { Timer-Resume $was }
    return
  }
  if ($script:pendingAct) {
    $a = $script:pendingAct; $script:pendingAct = $null
    $was = Timer-Pause
    try { Do-MenuAction $a.Act $a.Item } finally { Timer-Resume $was }
    return
  }
  if ($script:hw -and $script:hw.Done -and -not $script:hwHandled) { $script:hwHandled = $true; On-HwDone }
  if ($script:upd -and $script:upd.Done -and -not $script:running) {
    $was = Timer-Pause
    try { On-UpdateDone } finally { Timer-Resume $was }
    return
  }
  # результати аналізу
  $changed = $false
  foreach ($it in $script:items) {
    if (-not $it.Shown -and $it.Probe.Done) {
      $it.Shown = $true; $changed = $true
      Update-Advice $it
      if ($it.State -eq 'wait') { Update-Row $it } else { $it.Row.Meta = Item-Meta $it }
    }
  }
  if ($changed) { $list.Changed(); Update-Info; Update-Summary }
  if (($script:tick % 4) -eq 0) { $list.Invalidate() }   # мініатюри з'являються у фоні
  if ($script:cfg.watchOn -eq 1 -and (($script:tick % 16) -eq 0 -or ($script:watchScan -and $script:watchScan.Done))) { Watch-Scan }
  if ($script:queueDirty -and ($script:tick % 8) -eq 0) { $script:queueDirty = $false; Save-Queue $script:running }
  if (-not $script:running) { return }

  foreach ($it in @($script:active)) {
    $r = $it.Runner
    if (-not $r) { continue }
    $lt = $r.TakeLog()
    if ($lt) {
      $it.LogTail = ($it.LogTail + $lt)
      if ($it.LogTail.Length -gt 6000) { $it.LogTail = $it.LogTail.Substring($it.LogTail.Length - 6000) }
      Log ('[ffmpeg] ' + $it.Fi.Name + ': ' + $lt)
    }
    if (-not $r.HasExited) { continue }
    $code = $r.ExitCode
    $rest = $r.TakeLog(); if ($rest) { $it.LogTail += $rest; Log ('[ffmpeg] ' + $it.Fi.Name + ': ' + $rest) }
    if ($code -eq 0) { Finish-Job $it $true; continue }
    $it.K++
    if ($it.K -lt $it.Attempts.Count) { Start-Attempt $it }
    else { Finish-Job $it $false }
  }
  if ($script:running) {
    Update-Progress
    $list.Changed()
    if ($script:active.Count -lt [Math]::Max(1, [int]$script:cfg.parallel)) { Next-Jobs }
  }
}
$script:timer = New-Object System.Windows.Forms.Timer
$script:timer.Interval = 250
$script:timer.add_Tick({ try { On-Tick } catch { [KH264.Guard]::Note((T 'prog.07') + $_.Exception.Message) } })

# --- Папка-спостерігач ---
$script:watchSeen = @{}
$script:watchCand = @{}
$script:watchFile = Join-Path $script:dataDir 'watch-seen.txt'
function Watch-DirOk { return ([bool]$script:cfg.watchDir -and (Test-Path -LiteralPath $script:cfg.watchDir -PathType Container)) }
function Watch-Load {
  $script:watchSeen = @{}; $script:watchCand = @{}
  if ($script:cfg.watchOn -ne 1 -or -not (Watch-DirOk)) { return }
  $known = @()
  try { if (Test-Path -LiteralPath $script:watchFile) { $known = @([IO.File]::ReadAllLines($script:watchFile, [Text.Encoding]::UTF8)) } } catch {}
  foreach ($k in $known) { if ($k) { $script:watchSeen[$k.ToLower()] = 1 } }
  if ($known.Count -eq 0) {
    # перший раз: те, що вже лежить у папці, вважаємо старим — беремо лише нові файли
    foreach ($f in (Watch-Files)) { $script:watchSeen[$f.FullName.ToLower()] = 1 }
    Watch-Save
  }
  Log ((T 'prog.08') + $script:cfg.watchDir)
}
function Watch-Files {
  if (-not (Watch-DirOk)) { return @() }
  return @(Get-ChildItem -LiteralPath $script:cfg.watchDir -ErrorAction SilentlyContinue | Where-Object {
    (-not $_.PSIsContainer) -and (Is-Video $_.Name) -and -not $_.Name.StartsWith('.tmp_') -and -not $_.BaseName.EndsWith('_x264') -and ($_.BaseName -notmatch '_x264 \(\d+\)$') })
}
function Watch-Save { try { [IO.File]::WriteAllText($script:watchFile, (@($script:watchSeen.Keys) -join "`r`n"), (New-Object Text.UTF8Encoding($false))) } catch {} }
$script:watchScan = $null
function Watch-Scan {
  if (-not $script:cfg.watchDir) { return }
  # список файлів збирається у фоні: мережевий диск чи флешка не підвішують вікно
  if (-not $script:watchScan) { $script:watchScan = [KH264.DirScan]::Begin([string]$script:cfg.watchDir); return }
  if (-not $script:watchScan.Done) { return }
  $sc = $script:watchScan; $script:watchScan = $null
  $ready = @()
  for ($i = 0; $i -lt $sc.Paths.Length; $i++) {
    $fp = [string]$sc.Paths[$i]; $nm = [IO.Path]::GetFileName($fp); $bn = [IO.Path]::GetFileNameWithoutExtension($fp)
    if (-not (Is-Video $nm) -or $nm.StartsWith('.tmp_') -or $bn.EndsWith('_x264') -or ($bn -match '_x264 \(\d+\)$')) { continue }
    $k = $fp.ToLower()
    if ($script:watchSeen.ContainsKey($k)) { continue }
    $sig = [string]$sc.Sizes[$i] + '|' + [string]$sc.Ticks[$i]
    if ($script:watchCand[$k] -eq $sig) { $ready += $fp; $script:watchSeen[$k] = 1; $script:watchCand.Remove($k) }
    else { $script:watchCand[$k] = $sig }   # файл ще копіюється — перевіримо наступного разу
  }
  if ($ready.Count -gt 0) {
    Watch-Save
    Log ((T 'prog.09') + $ready.Count)
    $n = Add-Paths $ready $true
    if ($n -gt 0 -and -not $script:running -and $script:cfg.autoStart -eq 1) { Start-Run $null $true }
  }
}
function Pick-WatchDir {
  $fb = New-Object System.Windows.Forms.FolderBrowserDialog
  $fb.Description = (T 'prog.10'); $fb.ShowNewFolderButton = $true
  if (Watch-DirOk) { $fb.SelectedPath = $script:cfg.watchDir }
  $was = Timer-Pause
  $ok = $false
  try { $ok = ($fb.ShowDialog($form) -eq 'OK') } finally { Timer-Resume $was }
  if (-not $ok) { return $false }
  $script:cfg.watchDir = $fb.SelectedPath
  try { if (Test-Path -LiteralPath $script:watchFile) { Remove-Item -LiteralPath $script:watchFile -Force } } catch {}
  Save-Settings
  return $true
}
function Update-WatchLabel {
  if ($script:sWatchLbl -and -not $script:sWatchLbl.IsDisposed) {
    $script:sWatchLbl.Text = $(if (Watch-DirOk) { $script:cfg.watchDir } else { (T 'prog.11') })
  }
}

# ================= 14. Прив'язка перемикачів до налаштувань =================
$script:binds = New-Object System.Collections.ArrayList
$script:crfLbls = New-Object System.Collections.ArrayList
$script:sOutLbl = $null; $script:sWatchLbl = $null
function Bind-Seg($c, [string]$key, $vals) {
  $c.Tag = @{ Key = $key; Vals = [string[]]$vals; Kind = 'seg' }
  [void]$script:binds.Add($c)
  $c.add_Changed({ param($s, $e) $t = $s.Tag; Set-Cfg $t.Key $t.Vals[$s.SelectedIndex] })
}
function Bind-Toggle($c, [string]$key) {
  $c.Tag = @{ Key = $key; Kind = 'tog' }
  [void]$script:binds.Add($c)
  $c.add_Changed({ param($s, $e) Set-Cfg $s.Tag.Key $(if ($s.Checked) { 1 } else { 0 }) })
}
function Bind-Slider($c, [string]$key) {
  $c.Tag = @{ Key = $key; Kind = 'sld' }
  [void]$script:binds.Add($c)
  $c.add_ValueChanged({ param($s, $e) Set-Cfg $s.Tag.Key $s.Value })
}
function Refresh-Binds {
  foreach ($c in @($script:binds)) {
    if ($c.IsDisposed) { $script:binds.Remove($c); continue }
    $t = $c.Tag; $v = [string]$script:cfg[$t.Key]
    if ($t.Kind -eq 'seg') { $i = [Array]::IndexOf($t.Vals, $v); if ($i -ge 0 -and $i -ne $c.SelectedIndex) { $c.SetNow($i) } }
    elseif ($t.Kind -eq 'tog') { $b = ($v -eq '1'); if ($c.Checked -ne $b) { $c.SetNow($b) } }
    elseif ($t.Kind -eq 'sld') { $n = 0; if ([int]::TryParse($v, [ref]$n) -and $c.Value -ne $n) { $c.SetNow($n) } }
  }
  $btnAdv.Icon = $(if ($script:cfg.advOpen -eq 1) { 'chev-down' } else { 'chev-right' }); $btnAdv.Invalidate()
}
function Repaint-All {
  $form.Invalidate($true)
  if ($script:setWin -and -not $script:setWin.IsDisposed) { $script:setWin.Invalidate($true) }
  $det.Invalidate($true)
}
function Set-Cfg([string]$k, $v) {
  if ($script:intKeys -contains $k) { $v = [int]$v }
  $old = $script:cfg[$k]
  if ([string]$old -eq [string]$v) { return }
  $script:cfg[$k] = $v
  if ($k -eq 'outMode') {
    if ($v -eq 'folder' -and -not (Out-DirOk)) { if (-not (Pick-OutDir)) { $script:cfg.outMode = $old } }
    Update-OutLabel
  }
  elseif ($k -eq 'watchOn') {
    if ($v -eq 1 -and -not (Watch-DirOk)) { if (-not (Pick-WatchDir)) { $script:cfg.watchOn = 0 } }
    Watch-Load; Update-WatchLabel
  }
  elseif ($k -eq 'lang') {
    Apply-Lang ([string]$v)
    Save-Settings
    # вікно налаштувань перебудовується вже новою мовою, на тій самій вкладці
    if ($script:setWin -and -not $script:setWin.IsDisposed) { $script:reopenSet = $script:curSetPage; $script:setWin.Close() }
    return
  }
  elseif ($k -eq 'accent') { [KH264.Th]::UseBlueAccent($v -eq 'blue'); Repaint-All }
  elseif ($k -eq 'anim') { [KH264.Th]::Animations = ($v -eq 1) }
  elseif ($k -eq 'mode') { Update-Habit; Layout-Side }
  elseif ($k -eq 'enc') { Update-AccelText; Layout-Side }
  elseif ($k -eq 'crf') { Update-CrfText }
  if (@('mode', 'preset', 'crf', 'audio', 'res', 'enc') -contains $k) { Recompute-All }
  Save-Settings
  Refresh-Binds
}
Bind-Seg $segMode 'mode' @('auto', 'manual')
Bind-Slider $slider 'crf'
Bind-Seg $segSpeed 'preset' @('veryfast', 'medium', 'slow')
Bind-Seg $segAudio 'audio' @('copy', 'aac')
Bind-Seg $segRes 'res' @('keep', '1080', '720')
Bind-Seg $segEnc 'enc' @('auto', 'cpu')
Bind-Seg $segOut 'outMode' @('near', 'folder')

# ================= 15. Вікно «Налаштування» =================
$script:setWin = $null
$script:setPages = New-Object System.Collections.ArrayList
$script:setNav = New-Object System.Collections.ArrayList
$script:sPage = $null; $script:sY = 0
$script:sW = 470
function S-Cap([string]$t) {
  $l = New-Lbl $t ([KH264.Th]::Semi(10.5)) ([KH264.Th]::Fg) ([KH264.Th]::Panel)
  $l.Bounds = New-Object System.Drawing.Rectangle(28, $script:sY, $script:sW, 24); $script:sPage.Controls.Add($l)
  $script:sY += 28
  return $l
}
function S-Hint([string]$t, [int]$minH) {
  $l = New-Lbl $t ([KH264.Th]::UI(9)) ([KH264.Th]::Sub) ([KH264.Th]::Panel)
  $h = [Math]::Max($minH, (Lbl-H $l $script:sW))
  $l.Bounds = New-Object System.Drawing.Rectangle(28, $script:sY, $script:sW, $h); $script:sPage.Controls.Add($l)
  $script:sY += $h + 10
  return $l
}
function S-Seg([string]$key, $labels, $vals, [int]$w) {
  $s = New-Object KH264.Seg
  $s.SetItems([string[]]$labels)
  $s.Bounds = New-Object System.Drawing.Rectangle(28, $script:sY, $w, 32); $script:sPage.Controls.Add($s)
  Bind-Seg $s $key $vals
  $script:sY += 32 + 22
  return $s
}
function S-Toggle([string]$key, [string]$text, [string]$hint) {
  $t = New-Object KH264.Toggle
  $t.Location = New-Object System.Drawing.Point(28, ($script:sY + 1)); $script:sPage.Controls.Add($t)
  Bind-Toggle $t $key
  $l = New-Lbl $text ([KH264.Th]::UI(9.75)) ([KH264.Th]::Fg) ([KH264.Th]::Panel)
  $l.Bounds = New-Object System.Drawing.Rectangle(80, $script:sY, ($script:sW - 52), 22); $script:sPage.Controls.Add($l)
  $h = 26
  if ($hint) {
    $l2 = New-Lbl $hint ([KH264.Th]::UI(8.75)) ([KH264.Th]::Sub) ([KH264.Th]::Panel)
    $hh = Lbl-H $l2 ($script:sW - 52)
    $l2.Bounds = New-Object System.Drawing.Rectangle(80, ($script:sY + 24), ($script:sW - 52), $hh); $script:sPage.Controls.Add($l2)
    $h = 24 + $hh
  }
  $script:sY += $h + 18
  return $t
}
function S-Btn([string]$text, [string]$icon, [string]$act) {
  $b = New-Btn $text $icon 1 0 34; $b.FitWidth(150)
  $b.Location = New-Object System.Drawing.Point(28, $script:sY); $script:sPage.Controls.Add($b)
  $b.Tag = $act
  $b.add_Click({ param($s, $e) Do-SetAction ([string]$s.Tag) })
  $script:sY += 34 + 14
  return $b
}
function S-Page {
  $p = New-Object System.Windows.Forms.Panel
  $p.Dock = 'Fill'; $p.BackColor = [KH264.Th]::Panel; $p.AutoScroll = $true; $p.Visible = $false
  [void]$script:setPages.Add($p)
  $script:sPage = $p; $script:sY = 24
  return $p
}
$script:reopenSet = -1; $script:curSetPage = 0; $script:openSetPage = 0; $script:reopenNow = $false
function Show-SetPage([int]$i) {
  $script:curSetPage = $i
  for ($k = 0; $k -lt $script:setPages.Count; $k++) {
    $script:setPages[$k].Visible = ($k -eq $i)
    $nb = $script:setNav[$k]; $nb.Kind = $(if ($k -eq $i) { 1 } else { 2 }); $nb.Invalidate()
  }
}
function Do-SetAction([string]$a) {
  switch ($a) {
    'pickOut' { [void](Pick-OutDir) }
    'pickWatch' { if (Pick-WatchDir) { Watch-Load }; Update-WatchLabel }
    'hw' { $script:hwHandled = $false; Start-HwCheck; Say 'info' (T 'set.01') (T 'set.02') }
    'welcome' { Show-Welcome }
    'logdir' { try { Start-Process explorer.exe -ArgumentList ('"' + $script:dataDir + '"') } catch {} }
    'reset' { Reset-Settings }
    'upd' { Start-UpdateCheck $true }
    'close' { if ($script:setWin) { $script:setWin.Close() } }
  }
}
function Reset-Settings {
  $r = Ask 'alert' (T 'set.03') (T 'set.04') @((T 'conv.33'), (T 'set.05')) 0 0
  if ($r -ne 1) { return }
  $keep = @('hwVer', 'cpuFps', 'gpuEnc', 'gpuFps', 'gpuName', 'welcomed', 'ffDir')
  foreach ($k in @($script:defaults.Keys)) { if ($keep -notcontains $k) { $script:cfg[$k] = $script:defaults[$k] } }
  [KH264.Th]::UseBlueAccent($false); [KH264.Th]::Animations = $true
  Save-Settings; Watch-Load; Update-WatchLabel; Update-OutLabel; Refresh-Binds; Recompute-All; Repaint-All
  Log (T 'set.06')
}
function Show-Settings {
  if ($script:setWin -and -not $script:setWin.IsDisposed) { $script:setWin.Activate(); return }
  $script:setPages.Clear(); $script:setNav.Clear()
  $w = New-Object KH264.ChromeForm
  $w.Text = (T 'set.07'); $w.CaptionHeight = 52; $w.ShowInTaskbar = $false; $w.KeyPreview = $true
  $w.StartPosition = 'CenterParent'
  $w.Size = New-Object System.Drawing.Size(720, 600); $w.MinimumSize = $w.Size; $w.MaximumSize = $w.Size
  $w.Font = [KH264.Th]::UI(9.75)
  $script:setWin = $w
  $hb = New-Object KH264.HeaderBar; $hb.Dock = 'Top'; $hb.Height = 52; $hb.Title = (T 'set.07'); $hb.SubTitle = ''
  $cb = New-Btn '' 'close' 3 46 40; $cb.Radius = 0; $cb.IconSize = 14; $cb.Location = New-Object System.Drawing.Point((720 - 46), 0); $cb.Tag = 'close'
  $cb.add_Click({ param($s, $e) Do-SetAction 'close' }); $hb.Controls.Add($cb)
  $foot = New-Object KH264.EdgePanel; $foot.Dock = 'Bottom'; $foot.Height = 68; $foot.BackColor = [KH264.Th]::Bg; $foot.TopLine = $true
  $bReset = New-Btn (T 'set.08') '' 1 0 36; $bReset.FitWidth(160); $bReset.Location = New-Object System.Drawing.Point(24, 16); $bReset.Tag = 'reset'
  $bReset.add_Click({ param($s, $e) Do-SetAction 'reset' })
  $bDone = New-Btn (T 'conv.26') '' 0 0 36; $bDone.FitWidth(110); $bDone.Location = New-Object System.Drawing.Point((720 - 24 - $bDone.Width), 16)
  $bDone.add_Click({ param($s, $e) Do-SetAction 'close' })
  $foot.Controls.Add($bReset); $foot.Controls.Add($bDone)
  $nav = New-Object KH264.EdgePanel; $nav.Dock = 'Left'; $nav.Width = 196; $nav.BackColor = [KH264.Th]::Bg
  $content = New-Object System.Windows.Forms.Panel; $content.Dock = 'Fill'; $content.BackColor = [KH264.Th]::Panel
  $names = @((T 'set.09'), (T 'set.10'), (T 'set.11'), (T 'main.25')); $icons = @('gear', 'spark', 'eye', 'list')
  for ($i = 0; $i -lt 4; $i++) {
    $nb = New-Btn $names[$i] $icons[$i] 2 164 38; $nb.AlignLeft = $true; $nb.IconSize = 16
    $nb.Location = New-Object System.Drawing.Point(16, (16 + $i * 44)); $nb.Tag = $i
    $nb.add_Click({ param($s, $e) Show-SetPage ([int]$s.Tag) })
    $nav.Controls.Add($nb); [void]$script:setNav.Add($nb)
  }
  # --- Загальні ---
  $pg = S-Page
  [void](S-Cap (T 'set.12'))
  [void](S-Toggle 'autoStart' (T 'set.13') (T 'set.14'))
  [void](S-Cap (T 'set.15'))
  [void](S-Seg 'h264' @((T 'set.16'), (T 'main.27'), (T 'set.17')) @('ask', 'copy', 'skip') 420)
  [void](S-Cap (T 'set.18'))
  [void](S-Seg 'outMode' @((T 'main.35'), (T 'set.19')) @('near', 'folder') 420)
  $script:sOutLbl = S-Hint $outPath.Text
  [void](S-Btn (T 'set.20') 'folder' 'pickOut')
  [void](S-Cap (T 'set.21'))
  [void](S-Toggle 'watchOn' (T 'set.22') (T 'set.23'))
  $script:sWatchLbl = S-Hint '' 20
  Update-WatchLabel
  [void](S-Btn (T 'set.20') 'folder' 'pickWatch')
  # --- Якість ---
  $pg = S-Page
  [void](S-Cap (T 'set.24'))
  [void](S-Seg 'mode' @((T 'main.17'), (T 'main.18')) @('auto', 'manual') 300)
  [void](S-Hint (T 'set.25'))
  [void](S-Cap (T 'set.26'))
  $cl = S-Hint '' 22; $cl.ForeColor = [KH264.Th]::Fg; [void]$script:crfLbls.Add($cl)
  $sl = New-Object KH264.Slider; $sl.Minimum = 18; $sl.Maximum = 28; $sl.Inverted = $true
  $sl.Bounds = New-Object System.Drawing.Rectangle(22, $script:sY, 432, 26); $script:sPage.Controls.Add($sl); Bind-Slider $sl 'crf'; $script:sY += 30
  [void](S-Hint (T 'set.27'))
  [void](S-Cap (T 'main.21'))
  [void](S-Seg 'preset' @((T 'main.22'), (T 'main.23'), (T 'main.24')) @('veryfast', 'medium', 'slow') 420)
  [void](S-Cap (T 'main.26'))
  [void](S-Seg 'audio' @((T 'main.27'), (T 'main.28')) @('copy', 'aac') 420)
  [void](S-Cap (T 'main.29'))
  [void](S-Seg 'res' @((T 'main.30'), '1080p', '720p') @('keep', '1080', '720') 300)
  # --- Вигляд ---
  $pg = S-Page
  [void](S-Cap (T 'set.lang'))
  $codes = @([KH264.L]::Available()); if ($codes.Count -eq 0) { $codes = @('uk') }
  $names = @(); foreach ($c in $codes) { $names += [KH264.L]::NameOf($c) }
  [void](S-Seg 'lang' $names $codes ([Math]::Min(420, 140 * $codes.Count)))
  [void](S-Cap (T 'set.28'))
  [void](S-Seg 'accent' @((T 'set.29'), (T 'set.30')) @('gold', 'blue') 360)
  [void](S-Hint (T 'set.31'))
  [void](S-Cap (T 'set.32'))
  [void](S-Toggle 'anim' (T 'set.33') (T 'set.34'))
  [void](S-Toggle 'splash' (T 'set.35') '')
  [void](S-Cap (T 'set.36'))
  [void](S-Btn (T 'set.37') 'info' 'welcome')
  # --- Додатково ---
  $pg = S-Page
  [void](S-Cap (T 'set.38'))
  [void](S-Seg 'parallel' @((T 'set.39'), (T 'set.40'), (T 'set.41')) @('1', '2', '3') 300)
  [void](S-Hint (T 'set.42'))
  [void](S-Cap (T 'main.31'))
  [void](S-Seg 'enc' @((T 'set.43'), (T 'main.33')) @('auto', 'cpu') 420)
  [void](S-Hint $accelText.Text)
  [void](S-Btn (T 'set.44') 'eye' 'hw')
  [void](S-Toggle 'lowPrio' (T 'set.45') (T 'set.46'))
  [void](S-Btn (T 'set.47') 'folder' 'logdir')
  [void](S-Cap (T 'set.upd'))
  [void](S-Toggle 'updCheck' (T 'set.upd.toggle') (T 'set.upd.hint'))
  [void](S-Btn (T 'set.upd.now') 'eye' 'upd')

  foreach ($p in $script:setPages) { $content.Controls.Add($p) }
  $w.Controls.Add($content); $w.Controls.Add($nav); $w.Controls.Add($foot); $w.Controls.Add($hb)
  if ($script:appIcon) { $w.Icon = $script:appIcon }
  $w.add_KeyDown({ param($s, $e) if ($e.KeyCode -eq 'Escape') { Do-SetAction 'close' } })
  Refresh-Binds; Update-CrfText
  Show-SetPage $script:openSetPage; $script:openSetPage = 0
  # таймер працює далі — конвертація не зупиняється, поки відкриті налаштування
  [void]$w.ShowDialog($form)
  $script:setWin = $null; $script:sOutLbl = $null; $script:sWatchLbl = $null
  if ($script:reopenSet -ge 0) { $script:openSetPage = $script:reopenSet; $script:reopenSet = -1; $script:reopenNow = $true }
  $w.Dispose()
  foreach ($c in @($script:binds)) { if ($c.IsDisposed) { $script:binds.Remove($c) } }
  foreach ($c in @($script:crfLbls)) { if ($c.IsDisposed) { $script:crfLbls.Remove($c) } }
  if ($script:reopenNow) { $script:reopenNow = $false; Show-Settings }
}

# ================= 16. Про програму, привітання =================
function Show-About {
  [void](Ask-Stats 'info' 'Konvi' (T 'about.01') `
    @((T 'about.02'), (T 'about.03'), (T 'about.04'), (T 'about.05')) `
    @($script:Version, 'Bohdan K.', 'FFmpeg (ffmpeg.org)', 'Ctrl+O, Ctrl+Enter, Esc, Del') `
    @((T 'conv.26')) 0 0)
}
function Show-Welcome {
  $was = Timer-Pause
  try {
    $w = New-Object KH264.Welcome -ArgumentList @(
      [string[]]@('plus', 'spark', 'folder'),
      [string[]]@((T 'about.06'), (T 'about.07'), (T 'about.08')),
      [string[]]@((T 'about.09'),
                  (T 'about.10'),
                  (T 'about.11')))
    if ($script:appIcon) { $w.Icon = $script:appIcon }
    [void]$w.ShowDialog($form)
    $w.Dispose()
  } catch {}
  finally { Timer-Resume $was }
  $script:cfg.welcomed = 1; Save-Settings
}

# ================= 17. Контекстне меню файлу =================
$menu = [KH264.Menus]::Create()
$miFolder = [KH264.Menus]::Add($menu, (T 'main.09'), '', 'folder')
$miFile = [KH264.Menus]::Add($menu, (T 'menu.01'), '', 'file')
$miResult = [KH264.Menus]::Add($menu, (T 'menu.02'), '', 'result')
[void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miOnly = [KH264.Menus]::Add($menu, (T 'menu.03'), '', 'only')
$miRemove = [KH264.Menus]::Add($menu, (T 'menu.04'), 'Del', 'remove')
$menu.add_ItemClicked({ param($s, $e)
  $tag = [string]$e.ClickedItem.Tag
  $row = $list.ActionRow
  if ($tag -and $row) { $script:pendingAct = @{ Act = $tag; Item = $row.Tag } }
})
function Do-MenuAction([string]$act, $it) {
  if (-not $it) { return }
  switch ($act) {
    'folder' { try { Start-Process explorer.exe -ArgumentList ('/select,"' + $it.Path + '"') } catch {} }
    'file' { try { Start-Process -FilePath $it.Path } catch { Say 'alert' (T 'menu.05') (T 'menu.06') } }
    'result' { if ($it.OutPath -and (Test-Path -LiteralPath $it.OutPath)) { Start-Process explorer.exe -ArgumentList ('/select,"' + $it.OutPath + '"') } }
    'only' { Start-Run $it $false }
    'remove' { Remove-Job $it }
  }
}

# ================= Мова інтерфейсу: усі «постійні» написи ставляться тут — і під час запуску, і при зміні мови =================
function Set-StaticTexts {
  $tip.SetToolTip($btnSet, (T 'main.01'))
  $tip.SetToolTip($btnAbout, (T 'main.02'))
  $tip.SetToolTip($btnClose, (T 'main.03'))
  $tip.SetToolTip($btnMin, (T 'main.04'))
  $btnStart.Text = (T 'main.05'); $btnStart.FitWidth(132)
  $btnPause.Text = (T 'main.06'); $btnPause.FitWidth(124)
  $btnStop.Text = (T 'main.07'); $btnStop.FitWidth(124)
  $btnDetails.Text = (T 'main.08'); $btnDetails.FitWidth(96)
  $btnOpen.Text = (T 'main.09'); $btnOpen.FitWidth(120)
  $tip.SetToolTip($btnStart, (T 'main.10'))
  $tip.SetToolTip($btnPause, (T 'main.11'))
  $tip.SetToolTip($btnStop, (T 'main.12'))
  $tip.SetToolTip($btnDetails, (T 'main.13'))
  $tip.SetToolTip($btnOpen, (T 'main.14'))
  $capFile.Text = (T 'main.15')
  $capSet.Text = (T 'main.16')
  $segMode.SetItems([string[]]@((T 'main.17'), (T 'main.18')))
  $lgL.Text = (T 'main.19')
  $lgR.Text = (T 'main.20')
  $spdCap.Text = (T 'main.21')
  $segSpeed.SetItems([string[]]@((T 'main.22'), (T 'main.23'), (T 'main.24')))
  $btnAdv.Text = (T 'main.25'); $btnAdv.FitWidth(140)
  $capAudio.Text = (T 'main.26')
  $segAudio.SetItems([string[]]@((T 'main.27'), (T 'main.28')))
  $capRes.Text = (T 'main.29')
  $segRes.SetItems([string[]]@((T 'main.30'), '1080p', '720p'))
  $capEnc.Text = (T 'main.31')
  $segEnc.SetItems([string[]]@((T 'main.32'), (T 'main.33')))
  $capOut.Text = (T 'main.34')
  $segOut.SetItems([string[]]@((T 'main.35'), (T 'main.36')))
  $btnChange.Text = (T 'main.37'); $btnChange.FitWidth(150)
  $btnAllSet.Text = (T 'main.38'); $btnAllSet.FitWidth(150)
  $qTitle.Text = (T 'main.39')
  $btnQFiles.Text = (T 'main.40'); $btnQFiles.FitWidth(80)
  $btnQFolder.Text = (T 'main.41'); $btnQFolder.FitWidth(80)
  $btnQClear.Text = (T 'main.42'); $btnQClear.FitWidth(90)
  $tip.SetToolTip($btnQFiles, (T 'main.43'))
  $tip.SetToolTip($btnQFolder, (T 'main.44'))
  $tip.SetToolTip($btnQClear, (T 'main.45'))
  $btnDFiles.Text = (T 'main.46'); $btnDFiles.FitWidth(150)
  $btnDFolder.Text = (T 'main.47'); $btnDFolder.FitWidth(150)
  $hwLbl.Text = (T 'det.03')
  $btnHw.Text = (T 'det.04'); $btnHw.FitWidth(150)
  $btnCopyLog.Text = (T 'det.05'); $btnCopyLog.FitWidth(140)
  $btnClearLog.Text = (T 'main.42'); $btnClearLog.FitWidth(90)
  $btnAppDir.Text = (T 'det.06'); $btnAppDir.FitWidth(120)
  $cmdCap.Text = (T 'det.07')
  $logCap.Text = (T 'det.08')
  $bReset.Text = (T 'set.08'); $bReset.FitWidth(160)
  $bDone.Text = (T 'conv.26'); $bDone.FitWidth(110)
  $miFolder.Text = (T 'main.09')
  $miFile.Text = (T 'menu.01')
  $miResult.Text = (T 'menu.02')
  $miOnly.Text = (T 'menu.03')
  $miRemove.Text = (T 'menu.04')
  $det.Text = (T 'det.01')
  $detHead.Title = (T 'main.08'); $detHead.SubTitle = (T 'det.02')
  $btnPause.Text = $(if ($script:paused) { (T 'queue.71') } else { (T 'main.06') }); $btnPause.FitWidth(124)
  $x = 0; foreach ($b in @($btnHw, $btnCopyLog, $btnClearLog, $btnAppDir)) { $b.Location = New-Object System.Drawing.Point($x, 4); $x += $b.Width + 8 }
}
function Apply-Lang([string]$code) {
  [void][KH264.L]::Load($script:langDir, $code)
  Set-StaticTexts
  Refresh-Binds
  Apply-Hw
  Update-OutLabel; Update-CrfText; Update-Habit
  foreach ($it in $script:items) { Update-Row $it }
  Recompute-All
  Layout-Header; Layout-Bottom; Layout-QHead; Layout-Drop; Layout-Side
  $form.Invalidate($true); $det.Invalidate($true)
}

# ================= 18. Події =================
$script:onEnter = { param($s, $e)
  if ($e.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) { $e.Effect = 'Copy'; $drop.Hot = $true }
}
$script:onOver = { param($s, $e) if ($e.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) { $e.Effect = 'Copy' } }
$script:onLeave = { param($s, $e) $drop.Hot = $false }
# Файли з перетягування обробляємо вже ПІСЛЯ того, як Провідник відпустить мишку
$script:onDrop = { param($s, $e)
  $drop.Hot = $false
  $fd = $e.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop)
  if ($fd) { foreach ($p in $fd) { [void]$script:pendingDrop.Add([string]$p) } }
}
foreach ($c in @($form, $left, $drop, $list, $qHead, $gap, $sideWrap, $side, $bottom, $header)) {
  $c.AllowDrop = $true
  $c.add_DragEnter($script:onEnter); $c.add_DragOver($script:onOver); $c.add_DragLeave($script:onLeave); $c.add_DragDrop($script:onDrop)
}
$drop.add_Click({ Pick-Files })
$drop.add_Resize({ Layout-Drop })
$btnDFiles.add_Click({ Pick-Files })
$btnDFolder.add_Click({ Pick-Folder })
$btnQFiles.add_Click({ Pick-Files })
$btnQFolder.add_Click({ Pick-Folder })
$btnQClear.add_Click({ Clear-Queue })
$qHead.add_Resize({ Layout-QHead })
$side.add_Resize({ Layout-Side })
$header.add_Resize({ Layout-Header })
$bottom.add_Resize({ Layout-Bottom })
$btnClose.add_Click({ $form.Close() })
$btnMax.add_Click({ $form.ToggleMax() })
$btnMin.add_Click({ $form.WindowState = 'Minimized' })
$btnSet.add_Click({ Show-Settings })
$btnAllSet.add_Click({ Show-Settings })
$btnAbout.add_Click({ Show-About })
$btnStart.add_Click({ Start-Run $null $false })
$btnPause.add_Click({ Toggle-Pause })
$btnStop.add_Click({ Confirm-Stop })
$btnDetails.add_Click({ Show-Details })
$btnOpen.add_Click({ Open-OutFolder })
$btnChange.add_Click({ [void](Pick-OutDir) })
$btnAdv.add_Click({ Set-Cfg 'advOpen' $(if ($script:cfg.advOpen -eq 1) { 0 } else { 1 }); Layout-Side })
$btnHw.add_Click({ Do-SetAction 'hw' })
$btnCopyLog.add_Click({ try { if ($logBox.Text) { [System.Windows.Forms.Clipboard]::SetText($logBox.Text) } } catch {} })
$btnClearLog.add_Click({ $logBox.Clear() })
$btnAppDir.add_Click({ try { Start-Process explorer.exe -ArgumentList ('"' + $appRoot + '"') } catch {} })
$list.add_SelectionChanged({ Update-Info })
$list.add_RemoveRequested({ $it = $null; if ($list.ActionRow) { $it = $list.ActionRow.Tag }; Remove-Job $it })
$list.add_RowDoubleClick({
  $it = $null; if ($list.ActionRow) { $it = $list.ActionRow.Tag }
  if ($it -and $it.State -eq 'done') { Do-MenuAction 'result' $it } elseif ($it) { Do-MenuAction 'folder' $it }
})
$list.add_RowRightClick({ param($s, $e)
  $row = $list.ActionRow; if (-not $row) { return }
  $it = $row.Tag
  $miResult.Enabled = ($it.State -eq 'done' -and [bool]$it.OutPath)
  $miOnly.Enabled = (-not $script:running) -and (@('wait', 'stopped', 'fail', 'skip') -contains $it.State)
  $miRemove.Enabled = ($it.State -ne 'run')
  $menu.Show($list, $e.Location)
})
$form.add_Resize({
  Layout-Header
  if ($form.WindowState -eq 'Minimized' -and $script:running) { try { $script:tray.Visible = $true } catch {} }
})
$form.add_KeyDown({ param($s, $e)
  if ($e.Control -and $e.KeyCode -eq 'O') { if ($e.Shift) { Pick-Folder } else { Pick-Files }; $e.Handled = $true; $e.SuppressKeyPress = $true }
  elseif ($e.Control -and $e.KeyCode -eq 'Return') { Start-Run $null $false; $e.Handled = $true; $e.SuppressKeyPress = $true }
  elseif ($e.Control -and $e.KeyCode -eq 'Oemcomma') { Show-Settings; $e.Handled = $true }
  elseif ($e.KeyCode -eq 'F1') { Show-About; $e.Handled = $true }
  elseif ($e.KeyCode -eq 'Escape') { if ($script:running) { Confirm-Stop }; $e.Handled = $true }
  elseif ($e.KeyCode -eq 'Delete' -and -not $list.Focused) { $it = Sel-Item; if ($it) { Remove-Job $it }; $e.Handled = $true }
})

function Layout-Bottom {
  $W = $bottom.ClientSize.Width
  $bar.Bounds = New-Object System.Drawing.Rectangle(0, 0, $W, 3)
  $show = @()
  if ($script:running) { $show += $btnStop; $show += $btnPause } else { $show += $btnStart }
  $show += $btnDetails
  if ((-not $script:running) -and $script:lastOut) { $show += $btnOpen }
  foreach ($b in @($btnStart, $btnPause, $btnStop, $btnDetails, $btnOpen)) { $b.Visible = $false }
  $x = $W - 24
  foreach ($b in $show) {
    $b.Visible = $true
    $x -= $b.Width
    $b.Location = New-Object System.Drawing.Point($x, 20)
    $x -= 8
  }
  $lw = [Math]::Max(60, $x - 24 - 16)
  $st1.Bounds = New-Object System.Drawing.Rectangle(24, 14, $lw, 24)
  $st2.Bounds = New-Object System.Drawing.Rectangle(24, 39, $lw, 22)
}

$script:tray = New-Object System.Windows.Forms.NotifyIcon
$script:tray.Text = 'Konvi'
$script:tray.Icon = $(if ($script:appIcon) { $script:appIcon } else { [System.Drawing.SystemIcons]::Information })
$script:tray.add_MouseClick({ try { $form.WindowState = 'Normal'; $form.Activate() } catch {} })
$script:tray.add_BalloonTipClicked({ try { $form.WindowState = 'Normal'; $form.Activate() } catch {} })

$form.add_FormClosing({ param($s, $e)
  $sysClose = ($e.CloseReason -eq 'WindowsShutDown' -or $e.CloseReason -eq 'TaskManagerClosing')
  if ($script:running -and $sysClose) {
    # Windows вимикається: не питаємо, а зупиняємо й прибираємо недороблені файли
    Stop-Run; $script:lastQueueText = ''; Save-Queue $true
  } elseif ($script:running) {
    $r = Ask 'alert' (T 'ev.01') (T 'ev.02') @((T 'conv.54'), (T 'ev.03')) 0 0
    if ($r -ne 1) { $e.Cancel = $true; return }
    Stop-Run
    $script:lastQueueText = ''
    Save-Queue $true
  } else {
    $script:lastQueueText = ''
    Save-Queue $false
  }
  $script:quitting = $true
  $script:timer.Stop()
  Save-Settings
  try { $det.Close() } catch {}
  try { $script:tray.Visible = $false; $script:tray.Dispose() } catch {}
  [KH264.Native]::StayAwake($false)
})

# Ярлик на Робочому столі (якщо програму не встановлено установником)
try {
  $exe = Join-Path $appRoot 'Konvi.exe'
  $installed = Test-Path -LiteralPath (Join-Path $appRoot 'unins000.exe')
  if ((Test-Path -LiteralPath $exe) -and -not $installed) {
    $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Konvi.lnk'
    $flag = Join-Path $script:dataDir 'shortcut.txt'
    if ((Test-Path -LiteralPath $lnk) -or -not (Test-Path -LiteralPath $flag)) {
      $ws = New-Object -ComObject WScript.Shell
      $sc = $ws.CreateShortcut($lnk)
      $sc.TargetPath = $exe; $sc.WorkingDirectory = $appRoot; $sc.IconLocation = "$exe,0"
      $sc.Description = (T 'ev.04')
      $sc.Save()
      [IO.File]::WriteAllText($flag, 'created', [Text.Encoding]::UTF8)
    }
  }
} catch {}

# ================= 19. Запуск =================
$script:startFiles = @($args)
$script:hwHandled = $false
$script:booted = $false
$boot = New-Object System.Windows.Forms.Timer
$boot.Interval = 100
$boot.add_Tick({
  if ($script:splash -and ((Get-Date) - $script:splashAt).TotalMilliseconds -lt 1200) { return }
  $boot.Stop()
  if ($script:booted) { return }
  $script:booted = $true
  try {
    if ($script:splash) { try { $script:splash.FadeOut() } catch {}; $script:splash = $null }
    $form.Activate()
    if ($script:cfg.welcomed -ne 1) { Show-Welcome }
    Clean-StaleTmp
    Apply-Hw
    if ($script:cfg.hwVer -ne 1) { Start-HwCheck }
    Restore-Queue
    if ($script:cfg.updCheck -eq 1) { Start-UpdateCheck $false }
    if ($script:startFiles.Count -gt 0) { [void](Add-Paths $script:startFiles $false) }
    Watch-Load
  } catch { [KH264.Guard]::Note((T 'start.01') + $_.Exception.Message) }
})
$form.add_Shown({
  Layout-Header; Layout-Bottom; Layout-QHead; Update-Empty; Layout-Drop
  Refresh-Binds; Update-OutLabel; Update-CrfText; Update-Habit; Update-AccelText
  Update-Info; Update-Summary
  Log ((T 'log.ready') -f $script:Version, $script:FF)
  Log ((T 'log.settings') -f $script:cfgFile)
  $boot.Start()
})

Update-Empty
$script:timer.Start()
[void]$form.ShowDialog()
# звичайне закриття — код 0 (запускач показує повідомлення лише при аварійному виході)
exit 0
