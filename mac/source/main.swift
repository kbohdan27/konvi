// Konvi — конвертер H.265 (HEVC) -> H.264, вікно для Mac (macOS 12+).
// Логіка конвертації — у Resources/convert.sh (та сама, що й раніше); тут лише інтерфейс.
// © 2026 Bohdan K.
import AppKit

// MARK: - Кольори
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1) }
let cBg = rgb(22, 24, 29), cCard = rgb(32, 35, 42), cText = rgb(232, 235, 241), cMuted = rgb(148, 155, 170)
let cAccent = rgb(59, 130, 246), cBlueText = rgb(147, 197, 253), cGreenText = rgb(74, 222, 128)
let cRed = rgb(248, 113, 113), cAmber = rgb(251, 191, 36)
let cDropBack = rgb(24, 34, 54), cDropHot = rgb(20, 64, 42)

let resDir = Bundle.main.resourcePath ?? "."
let convertSh = resDir + "/convert.sh"
let ffprobePath = resDir + "/ffprobe"

// MARK: - Допоміжне
@discardableResult
func runSync(_ exe: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return "" }
    let d = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: d, as: UTF8.self)
}

func fmtSize(_ b: Int64) -> String {
    let d = Double(b)
    if d >= 1e9 { return tf("gb", d / 1e9) }
    if d >= 1e6 { return tf("mb", d / 1e6) }
    return tf("kb", d / 1e3)
}
func fmtDur(_ s: Double) -> String {
    if s <= 0 { return "—" }
    let t = Int(s.rounded())
    if t >= 3600 { return String(format: "%d:%02d:%02d", t / 3600, (t % 3600) / 60, t % 60) }
    return String(format: "%d:%02d", t / 60, t % 60)
}
func fmtEta(_ sec: Double) -> String {
    if sec.isNaN || sec.isInfinite || sec < 0 { return "…" }
    if sec < 60 { return t("eta.lt1") }
    let m = Int((sec / 60).rounded(.up))
    if m < 60 { return tf("eta.m", m) }
    return tf("eta.hm", m / 60, m % 60)
}
func fileURLs(_ pb: NSPasteboard) -> [String] {
    let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    return urls.map { $0.path }
}

