# Автотести C#-частини (bin\kit.cs) для Windows. Працює в Windows PowerShell 2.0+ (Windows 7 і новіші).
# Запуск: двічі клацнути «Run tests.bat» або:  powershell -NoProfile -ExecutionPolicy Bypass -File Run-Tests.ps1
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$bin = Join-Path (Split-Path -Parent $here) 'bin'
$src = [IO.File]::ReadAllText((Join-Path $bin 'kit.cs'), [Text.Encoding]::UTF8)
Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition $src -Language CSharp
$script:ok = 0; $script:bad = 0
function Check([string]$name, [bool]$cond, [string]$info) {
  if ($cond) { $script:ok++; Write-Host ('  OK    ' + $name) -ForegroundColor Green }
  else { $script:bad++; Write-Host ('  FAIL  ' + $name + '  ' + $info) -ForegroundColor Red }
}
$tmp = Join-Path $env:TEMP ('kh264-tests-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
[void][IO.Directory]::CreateDirectory($tmp)
try {
  Write-Host 'Файли й папки:'
  $f = Join-Path $tmp 'Відео [1] з пробілами.mp4'
  [IO.File]::WriteAllBytes($f, (New-Object byte[] (3MB)))
  Check 'читається звичайний файл (кирилиця, дужки, пробіли)' ([KH264.Native]::CanRead($f) -eq '') ''
  Check 'відсутній файл -> missing' ([KH264.Native]::CanRead((Join-Path $tmp 'нема.mp4')) -eq 'missing') ''
  $lock = New-Object IO.FileStream($f, 'Open', 'ReadWrite', 'None')
  try { Check 'файл, зайнятий іншою програмою -> busy' ([KH264.Native]::CanRead($f) -eq 'busy') ([KH264.Native]::CanRead($f)) } finally { $lock.Close() }
  Check 'у тимчасову папку можна писати' ([KH264.Native]::CanWrite($tmp) -eq '') ''
  Check 'неіснуюча папка -> missing' ([KH264.Native]::CanWrite((Join-Path $tmp 'нема')) -eq 'missing') ''
  $sys = Join-Path $env:SystemRoot 'System32'
  $w = [KH264.Native]::CanWrite($sys)
  Check 'System32 без прав адміністратора -> denied' (($w -eq 'denied') -or ($w -eq '')) $w
  Check 'вільне місце визначається' ([KH264.Native]::FreeBytes($tmp) -gt 0) ''
  $long = 'C:\' + ('d' * 250) + '\file.mp4'
  Check 'задовгий шлях -> long або missing' (@('long', 'missing') -contains [KH264.Native]::CanRead($long)) ([KH264.Native]::CanRead($long))

  Write-Host 'Копіювання з прогресом (відео, що вже H.264):'
  $dst = Join-Path $tmp '.tmp_копія_x264.mp4'
  $r = New-Object KH264.Runner
  [void]$r.StartCopy($f, $dst)
  $t0 = Get-Date; while (-not $r.HasExited -and ((Get-Date) - $t0).TotalSeconds -lt 20) { Start-Sleep -Milliseconds 50 }
  Check 'копіювання завершилось з кодом 0' ($r.ExitCode -eq 0) $r.TakeLog()
  Check 'прогрес копіювання = 100%' ($r.CopyFrac -ge 0.999) ([string]$r.CopyFrac)
  Check 'розмір копії збігається' ((Get-Item -LiteralPath $dst).Length -eq (Get-Item -LiteralPath $f).Length) ''
  $r2 = New-Object KH264.Runner
  $big = Join-Path $tmp 'big.bin'; [IO.File]::WriteAllBytes($big, (New-Object byte[] (64MB)))
  [void]$r2.StartCopy($big, (Join-Path $tmp '.tmp_big.bin')); $r2.Pause(); Start-Sleep -Milliseconds 300; $r2.Kill()
  Check 'зупинене копіювання завершується з помилкою' ($r2.HasExited -and $r2.ExitCode -ne 0) ''
  Check 'недороблений файл видаляється' ([KH264.Native]::DeleteRetry((Join-Path $tmp '.tmp_big.bin'), 3000) -and -not (Test-Path -LiteralPath (Join-Path $tmp '.tmp_big.bin'))) ''

  $ff = Join-Path $bin 'ffmpeg.exe'
  if (Test-Path -LiteralPath $ff) {
    Write-Host 'ffmpeg:'
    $r3 = New-Object KH264.Runner
    $out = Join-Path $tmp 'тест вихід.mp4'
    [void]$r3.Start($ff, ('-hide_banner -nostdin -y -loglevel error -nostats -progress pipe:1 -f lavfi -i testsrc2=s=321x241:r=25:d=2 -vf scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p -c:v libx264 -preset veryfast "' + $out + '"'), $false)
    $t0 = Get-Date; while (-not $r3.HasExited -and ((Get-Date) - $t0).TotalSeconds -lt 60) { Start-Sleep -Milliseconds 100 }
    Check 'ffmpeg пише у шлях з кирилицею, непарна роздільність' ($r3.ExitCode -eq 0 -and (Test-Path -LiteralPath $out)) $r3.TakeLog()
    Check 'прогрес ffmpeg зчитується' ($r3.OutTimeSec -gt 1.5) ([string]$r3.OutTimeSec)
    $r4 = New-Object KH264.Runner
    [void]$r4.Start($ff, '-hide_banner -nostdin -y -loglevel error -f lavfi -i testsrc2=d=600 -c:v libx264 -f null -', $false)
    Start-Sleep -Milliseconds 800; $r4.Pause(); Start-Sleep -Milliseconds 300; $r4.Resume(); $r4.Kill()
    Check 'пауза, продовження і зупинка ffmpeg' ($r4.HasExited) ''
    [KH264.Prober]::FFprobe = (Join-Path $bin 'ffprobe.exe'); [KH264.Prober]::FFmpeg = $ff; [KH264.Prober]::ThumbDir = $tmp
    $pr = [KH264.Prober]::Begin($out); $t0 = Get-Date; while (-not $pr.Done -and ((Get-Date) - $t0).TotalSeconds -lt 30) { Start-Sleep -Milliseconds 50 }
    Check 'аналіз файлу: кодек і роздільність' ($pr.VCodec -eq 'h264' -and $pr.Width -eq 320 -and $pr.Height -eq 240) ("$($pr.VCodec) $($pr.Width)x$($pr.Height)")
    $junk = Join-Path $tmp 'бите.mp4'; [IO.File]::WriteAllBytes($junk, [byte[]](1..200))
    $pj = [KH264.Prober]::Begin($junk); $t0 = Get-Date; while (-not $pj.Done -and ((Get-Date) - $t0).TotalSeconds -lt 30) { Start-Sleep -Milliseconds 50 }
    Check 'битий файл: відео не знайдено, без падіння' ($pj.Done -and $pj.VCodec -eq '') $pj.VCodec
  } else { Write-Host '  (ffmpeg.exe не знайдено в bin — тести ffmpeg пропущено)' }

  Write-Host 'Мови й оновлення:'
  $langDir = Join-Path (Split-Path -Parent $here) 'lang'
  foreach ($c in @('uk', 'en', 'pl')) { Check ("мова $c завантажується") ([KH264.L]::Load($langDir, $c)) '' }
  [void][KH264.L]::Load($langDir, 'uk')
  Check 'uk: 1 файл / 3 файли / 5 файлів / 21 файл' (([KH264.L]::Plural(1, 'files') -eq '1 файл') -and ([KH264.L]::Plural(3, 'files') -eq '3 файли') -and ([KH264.L]::Plural(5, 'files') -eq '5 файлів') -and ([KH264.L]::Plural(21, 'files') -eq '21 файл')) ''
  [void][KH264.L]::Load($langDir, 'pl')
  Check 'pl: 1 plik / 3 pliki / 5 plików / 22 pliki / 21 plików' (([KH264.L]::Plural(1, 'files') -eq '1 plik') -and ([KH264.L]::Plural(3, 'files') -eq '3 pliki') -and ([KH264.L]::Plural(5, 'files') -eq '5 plików') -and ([KH264.L]::Plural(22, 'files') -eq '22 pliki') -and ([KH264.L]::Plural(21, 'files') -eq '21 plików')) ''
  [void][KH264.L]::Load($langDir, 'en')
  Check 'en: 1 file / 2 files' (([KH264.L]::Plural(1, 'files') -eq '1 file') -and ([KH264.L]::Plural(2, 'files') -eq '2 files')) ''
  Check 'невідомий ключ повертає сам ключ' ([KH264.L]::T('no.such.key') -eq 'no.such.key') ''
  [void][KH264.L]::Load($langDir, 'xx')
  Check 'неіснуюча мова -> українська' ([KH264.L]::Code -eq 'uk') ([KH264.L]::Code)
  Check 'версії: 1.10.0 > 1.9.2' ([KH264.Updater]::Compare('1.10.0', '1.9.2') -gt 0) ''
  Check 'версії: 1.0.0 = 1.0' ([KH264.Updater]::Compare('1.0.0', '1.0') -eq 0) ''
  $js = '{"url":"x","html_url":"h","author":{"login":"a","tag_name":"wrong"},"tag_name":"v1.2.0","body":"Нове:\n- \"швидше\" \u2713"}'
  Check 'розбір відповіді GitHub: tag_name верхнього рівня' ([KH264.Updater]::Field($js, 'tag_name') -eq 'v1.2.0') ([KH264.Updater]::Field($js, 'tag_name'))
  Check 'розбір відповіді GitHub: body з лапками й \u' ([KH264.Updater]::Field($js, 'body') -eq ("Нове:`n- " + '"швидше" ' + [char]0x2713)) ([KH264.Updater]::Field($js, 'body'))
  $u = [KH264.Updater]::Begin('', '1.0.0'); $t0 = Get-Date; while (-not $u.Done -and ((Get-Date) - $t0).TotalSeconds -lt 10) { Start-Sleep -Milliseconds 50 }
  Check 'без репозиторію перевірка мовчки завершується' ($u.Done -and -not $u.Ok) ''

  Write-Host 'Журнал аварій:'
  [KH264.Guard]::CrashFile = Join-Path $tmp 'crash.txt'
  [KH264.Guard]::WriteCrash('тест', 'деталі помилки')
  Check 'crash.txt записується' ((Test-Path -LiteralPath ([KH264.Guard]::CrashFile)) -and ([IO.File]::ReadAllText([KH264.Guard]::CrashFile) -match 'деталі помилки')) ''

  Write-Host 'Список файлів папки у фоні:'
  $ds = [KH264.DirScan]::Begin($tmp); $t0 = Get-Date; while (-not $ds.Done -and ((Get-Date) - $t0).TotalSeconds -lt 10) { Start-Sleep -Milliseconds 50 }
  Check 'DirScan знаходить файли' ($ds.Paths.Length -ge 2) ([string]$ds.Paths.Length)
  $dn = [KH264.DirScan]::Begin('Z:\немає\такої\папки'); $t0 = Get-Date; while (-not $dn.Done -and ((Get-Date) - $t0).TotalSeconds -lt 10) { Start-Sleep -Milliseconds 50 }
  Check 'DirScan неіснуючої папки не падає' ($dn.Done -and $dn.Paths.Length -eq 0) ''
} finally {
  try { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue } catch {}
}
Write-Host ''
Write-Host ("Пройдено: {0}, з помилкою: {1}" -f $script:ok, $script:bad) -ForegroundColor $(if ($script:bad -eq 0) { 'Green' } else { 'Red' })
if ($script:bad -gt 0) { exit 1 } else { exit 0 }
