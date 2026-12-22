@echo off
rem Builds the Konvi installer with Inno Setup 6 (free: https://jrsoftware.org/isdl.php).
rem ffmpeg.exe and ffprobe.exe must be in ..\bin before building.
set "ISCC=%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe"
if not exist "%ISCC%" set "ISCC=%ProgramFiles%\Inno Setup 6\ISCC.exe"
if not exist "%ISCC%" set "ISCC=%LocalAppData%\Programs\Inno Setup 6\ISCC.exe"
if not exist "%ISCC%" (
  echo.
  echo Inno Setup 6 not found.
  echo Install it for free from https://jrsoftware.org/isdl.php and run this file again.
  echo.
  pause
  exit /b 1
)
if not exist "%~dp0..\bin\ffmpeg.exe" (
  echo ffmpeg.exe is missing in windows\bin - see README, section "ffmpeg".
  pause
  exit /b 1
)
"%ISCC%" "%~dp0Konvi.iss"
echo.
if errorlevel 1 (echo FAILED - see the messages above.) else (echo DONE - the installer is in the dist folder.)
echo.
pause