// MARK: - Мови (uk / en / pl)
// Щоб додати мову: допишіть її код у langs і переклад у кожен рядок tr (у тому ж порядку).
let langs = ["uk", "en", "pl"]
let langNames = ["uk": "Українська", "en": "English", "pl": "Polski"]
let tr: [String: [String]] = [
    "gb": ["%.1f ГБ", "%.1f GB", "%.1f GB"], "mb": ["%.0f МБ", "%.0f MB", "%.0f MB"], "kb": ["%.0f КБ", "%.0f KB", "%.0f KB"],
    "eta.lt1": ["менше хвилини", "under a minute", "poniżej minuty"],
    "eta.m": ["~%ld хв", "~%ld min", "~%ld min"],
    "eta.hm": ["~%ld год %ld хв", "~%ld h %ld min", "~%ld godz. %ld min"],
    "st.analyzing": ["Аналіз…", "Analyzing…", "Analiza…"],
    "drop.hotRun": ["Відпускайте — додам у чергу!", "Let go — I’ll add them to the queue!", "Upuść — dodam do kolejki!"],
    "drop.hot": ["Відпускайте — починаю конвертувати!", "Let go — conversion starts right away!", "Upuść — zaczynam konwersję!"],
    "drop.l1": ["Перетягніть сюди відео або папку — конвертація почнеться сама", "Drop videos or a folder here — conversion starts automatically", "Przeciągnij tu filmy lub folder — konwersja zacznie się sama"],
    "drop.l2": ["Нові відео можна докидати прямо під час роботи   •   або клацніть тут, щоб вибрати", "You can add more videos while it works   •   or click here to choose", "Możesz dodawać filmy w trakcie pracy   •   lub kliknij tutaj, aby wybrać"],
    "empty": ["Черга порожня — киньте відео в поле вище", "The queue is empty — drop videos into the field above", "Kolejka jest pusta — upuść filmy w polu powyżej"],
    "cur.none": ["Поточний файл: —", "Current file: —", "Bieżący plik: —"],
    "tot.none": ["Усього: —", "Total: —", "Razem: —"],
    "stop.title": ["Конвертація ще йде", "Conversion is still running", "Konwersja wciąż trwa"],
    "stop.text": ["Зупинити й закрити програму? Недороблене відео буде видалено, оригінали не постраждають.", "Stop and quit? The unfinished video will be deleted; your originals stay untouched.", "Zatrzymać i zamknąć? Niedokończony film zostanie usunięty, oryginały pozostaną nietknięte."],
    "stop.keep": ["Продовжити роботу", "Keep working", "Kontynuuj pracę"],
    "stop.quit": ["Зупинити й закрити", "Stop and quit", "Zatrzymaj i zamknij"],
    "m.about": ["Про програму Konvi", "About Konvi", "O programie Konvi"],
    "m.hide": ["Сховати Konvi", "Hide Konvi", "Ukryj Konvi"],
    "m.quit": ["Вийти з Konvi", "Quit Konvi", "Zakończ Konvi"],
    "m.file": ["Файл", "File", "Plik"],
    "m.add": ["Додати відео або папку…", "Add videos or a folder…", "Dodaj filmy lub folder…"],
    "m.dest": ["Куди зберігати…", "Save to…", "Zapisuj do…"],
    "m.open": ["Відкрити папку з готовими", "Open output folder", "Otwórz folder z gotowymi"],
    "m.close": ["Закрити вікно", "Close window", "Zamknij okno"],
    "m.lang": ["Мова", "Language", "Język"],
    "m.help": ["Довідка", "Help", "Pomoc"],
    "m.how": ["Як користуватися", "How to use", "Jak używać"],
    "about": ["Розробник: Bohdan K.\n\nПерекодовує відео H.265 (HEVC) у H.264 без втрати якості.\nПрацює без інтернету — усе на вашому Маку.\n\nВикористовує FFmpeg (ffmpeg.org) та Apple AVFoundation.",
              "Developer: Bohdan K.\n\nConverts H.265 (HEVC) videos to H.264 with no visible quality loss.\nWorks offline — everything stays on your Mac.\n\nUses FFmpeg (ffmpeg.org) and Apple AVFoundation.",
              "Autor: Bohdan K.\n\nKonwertuje filmy H.265 (HEVC) do H.264 bez widocznej utraty jakości.\nDziała offline — wszystko zostaje na Twoim Macu.\n\nKorzysta z FFmpeg (ffmpeg.org) i Apple AVFoundation."],
    "help": ["1. Перетягніть відео або цілу папку у велике синє поле (або на іконку програми).\n2. Перший раз програма спитає, куди зберігати готові відео.\n3. Конвертація почнеться сама. Видно відсотки й скільки часу залишилось — для файлу й для всієї черги.\n4. Під час роботи можна докидати ще відео — вони стануть у чергу.\n5. Коли все готово — пролунає звук. «Відкрити папку» покаже результат.\n\nГотові відео мають ті самі назви й дати, оригінали не змінюються.\nЯкщо в папці вже є файл з такою назвою — новий отримає « (2)».",
             "1. Drag videos or a whole folder onto the big blue field (or onto the app icon).\n2. The first time, Konvi asks where to save the converted videos.\n3. Conversion starts by itself. You see the percentage and the time left for the file and the whole queue.\n4. You can add more videos while it works — they join the queue.\n5. When everything is done you hear a sound. “Open folder” shows the result.\n\nConverted videos keep the original names and dates; the originals are not changed.\nIf the folder already has a file with that name, the new one gets “ (2)”.",
             "1. Przeciągnij filmy lub cały folder na duże niebieskie pole (albo na ikonę programu).\n2. Za pierwszym razem Konvi zapyta, gdzie zapisywać gotowe filmy.\n3. Konwersja zacznie się sama. Widać procenty i pozostały czas — dla pliku i całej kolejki.\n4. W trakcie pracy możesz dodawać kolejne filmy — trafią do kolejki.\n5. Gdy wszystko będzie gotowe, usłyszysz dźwięk. „Otwórz folder” pokaże wynik.\n\nGotowe filmy mają te same nazwy i daty, oryginały nie są zmieniane.\nJeśli w folderze jest już plik o tej nazwie, nowy dostanie „ (2)”."],
    "win.title": ["Konvi — конвертер відео H.265 → H.264", "Konvi — H.265 → H.264 video converter", "Konvi — konwerter wideo H.265 → H.264"],
    "sub": ["H.265 (HEVC)  →  H.264   •   без інтернету   •   © 2026 Bohdan K.", "H.265 (HEVC)  →  H.264   •   offline   •   © 2026 Bohdan K.", "H.265 (HEVC)  →  H.264   •   offline   •   © 2026 Bohdan K."],
    "btn.about": ["Про програму", "About", "O programie"],
    "col.name": ["Назва", "Name", "Nazwa"], "col.size": ["Розмір", "Size", "Rozmiar"], "col.dur": ["Тривалість", "Duration", "Czas"],
    "col.codec": ["Кодек", "Codec", "Kodek"], "col.state": ["Стан", "Status", "Stan"],
    "ctx.remove": ["Прибрати з черги", "Remove from queue", "Usuń z kolejki"],
    "ctx.reveal": ["Показати у Finder", "Show in Finder", "Pokaż w Finderze"],
    "btn.dest": ["Змінити папку…", "Change folder…", "Zmień folder…"],
    "btn.clean": ["Прибрати готові", "Clear finished", "Usuń gotowe"],
    "btn.open": ["Відкрити папку", "Open folder", "Otwórz folder"],
    "btn.pause": ["Пауза", "Pause", "Pauza"], "btn.resume": ["Продовжити", "Resume", "Wznów"],
    "btn.stop": ["■  Стоп", "■  Stop", "■  Stop"],
    "busy.t": ["Цей файл зараз конвертується", "This file is being converted", "Ten plik jest teraz konwertowany"],
    "busy.s": ["Щоб прибрати його, спершу натисніть «Стоп».", "To remove it, click “Stop” first.", "Aby go usunąć, najpierw kliknij „Stop”."],
    "dest.near": ["Зберігаю: у папку «H264» поруч з оригіналами", "Saving to: an “H264” folder next to the originals", "Zapis: do folderu „H264” obok oryginałów"],
    "dest.in": ["Зберігаю в:  ", "Saving to:  ", "Zapis do:  "],
    "pick.msg": ["Виберіть папку, куди зберігати готові відео (можна створити нову)", "Choose a folder for the converted videos (you can create a new one)", "Wybierz folder na gotowe filmy (możesz utworzyć nowy)"],
    "pick.ok": ["Зберігати сюди", "Save here", "Zapisuj tutaj"],
    "ask.t": ["Куди зберегти готові відео?", "Where should converted videos be saved?", "Gdzie zapisać gotowe filmy?"],
    "ask.cur": ["Зараз вибрано папку:\n%@", "Current folder:\n%@", "Obecny folder:\n%@"],
    "ask.other": ["Вибрати іншу папку…", "Choose another folder…", "Wybierz inny folder…"],
    "cancel": ["Скасувати", "Cancel", "Anuluj"],
    "ask.first": ["Спершу виберіть або створіть папку — туди програма складе відео у форматі H.264.\nОригінали не змінюються.", "First choose or create a folder — Konvi will put the H.264 videos there.\nYour originals are not changed.", "Najpierw wybierz lub utwórz folder — Konvi zapisze tam filmy H.264.\nOryginały nie są zmieniane."],
    "ask.choose": ["Вибрати папку…", "Choose folder…", "Wybierz folder…"],
    "ask.near": ["Поруч з оригіналами (папка H264)", "Next to the originals (H264 folder)", "Obok oryginałów (folder H264)"],
    "add.msg": ["Виберіть відео (можна кілька) або цілу папку з відео", "Choose videos (several at once) or a whole folder", "Wybierz filmy (kilka naraz) lub cały folder"],
    "add.ok": ["Конвертувати", "Convert", "Konwertuj"],
    "novid.t": ["Тут немає відеофайлів", "No video files here", "Brak plików wideo"],
    "novid.s": ["Підходять: mov, mp4, m4v, mkv, avi, mts, m2ts, 3gp, hevc, webm.", "Supported: mov, mp4, m4v, mkv, avi, mts, m2ts, 3gp, hevc, webm.", "Obsługiwane: mov, mp4, m4v, mkv, avi, mts, m2ts, 3gp, hevc, webm."],
    "st.copyWill": ["Вже H.264 — скопіюю", "Already H.264 — will copy", "Już H.264 — skopiuję"],
    "st.notvideo": ["Не відео", "Not a video", "To nie wideo"],
    "st.wait": ["Очікує", "Waiting", "Oczekuje"],
    "cur.analyzing": ["Аналізую: %@…", "Analyzing: %@…", "Analizuję: %@…"],
    "st.bad": ["✖ Не відео або пошкоджений", "✖ Not a video or damaged", "✖ To nie wideo lub plik uszkodzony"],
    "st.copying": ["Копіюю (вже H.264)", "Copying (already H.264)", "Kopiuję (już H.264)"],
    "err.launch": ["Не вдалося запустити конвертер", "Couldn’t start the converter", "Nie udało się uruchomić konwertera"],
    "st.copied": ["✔ Скопійовано", "✔ Copied", "✔ Skopiowano"], "st.done": ["✔ Готово", "✔ Done", "✔ Gotowe"],
    "st.err": ["Помилка", "Error", "Błąd"], "st.stopped": ["■ Зупинено", "■ Stopped", "■ Zatrzymano"],
    "fin.ok": ["Готово! Сконвертовано: %ld", "Done! Converted: %ld", "Gotowe! Przekonwertowano: %ld"],
    "fin.bad": [", з помилкою: %ld", ", with errors: %ld", ", z błędem: %ld"],
    "fin.badhint": ["Причину помилки видно в колонці «Стан».", "The reason is shown in the “Status” column.", "Przyczyna jest widoczna w kolumnie „Stan”."],
    "fin.okhint": ["Готові відео мають ті самі назви й дати, що й оригінали.", "Converted videos keep the names and dates of the originals.", "Gotowe filmy mają te same nazwy i daty co oryginały."],
    "stop.msg": ["Зупинено. Киньте відео ще раз або перетягніть нові — продовжу з цього файлу.", "Stopped. Drop the videos again or add new ones — I’ll continue from this file.", "Zatrzymano. Upuść filmy ponownie lub dodaj nowe — wznowię od tego pliku."],
    "p.cur": ["Пауза:  %@   —   %ld%%", "Paused:  %@   —   %ld%%", "Pauza:  %@   —   %ld%%"],
    "p.tot": ["Усього:  файл %ld з %ld   —   %ld%%   •   на паузі", "Total:  file %ld of %ld   —   %ld%%   •   paused", "Razem:  plik %ld z %ld   —   %ld%%   •   pauza"],
    "cur.copy": ["Копіюю (вже H.264):  %@", "Copying (already H.264):  %@", "Kopiuję (już H.264):  %@"],
    "cur.run": ["%@   —   %ld%%   •   швидкість %@   •   залишилось %@", "%@   —   %ld%%   •   speed %@   •   %@ left", "%@   —   %ld%%   •   prędkość %@   •   pozostało %@"],
    "tot.run": ["Усього:  файл %ld з %ld   —   %ld%%   •   залишилось %@", "Total:  file %ld of %ld   —   %ld%%   •   %@ left", "Razem:  plik %ld z %ld   —   %ld%%   •   pozostało %@"],
]
// мова: збережена в налаштуваннях, інакше — мова системи (uk/ru/be → uk, pl → pl, інші → en)
var lang: String = {
    if let s = UserDefaults.standard.string(forKey: "lang"), langs.contains(s) { return s }
    let sys = String((Locale.preferredLanguages.first ?? "uk").prefix(2))
    if ["uk", "ru", "be"].contains(sys) { return "uk" }
    return langs.contains(sys) ? sys : "en"
}()
func t(_ k: String) -> String {
    guard let v = tr[k] else { return k }
    let i = langs.firstIndex(of: lang) ?? 0
    return i < v.count ? v[i] : v[0]
}
func tf(_ k: String, _ args: CVarArg...) -> String { String(format: t(k), arguments: args) }

