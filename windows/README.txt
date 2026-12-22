Konvi 1.0.0 — конвертер відео H.265 (HEVC) → H.264
Розробник: Bohdan K.  ·  MIT License  ·  https://github.com/kbohdan27/konvi

ЯК КОРИСТУВАТИСЬ
 1. Запусти Konvi.exe (або ярлик «Konvi» на робочому столі).
 2. Перетягни відео чи цілу папку у вікно (або «Вибрати файли»).
 3. Вибери, куди зберігати, і натисни «Почати». Готові файли мають ті самі назви й дати.

ЯКЩО НЕ ЗАПУСКАЄТЬСЯ
 - Windows 7: потрібен Service Pack 1 і .NET Framework 3.5.
 - «Захист Windows»: «Докладніше» → «Виконати однаково».
 - Запасний запуск: bin\safe-start.bat
 - Журнал помилок: папка logs поруч із програмою (або %APPDATA%\Konvi\logs).

ЩО ВСЕРЕДИНІ
 Konvi.exe        — запуск програми
 bin\             — сама програма (convert.ps1, kit.cs) і FFmpeg (ffmpeg.exe, ffprobe.exe)
 lang\            — мови інтерфейсу (uk, en, pl)
 LICENSE.txt      — ліцензія Konvi (MIT)
 THIRD-PARTY-NOTICES.txt, bin\ffmpeg-LICENSE.txt — FFmpeg, GNU GPL v3

Програма працює повністю офлайн. Під час запуску вона лише перевіряє на GitHub,
чи вийшла нова версія (вимикається в «Налаштування → Додатково»).

-------------------------------------------------------------------------------

Konvi 1.0.0 — H.265 (HEVC) → H.264 video converter
Developer: Bohdan K.  ·  MIT License

HOW TO USE
 1. Run Konvi.exe (or the "Konvi" desktop shortcut).
 2. Drag videos or a whole folder onto the window (or click "Choose files").
 3. Choose where to save and click "Start". Converted files keep their names and dates.

IF IT DOESN'T START
 - Windows 7 needs Service Pack 1 and .NET Framework 3.5.
 - "Windows protected your PC": click "More info" → "Run anyway".
 - Fallback launcher: bin\safe-start.bat
 - Error logs: the logs folder next to the program (or %APPDATA%\Konvi\logs).

Konvi works fully offline. At startup it only checks GitHub for a new version
(turn it off in Settings → Advanced). FFmpeg is licensed under GNU GPL v3 —
see THIRD-PARTY-NOTICES.txt.