// MARK: - Елемент черги
enum JobState { case wait, run, done, fail, stopped }
final class Item {
    let path: String, name: String, size: Int64
    var dur = 0.0, codec = "", probed = false
    var state = JobState.wait
    var status = t("st.analyzing")
    var color = cText
    init(path: String) {
        self.path = path
        name = (path as NSString).lastPathComponent
        let a = try? FileManager.default.attributesOfItem(atPath: path)
        size = (a?[.size] as? NSNumber)?.int64Value ?? 0
    }
}

// MARK: - Велике поле для перетягування
final class DropView: NSView {
    var onFiles: (([String]) -> Void)?
    var onClick: (() -> Void)?
    var running = false { didSet { refresh() } }
    private var hot = false
    private let l1 = NSTextField(labelWithString: "")
    private let l2 = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        l1.font = .boldSystemFont(ofSize: 17)
        l2.font = .systemFont(ofSize: 13, weight: .medium)
        for l in [l1, l2] { l.alignment = .center; l.translatesAutoresizingMaskIntoConstraints = false; addSubview(l) }
        NSLayoutConstraint.activate([
            l1.centerXAnchor.constraint(equalTo: centerXAnchor), l2.centerXAnchor.constraint(equalTo: centerXAnchor),
            l1.bottomAnchor.constraint(equalTo: centerYAnchor, constant: -2), l2.topAnchor.constraint(equalTo: centerYAnchor, constant: 6),
            l1.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
            l2.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
        ])
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        if hot {
            l1.stringValue = running ? t("drop.hotRun") : t("drop.hot")
            l2.stringValue = " "
            l1.textColor = rgb(134, 239, 172); l2.textColor = rgb(134, 239, 172)
        } else {
            l1.stringValue = t("drop.l1")
            l2.stringValue = t("drop.l2")
            l1.textColor = cBlueText; l2.textColor = cBlueText
        }
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 14, yRadius: 14)
        (hot ? cDropHot : cDropBack).setFill(); path.fill()
        path.lineWidth = 2
        let dash: [CGFloat] = [9, 6]
        path.setLineDash(dash, count: 2, phase: 0)
        (hot ? rgb(34, 197, 94) : cAccent).setStroke(); path.stroke()
    }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { hot = true; refresh(); return .copy }
    override func draggingExited(_ sender: NSDraggingInfo?) { hot = false; refresh() }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hot = false; refresh()
        let paths = fileURLs(sender.draggingPasteboard)
        // обробляємо вже після завершення перетягування (щоб Finder не «висів», поки відкрито вікно)
        DispatchQueue.main.async { self.onFiles?(paths) }
        return !paths.isEmpty
    }
}

// MARK: - Смужка прогресу
final class FlatBar: NSView {
    var value = 0.0 { didSet { needsDisplay = true } }
    var c1 = cAccent, c2 = rgb(99, 102, 241)
    override func draw(_ dirtyRect: NSRect) {
        let b = bounds, r = b.height / 2
        rgb(45, 49, 58).setFill()
        NSBezierPath(roundedRect: b, xRadius: r, yRadius: r).fill()
        let w = b.width * CGFloat(max(0, min(1, value)))
        if w > 0.5 {
            let fr = NSRect(x: 0, y: 0, width: max(w, b.height), height: b.height)
            NSGradient(starting: c1, ending: c2)?.draw(in: NSBezierPath(roundedRect: fr, xRadius: r, yRadius: r), angle: 0)
        }
    }
}

final class Card: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = cCard.cgColor
        layer?.cornerRadius = 14
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class QueueTable: NSTableView {
    var onDelete: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 { onDelete?() } else { super.keyDown(with: event) }
    }
}

func label(_ s: String, size: CGFloat = 13, bold: Bool = false, color: NSColor = cText) -> NSTextField {
    let l = NSTextField(labelWithString: s)
    l.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
    l.textColor = color
    l.lineBreakMode = .byTruncatingMiddle
    l.translatesAutoresizingMaskIntoConstraints = false
    l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return l
}
func button(_ s: String, _ target: AnyObject, _ action: Selector) -> NSButton {
    let b = NSButton(title: s, target: target, action: action)
    b.bezelStyle = .rounded
    b.controlSize = .large
    b.translatesAutoresizingMaskIntoConstraints = false
    return b
}

// MARK: - Програма
final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var window: NSWindow!
    let drop = DropView()
    let table = QueueTable()
    let emptyHint = label(t("empty"), size: 15, color: cMuted)
    let lblCur = label(t("cur.none")), lblTot = label(t("tot.none"))
    let sub = label(t("sub"), size: 12, color: cMuted)
    var btnAbout: NSButton!
    let ctxMenu = NSMenu()
    let barCur = FlatBar(), barTot = FlatBar()
    let lblDest = label("", size: 12, color: cMuted)
    var btnDest: NSButton!, btnOpen: NSButton!, btnPause: NSButton!, btnStop: NSButton!, btnClean: NSButton!

    var items: [Item] = []
    var running = false, paused = false
    var cur: Item?
    var proc: Process?
    var askedThisSession = false
    var okN = 0, badN = 0
    var runStart = Date(), runPaused = 0.0, runDoneSec = 0.0
    var curStart = Date(), curPaused = 0.0, pauseStart: Date?
    var curFrac = 0.0, curSpeed = 0.0, partial = "", stderrBuf = ""
    var lastOutDir = ""
    var pendingOpen: [String] = []
    var launched = false
    var timer: Timer?

    // ---------- запуск ----------
    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenu()
        buildWindow()
        updateDestLabel()
        setRunning(false)
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        NSApp.activate(ignoringOtherApps: true)
        launched = true
        if let snap = ProcessInfo.processInfo.environment["KH_SNAPSHOT"] { snapshot(snap); return }
        if !pendingOpen.isEmpty { let p = pendingOpen; pendingOpen = []; DispatchQueue.main.async { self.add(p) } }
    }
    // файли, кинуті на іконку програми (у Dock чи Finder)
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        if launched { DispatchQueue.main.async { self.add(filenames) } } else { pendingOpen += filenames }
        sender.reply(toOpenOrPrint: .success)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { window.makeKeyAndOrderFront(nil); return true }
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        if running && !confirmStop() { return .terminateCancel }
        if running { stopRun() }
        return .terminateNow
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if running && !confirmStop() { return false }
        if running { stopRun() }
        return true
    }
    func confirmStop() -> Bool {
        let a = NSAlert()
        a.messageText = t("stop.title")
        a.informativeText = t("stop.text")
        a.addButton(withTitle: t("stop.keep"))
        a.addButton(withTitle: t("stop.quit"))
        return a.runModal() == .alertSecondButtonReturn
    }

    // ---------- меню ----------
    func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: t("m.about"), action: #selector(about), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: t("m.hide"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: t("m.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let fileItem = NSMenuItem(); main.addItem(fileItem)
        let fileMenu = NSMenu(title: t("m.file"))
        fileMenu.addItem(withTitle: t("m.add"), action: #selector(pickFiles), keyEquivalent: "o").target = self
        fileMenu.addItem(withTitle: t("m.dest"), action: #selector(pickDestAction), keyEquivalent: "").target = self
        fileMenu.addItem(withTitle: t("m.open"), action: #selector(openFolder), keyEquivalent: "").target = self
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: t("m.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        let langItem = NSMenuItem(); main.addItem(langItem)
        let langMenu = NSMenu(title: t("m.lang"))
        for code in langs {
            let mi = langMenu.addItem(withTitle: langNames[code] ?? code, action: #selector(pickLang(_:)), keyEquivalent: "")
            mi.target = self; mi.representedObject = code; mi.state = code == lang ? .on : .off
        }
        langItem.submenu = langMenu
        let helpItem = NSMenuItem(); main.addItem(helpItem)
        let helpMenu = NSMenu(title: t("m.help"))
        helpMenu.addItem(withTitle: t("m.how"), action: #selector(help), keyEquivalent: "?").target = self
        helpItem.submenu = helpMenu
        NSApp.mainMenu = main
        NSApp.helpMenu = helpMenu
    }

    @objc func about() {
        let credits = NSMutableAttributedString(string: t("about"),
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        let st = NSMutableParagraphStyle(); st.alignment = .center
        credits.addAttribute(.paragraphStyle, value: st, range: NSRange(location: 0, length: credits.length))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits, .applicationName: "Konvi", .applicationVersion: "1.0.0", .version: ""])
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc func help() {
        let a = NSAlert()
        a.messageText = t("m.how")
        a.informativeText = t("help")
        a.runModal()
    }

    // ---------- вікно ----------
    func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = t("win.title")
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = cBg
        window.minSize = NSSize(width: 820, height: 560)
        window.delegate = self
        window.isReleasedWhenClosed = false
        let cv = window.contentView!

        // шапка
        // логотип беремо прямо з Konvi.icns (не залежить від кешу іконок macOS)
        if let img = NSImage(contentsOfFile: resDir + "/Konvi.icns") { NSApp.applicationIconImage = img }
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.translatesAutoresizingMaskIntoConstraints = false
        let title = label("Konvi", size: 22, bold: true)
        btnAbout = button(t("btn.about"), self, #selector(about))
        btnAbout.controlSize = .regular

        // поле
        drop.translatesAutoresizingMaskIntoConstraints = false
        drop.onFiles = { [weak self] p in self?.add(p) }
        drop.onClick = { [weak self] in self?.pickFiles() }

        // черга
        let qCard = Card(); qCard.translatesAutoresizingMaskIntoConstraints = false
        let cols: [(String, String, CGFloat)] = [("name", t("col.name"), 300), ("size", t("col.size"), 90), ("dur", t("col.dur"), 90), ("codec", t("col.codec"), 80), ("state", t("col.state"), 190)]
        for (id, t, w) in cols {
            let c = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            c.title = t; c.width = w; c.minWidth = 60
            if id == "name" { c.resizingMask = .autoresizingMask } else { c.resizingMask = .userResizingMask }
            table.addTableColumn(c)
        }
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.dataSource = self; table.delegate = self
        table.rowHeight = 26
        table.backgroundColor = cCard
        table.gridStyleMask = []
        table.allowsMultipleSelection = true
        if #available(macOS 11.0, *) { table.style = .plain }
        table.registerForDraggedTypes([.fileURL])
        table.cornerView = nil
        table.onDelete = { [weak self] in self?.removeSelected() }
        ctxMenu.addItem(withTitle: t("ctx.remove"), action: #selector(removeClicked), keyEquivalent: "").target = self
        ctxMenu.addItem(withTitle: t("ctx.reveal"), action: #selector(revealClicked), keyEquivalent: "").target = self
        table.menu = ctxMenu
        let scroll = NSScrollView(); scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.drawsBackground = false; scroll.borderType = .noBorder
        qCard.addSubview(scroll)
        emptyHint.alignment = .center
        qCard.addSubview(emptyHint)

        // прогрес
        let pCard = Card(); pCard.translatesAutoresizingMaskIntoConstraints = false
        barTot.c1 = rgb(34, 197, 94); barTot.c2 = rgb(16, 185, 129)
        for v in [lblCur, barCur, lblTot, barTot] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; pCard.addSubview(v) }

        // нижній ряд
        btnDest = button(t("btn.dest"), self, #selector(pickDestAction))
        btnClean = button(t("btn.clean"), self, #selector(cleanDone))
        btnOpen = button(t("btn.open"), self, #selector(openFolder))
        btnPause = button(t("btn.pause"), self, #selector(togglePause))
        btnStop = button(t("btn.stop"), self, #selector(stopClicked))
        btnStop.contentTintColor = cRed
        let row = NSStackView(views: [lblDest, btnDest, NSView(), btnClean, btnOpen, btnPause, btnStop])
        row.orientation = .horizontal; row.spacing = 8; row.translatesAutoresizingMaskIntoConstraints = false
        row.setHuggingPriority(.defaultLow, for: .horizontal)

        for v in [icon, title, sub, btnAbout, drop, qCard, pCard, row] as [NSView] { cv.addSubview(v) }
        let m: CGFloat = 18
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: m),
            icon.topAnchor.constraint(equalTo: cv.topAnchor, constant: 12),
            icon.widthAnchor.constraint(equalToConstant: 48), icon.heightAnchor.constraint(equalToConstant: 48),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            title.topAnchor.constraint(equalTo: cv.topAnchor, constant: 13),
            sub.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            sub.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            sub.trailingAnchor.constraint(lessThanOrEqualTo: btnAbout.leadingAnchor, constant: -10),
            btnAbout.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -m),
            btnAbout.centerYAnchor.constraint(equalTo: icon.centerYAnchor),

            drop.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 14),
            drop.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: m),
            drop.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -m),
            drop.heightAnchor.constraint(equalToConstant: 104),

            qCard.topAnchor.constraint(equalTo: drop.bottomAnchor, constant: 12),
            qCard.leadingAnchor.constraint(equalTo: drop.leadingAnchor),
            qCard.trailingAnchor.constraint(equalTo: drop.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: qCard.topAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: qCard.leadingAnchor, constant: 10),
            scroll.trailingAnchor.constraint(equalTo: qCard.trailingAnchor, constant: -10),
            scroll.bottomAnchor.constraint(equalTo: qCard.bottomAnchor, constant: -10),
            emptyHint.centerXAnchor.constraint(equalTo: qCard.centerXAnchor),
            emptyHint.centerYAnchor.constraint(equalTo: qCard.centerYAnchor, constant: 10),

            pCard.topAnchor.constraint(equalTo: qCard.bottomAnchor, constant: 12),
            pCard.leadingAnchor.constraint(equalTo: drop.leadingAnchor),
            pCard.trailingAnchor.constraint(equalTo: drop.trailingAnchor),
            pCard.heightAnchor.constraint(equalToConstant: 104),
            lblCur.topAnchor.constraint(equalTo: pCard.topAnchor, constant: 12),
            barCur.topAnchor.constraint(equalTo: lblCur.bottomAnchor, constant: 7),
            lblTot.topAnchor.constraint(equalTo: barCur.bottomAnchor, constant: 12),
            barTot.topAnchor.constraint(equalTo: lblTot.bottomAnchor, constant: 7),
            barCur.heightAnchor.constraint(equalToConstant: 12), barTot.heightAnchor.constraint(equalToConstant: 12),

            row.topAnchor.constraint(equalTo: pCard.bottomAnchor, constant: 12),
            row.leadingAnchor.constraint(equalTo: drop.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: drop.trailingAnchor),
            row.bottomAnchor.constraint(equalTo: cv.bottomAnchor, constant: -14),
        ])
        for v in [lblCur, barCur, lblTot, barTot] as [NSView] {
            v.leadingAnchor.constraint(equalTo: pCard.leadingAnchor, constant: 16).isActive = true
            v.trailingAnchor.constraint(equalTo: pCard.trailingAnchor, constant: -16).isActive = true
        }
        lblCur.font = .systemFont(ofSize: 13, weight: .medium); lblTot.font = .systemFont(ofSize: 13, weight: .medium)
        window.center()
        window.setFrameAutosaveName("KonverterMain")
        window.makeKeyAndOrderFront(nil)
        updateEmpty()
    }

    // ---------- таблиця ----------
    func numberOfRows(in tableView: NSTableView) -> Int { items.count }
    func tableView(_ tv: NSTableView, viewFor col: NSTableColumn?, row: Int) -> NSView? {
        guard let col = col, row < items.count else { return nil }
        let id = col.identifier
        var cell = tv.makeView(withIdentifier: id, owner: nil) as? NSTableCellView
        if cell == nil {
            let c = NSTableCellView(); c.identifier = id
            let tf = NSTextField(labelWithString: "")
            tf.translatesAutoresizingMaskIntoConstraints = false
            tf.lineBreakMode = .byTruncatingMiddle
            tf.font = .systemFont(ofSize: 13)
            c.addSubview(tf); c.textField = tf
            NSLayoutConstraint.activate([
                tf.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 4),
                tf.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -4),
                tf.centerYAnchor.constraint(equalTo: c.centerYAnchor),
            ])
            cell = c
        }
        let it = items[row]
        let s: String
        switch id.rawValue {
        case "name": s = it.name
        case "size": s = fmtSize(it.size)
        case "dur": s = it.probed ? fmtDur(it.dur) : "…"
        case "codec": s = it.probed ? (it.codec.isEmpty ? "—" : it.codec.uppercased()) : "…"
        default: s = it.status
        }
        cell!.textField!.stringValue = s
        cell!.textField!.textColor = it.color
        return cell
    }
    func tableView(_ tv: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
        tv.setDropRow(-1, dropOperation: .on)
        return .copy
    }
    func tableView(_ tv: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        let p = fileURLs(info.draggingPasteboard)
        DispatchQueue.main.async { self.add(p) }
        return !p.isEmpty
    }
    func reload(_ it: Item) {
        if let i = items.firstIndex(where: { $0 === it }) {
            table.reloadData(forRowIndexes: IndexSet(integer: i), columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
        }
    }
    func updateEmpty() { emptyHint.isHidden = !items.isEmpty }
    func setStatus(_ it: Item, _ s: String, _ c: NSColor) { it.status = s; it.color = c; reload(it) }

    func remove(_ list: [Item]) {
        var blocked = false
        for it in list {
            if it.state == .run { blocked = true; continue }
            items.removeAll { $0 === it }
        }
        table.reloadData(); updateEmpty()
        if blocked { info(t("busy.t"), t("busy.s")) }
    }
    func removeSelected() { remove(table.selectedRowIndexes.compactMap { $0 < items.count ? items[$0] : nil }) }
    @objc func removeClicked() {
        let r = table.clickedRow
        guard r >= 0, r < items.count else { return }
        if table.selectedRowIndexes.contains(r) { removeSelected() } else { remove([items[r]]) }
    }
    @objc func revealClicked() {
        let r = table.clickedRow
        guard r >= 0, r < items.count else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: items[r].path)])
    }
    @objc func cleanDone() { remove(items.filter { $0.state == .done || $0.state == .fail }) }

    func info(_ t: String, _ s: String) {
        let a = NSAlert(); a.messageText = t; a.informativeText = s; a.runModal()
    }

    // ---------- куди зберігати ----------
    func savedDest() -> String { runSync("/bin/bash", [convertSh, "--dest"]).trimmingCharacters(in: .whitespacesAndNewlines) }
    func setDest(_ p: String) { runSync("/bin/bash", [convertSh, "--set-dest", p]); updateDestLabel() }
    func updateDestLabel() {
        let d = savedDest()
        lblDest.stringValue = d.isEmpty ? t("dest.near") : t("dest.in") + d
        lblDest.toolTip = d
    }
    func pickDest() -> Bool {
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true
        p.allowsMultipleSelection = false
        p.message = t("pick.msg")
        p.prompt = t("pick.ok")
        let d = savedDest()
        if !d.isEmpty { p.directoryURL = URL(fileURLWithPath: d) }
        guard p.runModal() == .OK, let u = p.url else { return false }
        setDest(u.path); askedThisSession = true
        return true
    }
    @objc func pickDestAction() { _ = pickDest() }
    // Спершу питаємо, куди зберігати (раз за сеанс)
    func askDest() -> Bool {
        let a = NSAlert()
        a.messageText = t("ask.t")
        let d = savedDest()
        if !d.isEmpty && FileManager.default.fileExists(atPath: d) {
            a.informativeText = tf("ask.cur", d)
            a.addButton(withTitle: t("pick.ok"))
            a.addButton(withTitle: t("ask.other"))
            a.addButton(withTitle: t("cancel"))
            switch a.runModal() {
            case .alertFirstButtonReturn: askedThisSession = true; return true
            case .alertSecondButtonReturn: return pickDest()
            default: return false
            }
        }
        a.informativeText = t("ask.first")
        a.addButton(withTitle: t("ask.choose"))
        a.addButton(withTitle: t("ask.near"))
        a.addButton(withTitle: t("cancel"))
        switch a.runModal() {
        case .alertFirstButtonReturn: return pickDest()
        case .alertSecondButtonReturn: setDest(""); askedThisSession = true; return true
        default: return false
        }
    }

    // ---------- додавання ----------
    @objc func pickFiles() {
        let p = NSOpenPanel()
        p.canChooseFiles = true; p.canChooseDirectories = true; p.allowsMultipleSelection = true
        p.message = t("add.msg")
        p.prompt = t("add.ok")
        guard p.runModal() == .OK else { return }
        add(p.urls.map { $0.path })
    }
    func add(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        let listed = runSync("/bin/bash", [convertSh, "--list"] + paths)
            .split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        if listed.isEmpty { info(t("novid.t"), t("novid.s")); return }
        if ProcessInfo.processInfo.environment["KH_AUTODEST"] != nil { askedThisSession = true }   // для автотесту
        if !running && !askedThisSession && !askDest() { return }
        var added = 0
        for p in listed {
            if items.contains(where: { $0.path == p && ($0.state == .wait || $0.state == .run || $0.state == .stopped) }) { continue }
            let it = Item(path: p)
            items.append(it); probe(it); added += 1
        }
        table.reloadData(); updateEmpty()
        if added > 0 {
            if let last = items.last, let i = items.firstIndex(where: { $0 === last }) { table.scrollRowToVisible(i) }
            if !running { startRun() }
        }
    }
    func probe(_ it: Item) {
        DispatchQueue.global(qos: .userInitiated).async {
            let out = runSync(ffprobePath, ["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=codec_name:format=duration",
                                             "-of", "default=nw=1", it.path])
            var codec = "", dur = 0.0
            for line in out.split(separator: "\n") {
                if line.hasPrefix("codec_name=") && codec.isEmpty { codec = String(line.dropFirst(11)) }
                if line.hasPrefix("duration="), let d = Double(line.dropFirst(9)) { dur = d }
            }
            DispatchQueue.main.async {
                it.codec = codec; it.dur = dur; it.probed = true
                if it.state == .wait {
                    it.status = codec == "h264" ? t("st.copyWill") : (codec.isEmpty ? t("st.notvideo") : t("st.wait"))
                }
                self.reload(it)
                if self.running && self.cur == nil { self.next() }
            }
        }
    }

    // ---------- конвертація ----------
    func setRunning(_ on: Bool) {
        running = on
        drop.running = on
        btnPause.isEnabled = on; btnStop.isEnabled = on
        btnDest.isEnabled = !on; btnClean.isEnabled = !on
        btnOpen.isEnabled = !lastOutDir.isEmpty
        if !on { paused = false; btnPause.title = t("btn.pause"); pauseStart = nil }
    }
    func startRun() {
        let waiting = items.filter { $0.state == .wait || $0.state == .stopped }
        if waiting.isEmpty { return }
        for it in waiting where it.state == .stopped { it.state = .wait; setStatus(it, t("st.wait"), cText) }
        okN = 0; badN = 0; runDoneSec = 0; runPaused = 0; runStart = Date()
        setRunning(true)
        next()
    }
    func next() {
        guard running, cur == nil else { return }
        guard let it = items.first(where: { $0.state == .wait }) else { finishRun(); return }
        if !it.probed { lblCur.stringValue = tf("cur.analyzing", it.name); return }   // продовжимо, коли ffprobe відповість
        if it.codec.isEmpty {
            it.state = .fail; badN += 1; setStatus(it, t("st.bad"), cRed)
            next(); return
        }
        launch(it)
    }
    func launch(_ it: Item) {
        it.state = .run
        setStatus(it, it.codec == "h264" ? t("st.copying") : "0%", cBlueText)
        cur = it; curFrac = 0; curSpeed = 0; curStart = Date(); curPaused = 0; partial = ""; stderrBuf = ""
        let d = savedDest()
        let outDir = d.isEmpty ? ((it.path as NSString).deletingLastPathComponent + "/H264") : d
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [convertSh, it.path]
        var env = ProcessInfo.processInfo.environment; env["KH_PROGRESS"] = "1"; env["KONVI_LANG"] = lang; p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out; p.standardError = err; p.standardInput = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            let s = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async { if self.cur === it { self.consume(s, it) } }
        }
        err.fileHandleForReading.readabilityHandler = { h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            let s = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async { if self.cur === it { self.stderrBuf += s } }
        }
        p.terminationHandler = { pr in
            let code = pr.terminationStatus
            // даємо дочитати останні повідомлення
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.jobEnded(it, code: code, outDir: outDir) }
        }
        do { try p.run(); proc = p }
        catch { stderrBuf = t("err.launch"); jobEnded(it, code: 1, outDir: outDir) }
    }
    func consume(_ s: String, _ it: Item) {
        partial += s
        var lines = partial.components(separatedBy: CharacterSet(charactersIn: "\r\n"))
        partial = lines.removeLast()
        for line in lines {
            if line.hasPrefix("out_time_us=") || line.hasPrefix("out_time_ms=") {
                if let v = Double(line.split(separator: "=").last ?? ""), it.dur > 0 { curFrac = min(1, max(0, v / 1e6 / it.dur)) }
            } else if line.hasPrefix("speed=") {
                let v = line.dropFirst(6).replacingOccurrences(of: "x", with: "").trimmingCharacters(in: .whitespaces)
                if let sp = Double(v) { curSpeed = sp }
            } else if let r = line.range(of: #"progress:\s*[0-9.]+"#, options: .regularExpression) {
                // HDR-відео: конвертер Apple (avconvert) друкує відсотки
                let num = line[r].split(whereSeparator: { $0 == ":" || $0 == " " }).last.map(String.init) ?? ""
                if let pct = Double(num) { curFrac = min(1, pct / 100); curSpeed = 0 }
            }
        }
    }
    func jobEnded(_ it: Item, code: Int32, outDir: String) {
        guard cur === it else { return }   // уже зупинено вручну
        if code == 0 {
            it.state = .done; okN += 1
            setStatus(it, it.codec == "h264" ? t("st.copied") : t("st.done"), cGreenText)
            lastOutDir = outDir; btnOpen.isEnabled = true
        } else {
            it.state = .fail; badN += 1
            let msg = stderrBuf.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.last ?? ""
            setStatus(it, "✖ " + (msg.isEmpty ? t("st.err") : msg), cRed)
        }
        runDoneSec += it.dur
        cur = nil; proc = nil
        barCur.value = 0
        next()
    }
    func finishRun() {
        setRunning(false)
        barCur.value = 0; barTot.value = 1
        lblCur.stringValue = t("cur.none")
        var msg = tf("fin.ok", okN)
        if badN > 0 { msg += tf("fin.bad", badN) }
        lblTot.stringValue = msg
        NSSound(named: "Glass")?.play()
        NSApp.requestUserAttention(.informationalRequest)
        guard okN > 0 || badN > 0 else { return }
        let a = NSAlert()
        a.messageText = msg
        a.informativeText = badN > 0 ? t("fin.badhint") : t("fin.okhint")
        a.addButton(withTitle: t("btn.open"))
        a.addButton(withTitle: "OK")
        a.beginSheetModal(for: window) { r in if r == .alertFirstButtonReturn { self.openFolder() } }
    }

    // процеси: bash -> ffmpeg/avconvert/caffeinate
    func tree(_ pid: Int32) -> [Int32] {
        let kids = runSync("/usr/bin/pgrep", ["-P", String(pid)]).split(separator: "\n").compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }
        return kids + kids.flatMap { tree($0) }
    }
    func signalAll(_ sig: Int32) {
        guard let p = proc, p.isRunning else { return }
        let pids = [p.processIdentifier] + tree(p.processIdentifier)
        for pid in pids.reversed() { kill(pid, sig) }
    }
    @objc func togglePause() {
        guard running, cur != nil else { return }
        if paused {
            signalAll(SIGCONT)
            if let ps = pauseStart { let d = Date().timeIntervalSince(ps); curPaused += d; runPaused += d }
            pauseStart = nil; paused = false; btnPause.title = t("btn.pause")
        } else {
            signalAll(SIGSTOP)
            pauseStart = Date(); paused = true; btnPause.title = t("btn.resume")
        }
    }
    @objc func stopClicked() { if running { stopRun() } }
    func stopRun() {
        if let p = proc {
            let pid = p.processIdentifier
            let pids = [pid] + tree(pid)
            if paused { for x in pids { kill(x, SIGCONT) } }
            for x in pids.reversed() { kill(x, SIGTERM) }
            // прибираємо недороблені тимчасові файли
            let d = savedDest()
            if let it = cur {
                let outDir = d.isEmpty ? ((it.path as NSString).deletingLastPathComponent + "/H264") : d
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    let fm = FileManager.default
                    for f in (try? fm.contentsOfDirectory(atPath: outDir)) ?? [] where f.hasPrefix(".tmp_\(pid)_") || f.hasPrefix(".av_\(pid).") {
                        try? fm.removeItem(atPath: outDir + "/" + f)
                    }
                }
            }
        }
        if let it = cur { it.state = .stopped; setStatus(it, t("st.stopped"), cAmber) }
        cur = nil; proc = nil
        setRunning(false)
        barCur.value = 0
        lblCur.stringValue = t("stop.msg")
    }
    @objc func openFolder() {
        var d = lastOutDir
        if d.isEmpty { d = savedDest() }
        guard !d.isEmpty, FileManager.default.fileExists(atPath: d) else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: d))
    }

    // Тест: заповнює вікно прикладом і зберігає його картинку (KH_SNAPSHOT=шлях.png)
    func snapshot(_ path: String) {
        let demo: [(String, Double, String, JobState, String, NSColor)] = [
            ("IMG_0412.MOV", 252, "hevc", .done, t("st.done"), cGreenText), ("IMG_0413.MOV", 178, "hevc", .run, "47%", cBlueText),
            ("Весілля — частина 1.mp4", 1120, "hevc", .wait, t("st.wait"), cText), ("Відео від тата.mp4", 48, "h264", .wait, t("st.copyWill"), cText)]
        for d in demo {
            let it = Item(path: "/tmp/" + d.0); it.dur = d.1; it.codec = d.2; it.probed = true; it.state = d.3; it.status = d.4; it.color = d.5
            items.append(it)
        }
        table.reloadData(); updateEmpty()
        running = true; drop.running = true; btnPause.isEnabled = true; btnStop.isEnabled = true
        cur = items[1]; curFrac = 0.47; curSpeed = 1.84; okN = 1
        curStart = Date().addingTimeInterval(-60); runStart = Date().addingTimeInterval(-200); runDoneSec = 252
        tick()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let v = self.window.contentView!.superview!
            if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            exit(0)
        }
    }

    // ---------- мова ----------
    @objc func pickLang(_ sender: NSMenuItem) {
        guard let code = sender.representedObject as? String, code != lang else { return }
        lang = code
        UserDefaults.standard.set(code, forKey: "lang")
        buildMenu()
        applyTexts()
    }
    func applyTexts() {
        window.title = t("win.title")
        sub.stringValue = t("sub"); btnAbout.title = t("btn.about")
        for (id, k) in [("name", "col.name"), ("size", "col.size"), ("dur", "col.dur"), ("codec", "col.codec"), ("state", "col.state")] {
            table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(id))?.title = t(k)
        }
        if ctxMenu.items.count == 2 { ctxMenu.items[0].title = t("ctx.remove"); ctxMenu.items[1].title = t("ctx.reveal") }
        btnDest.title = t("btn.dest"); btnClean.title = t("btn.clean"); btnOpen.title = t("btn.open")
        btnPause.title = paused ? t("btn.resume") : t("btn.pause"); btnStop.title = t("btn.stop")
        emptyHint.stringValue = t("empty")
        drop.refresh()
        updateDestLabel()
        if !running { lblCur.stringValue = t("cur.none"); if okN == 0 && badN == 0 { lblTot.stringValue = t("tot.none") } }
        for it in items {
            switch it.state {
            case .wait: it.status = !it.probed ? t("st.analyzing") : (it.codec == "h264" ? t("st.copyWill") : (it.codec.isEmpty ? t("st.notvideo") : t("st.wait")))
            case .done: it.status = it.codec == "h264" ? t("st.copied") : t("st.done")
            case .stopped: it.status = t("st.stopped")
            case .run: if it.codec == "h264" { it.status = t("st.copying") }
            case .fail: if it.codec.isEmpty { it.status = t("st.bad") }
            }
        }
        table.reloadData()
        tick()
    }

    // ---------- щопівсекунди: прогрес і скільки залишилось ----------
    func tick() {
        guard running, let it = cur else { return }
        let now = Date()
        let pausedNow = pauseStart.map { now.timeIntervalSince($0) } ?? 0
        let curEl = now.timeIntervalSince(curStart) - curPaused - pausedNow
        let runEl = now.timeIntervalSince(runStart) - runPaused - pausedNow
        let f = curFrac
        barCur.value = f
        let pct = Int(f * 100)
        if it.codec != "h264" { it.status = "\(pct)%"; reload(it) }

        // загальний прогрес: у секундах відео
        var all = runDoneSec
        for x in items where x.state == .wait || x.state == .run { all += x.dur }
        let done = runDoneSec + f * it.dur
        let ft = all > 0 ? min(1, done / all) : 0
        barTot.value = ft
        let n = okN + badN + 1
        let cnt = n + items.filter { $0.state == .wait }.count

        if paused {
            lblCur.stringValue = tf("p.cur", it.name, pct)
            lblTot.stringValue = tf("p.tot", n, cnt, Int(ft * 100))
            return
        }
        if it.codec == "h264" {
            lblCur.stringValue = tf("cur.copy", it.name)
        } else {
            var sp = curSpeed
            if sp <= 0 && f > 0.01 && curEl > 0 && it.dur > 0 { sp = f * it.dur / curEl }
            let etaCur = f > 0.01 && curEl > 3 ? curEl * (1 - f) / f : -1
            let spTxt = sp > 0 ? String(format: "%.2fx", sp) : "…"
            lblCur.stringValue = tf("cur.run", it.name, pct, spTxt, fmtEta(etaCur))
        }
        let rate = runEl > 3 ? done / runEl : 0       // секунд відео за секунду роботи
        let etaTot = rate > 0 && done > 0 ? (all - done) / rate : -1
        lblTot.stringValue = tf("tot.run", n, cnt, Int(ft * 100), fmtEta(etaTot))
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
