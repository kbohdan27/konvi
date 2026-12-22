// Konvi 1.0.0 — елементи інтерфейсу, аналіз файлів і фонова робота.
// Написано на C# 2.0 (без var, лямбд, LINQ), щоб компілювалося вбудованим у Windows 7 компілятором (.NET 2.0/3.5).
// © 2026 Bohdan K.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace KH264
{
    // ===================== Мови інтерфейсу: lang\<код>.json (плоский JSON «ключ: текст») =====================
    public static class L
    {
        private static Dictionary<string, string> cur = new Dictionary<string, string>();
        private static Dictionary<string, string> fb = new Dictionary<string, string>();
        public static string Code = "uk";
        public static string Dir = "";
        // Мову системи: uk / ru / be -> uk, pl -> pl, решта -> en
        public static string SystemLang()
        {
            string c = "en";
            try { c = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName.ToLowerInvariant(); } catch { }
            if (c == "uk" || c == "ru" || c == "be") return "uk";
            if (c == "pl") return "pl";
            return "en";
        }
        public static string[] Available()
        {
            List<string> r = new List<string>();
            try { foreach (string f in Directory.GetFiles(Dir, "*.json")) r.Add(Path.GetFileNameWithoutExtension(f).ToLowerInvariant()); } catch { }
            r.Sort();
            return r.ToArray();
        }
        public static bool Load(string dir, string code)
        {
            Dir = dir;
            if (fb.Count == 0) fb = Read(Path.Combine(dir, "uk.json"));
            Dictionary<string, string> d = Read(Path.Combine(dir, code + ".json"));
            if (d.Count == 0 && code != "uk") { code = "uk"; d = fb; }
            cur = d; Code = code;
            return d.Count > 0;
        }
        // Назва мови для меню — з самого файлу («lang.name»)
        public static string NameOf(string code)
        {
            Dictionary<string, string> d = Read(Path.Combine(Dir, code + ".json"));
            string n;
            return d.TryGetValue("lang.name", out n) ? n : code;
        }
        public static string T(string key)
        {
            string v;
            if (cur.TryGetValue(key, out v) && v.Length > 0) return v;
            if (fb.TryGetValue(key, out v) && v.Length > 0) return v;
            return key;
        }
        // «форма1|форма2|форма3»: uk/pl — 1 / 2–4 / 5+; en — 1 / інше
        public static string Plural(int n, string key)
        {
            string[] f = T("pl." + key).Split('|');
            int i;
            int m10 = Math.Abs(n) % 10, m100 = Math.Abs(n) % 100;
            if (Code == "en" || f.Length < 3) i = (n == 1) ? 0 : 1;
            else if (n == 1 || (Code == "uk" && m10 == 1 && m100 != 11)) i = 0;
            else if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) i = 1;
            else i = 2;
            if (i >= f.Length) i = f.Length - 1;
            return n.ToString(CultureInfo.InvariantCulture) + " " + f[i];
        }
        public static Dictionary<string, string> Read(string file)
        {
            Dictionary<string, string> d = new Dictionary<string, string>();
            try { if (File.Exists(file)) Parse(File.ReadAllText(file, Encoding.UTF8), d); } catch { }
            return d;
        }
        // Мінімальний розбір плоского JSON-об'єкта з рядковими значеннями
        public static void Parse(string s, Dictionary<string, string> d)
        {
            int i = 0, n = s.Length;
            while (i < n)
            {
                string k = Str(s, ref i); if (k == null) break;
                while (i < n && s[i] != ':') i++;
                i++;
                string v = Str(s, ref i); if (v == null) break;
                d[k] = v;
            }
        }
        private static string Str(string s, ref int i)
        {
            int n = s.Length;
            while (i < n && s[i] != '"') i++;
            if (i >= n) return null;
            i++;
            StringBuilder b = new StringBuilder();
            while (i < n && s[i] != '"')
            {
                char c = s[i++];
                if (c == '\\' && i < n)
                {
                    char e = s[i++];
                    switch (e)
                    {
                        case 'n': b.Append('\n'); break;
                        case 'r': b.Append('\r'); break;
                        case 't': b.Append('\t'); break;
                        case 'u':
                            if (i + 4 <= n) { b.Append((char)Convert.ToInt32(s.Substring(i, 4), 16)); i += 4; }
                            break;
                        default: b.Append(e); break;
                    }
                }
                else b.Append(c);
            }
            i++;
            return b.ToString();
        }
    }

    // ===================== Перевірка оновлень (GitHub Releases), у фоні; без інтернету — мовчки нічого =====================
    public class Updater
    {
        public volatile bool Done;
        public bool Ok, HasUpdate;
        public string Latest = "", Url = "", Notes = "", Error = "";
        public static Updater Begin(string repo, string current)
        {
            Updater u = new Updater();
            Thread t = new Thread(delegate ()
            {
                try { u.Work(repo, current); } catch (Exception ex) { u.Error = ex.Message; }
                u.Done = true;
            });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal;
            t.Start();
            return u;
        }
        private void Work(string repo, string current)
        {
            if (string.IsNullOrEmpty(repo) || repo.IndexOf('/') <= 0) { Error = "repo"; return; }
            // GitHub вимагає TLS 1.2 (3072). Старий .NET без оновлень його не знає — тоді виняток, і ми тихо виходимо.
            try { System.Net.ServicePointManager.SecurityProtocol = (System.Net.SecurityProtocolType)3072 | System.Net.SecurityProtocolType.Tls; }
            catch { System.Net.ServicePointManager.SecurityProtocol = (System.Net.SecurityProtocolType)3072; }
            System.Net.HttpWebRequest rq = (System.Net.HttpWebRequest)System.Net.WebRequest.Create("https://api.github.com/repos/" + repo + "/releases/latest");
            rq.UserAgent = "Konvi-update-check";
            rq.Accept = "application/vnd.github+json";
            rq.Timeout = 8000; rq.ReadWriteTimeout = 8000;
            string json;
            using (System.Net.WebResponse rs = rq.GetResponse())
            using (StreamReader sr = new StreamReader(rs.GetResponseStream(), Encoding.UTF8)) json = sr.ReadToEnd();
            string tag = Field(json, "tag_name");
            if (tag.Length == 0) { Error = "no tag"; return; }
            Latest = tag.TrimStart('v', 'V');
            Notes = Field(json, "body");
            Url = "https://github.com/" + repo + "/releases/tag/" + tag;
            Ok = true;
            HasUpdate = Compare(Latest, current) > 0;
        }
        // Значення верхнього рядкового поля JSON (без повного розбору)
        public static string Field(string json, string name)
        {
            int depth = 0, i = 0, n = json.Length;
            while (i < n)
            {
                char c = json[i];
                if (c == '"')
                {
                    int st = i; i++;
                    while (i < n && json[i] != '"') { if (json[i] == '\\') i++; i++; }
                    string key = json.Substring(st + 1, Math.Max(0, i - st - 1)); i++;
                    int j = i; while (j < n && (json[j] == ' ' || json[j] == '\n' || json[j] == '\r' || json[j] == '\t')) j++;
                    if (depth == 1 && j < n && json[j] == ':' && key == name)
                    {
                        j++; while (j < n && json[j] != '"' && json[j] != 'n' && json[j] != '{' && json[j] != '[') j++;
                        if (j < n && json[j] == '"')
                        {
                            Dictionary<string, string> d = new Dictionary<string, string>();
                            L.Parse("\"v\":" + json.Substring(j), d);
                            string v; return d.TryGetValue("v", out v) ? v : "";
                        }
                        return "";
                    }
                    continue;
                }
                if (c == '{' || c == '[') depth++;
                else if (c == '}' || c == ']') depth--;
                i++;
            }
            return "";
        }
        // 1.2.0 > 1.10.0? Порівнюємо числа по частинах
        public static int Compare(string a, string b)
        {
            string[] x = a.Split('.', '-', '+'), y = b.Split('.', '-', '+');
            for (int i = 0; i < 3; i++)
            {
                int p = 0, q = 0;
                if (i < x.Length) int.TryParse(x[i], out p);
                if (i < y.Length) int.TryParse(y[i], out q);
                if (p != q) return p > q ? 1 : -1;
            }
            return 0;
        }
    }

    // ===================== Тема =====================
    public static class Th
    {
        public static Color Bg = Color.FromArgb(0x12, 0x12, 0x14);
        public static Color Panel = Color.FromArgb(0x1C, 0x1C, 0x1F);
        public static Color Raised = Color.FromArgb(0x23, 0x23, 0x27);
        public static Color Hover = Color.FromArgb(0x2C, 0x2C, 0x31);
        public static Color Inset = Color.FromArgb(0x16, 0x16, 0x18);
        public static Color Border = Color.FromArgb(0x2A, 0x2A, 0x2E);
        public static Color BorderHi = Color.FromArgb(0x3A, 0x3A, 0x40);
        public static Color Fg = Color.FromArgb(0xEC, 0xEC, 0xEE);
        public static Color Sub = Color.FromArgb(0x9A, 0x9A, 0xA1);
        public static Color Faint = Color.FromArgb(0x66, 0x66, 0x6D);
        public static Color Accent = Color.FromArgb(0xC9, 0xA9, 0x6E);
        public static Color AccentHi = Color.FromArgb(0xD8, 0xBC, 0x88);
        public static Color OnAccent = Color.FromArgb(0x17, 0x15, 0x12);
        public static Color Ok = Color.FromArgb(0x8F, 0xBF, 0x95);
        public static Color Err = Color.FromArgb(0xE0, 0x8A, 0x7A);
        public static Color CloseRed = Color.FromArgb(0xC4, 0x2B, 0x1C);
        public static bool Animations = true;

        public static void UseBlueAccent(bool blue)
        {
            if (blue) { Accent = Color.FromArgb(0x5B, 0x8D, 0xEF); AccentHi = Color.FromArgb(0x78, 0xA2, 0xF3); OnAccent = Color.FromArgb(0xF7, 0xF8, 0xFA); }
            else { Accent = Color.FromArgb(0xC9, 0xA9, 0x6E); AccentHi = Color.FromArgb(0xD8, 0xBC, 0x88); OnAccent = Color.FromArgb(0x17, 0x15, 0x12); }
        }

        private static Dictionary<string, Font> fonts = new Dictionary<string, Font>();
        public static Font F(string family, float size)
        {
            string k = family + "|" + size.ToString(CultureInfo.InvariantCulture);
            Font f;
            if (!fonts.TryGetValue(k, out f))
            {
                float px = size * 96f / 72f;   // у пікселях: при масштабі 125% (Windows 7, «стиль XP») текст не виростає й не обрізається
                try { f = new Font(family, px, GraphicsUnit.Pixel); } catch { f = new Font("Segoe UI", px, GraphicsUnit.Pixel); }
                fonts[k] = f;
            }
            return f;
        }
        public static Font UI(float s) { return F("Segoe UI", s); }
        public static Font Light(float s) { return F("Segoe UI Light", s); }
        public static Font Semi(float s) { return F("Segoe UI Semibold", s); }

        public static Color Mix(Color a, Color b, double t)
        {
            if (t <= 0) return a;
            if (t >= 1) return b;
            return Color.FromArgb(
                (int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));
        }
        public static void Text(Graphics g, string s, Font f, Rectangle r, Color c, TextFormatFlags fl)
        {
            if (string.IsNullOrEmpty(s) || r.Width <= 0 || r.Height <= 0) return;
            TextRenderer.DrawText(g, s, f, r, c, fl | TextFormatFlags.NoPrefix);
        }
        public static Color ParentBack(Control c)
        {
            Control p = c.Parent;
            if (p == null) return Bg;
            DropZone dz = p as DropZone;
            if (dz != null) return dz.CurrentFill;
            return p.BackColor;
        }
    }

    public static class Gfx
    {
        public static GraphicsPath Round(RectangleF r, float rad)
        {
            GraphicsPath p = new GraphicsPath();
            float d = Math.Min(rad * 2f, Math.Min(r.Width, r.Height));
            if (d < 1f) { p.AddRectangle(r); return p; }
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }
        public static void Fill(Graphics g, RectangleF r, float rad, Color c)
        {
            using (GraphicsPath p = Round(r, rad)) using (SolidBrush b = new SolidBrush(c)) g.FillPath(b, p);
        }
        public static void Stroke(Graphics g, RectangleF r, float rad, Color c, float w)
        {
            using (GraphicsPath p = Round(r, rad)) using (Pen pen = new Pen(c, w)) g.DrawPath(pen, p);
        }
    }

    // ===================== Плавна зміна значення (анімації 150–250 мс) =====================
    public class Tween
    {
        public double V, T;
        private readonly double k;
        private readonly Control owner;
        private readonly System.Windows.Forms.Timer tm;
        public Tween(Control owner, double k)
        {
            this.owner = owner; this.k = k;
            tm = new System.Windows.Forms.Timer();
            tm.Interval = 15;
            tm.Tick += new EventHandler(Tick);
        }
        public void To(double t)
        {
            T = t;
            if (!Th.Animations) { V = t; tm.Stop(); owner.Invalidate(true); return; }
            if (Math.Abs(T - V) > 0.001) tm.Start();
        }
        public void Set(double v) { V = v; T = v; tm.Stop(); owner.Invalidate(true); }
        private void Tick(object s, EventArgs e)
        {
            double d = T - V;
            if (Math.Abs(d) < 0.004) { V = T; tm.Stop(); }
            else V += d * k;
            if (owner.IsDisposed) { tm.Stop(); return; }
            owner.Invalidate(true);
        }
    }

    // ===================== Тонкі лінійні іконки одного стилю (сітка 24×24) =====================
    public static class Icons
    {
        private static PointF P(RectangleF r, float x, float y) { return new PointF(r.X + x * r.Width / 24f, r.Y + y * r.Height / 24f); }
        private static RectangleF R(RectangleF r, float x, float y, float w, float h)
        {
            return new RectangleF(r.X + x * r.Width / 24f, r.Y + y * r.Height / 24f, w * r.Width / 24f, h * r.Height / 24f);
        }
        private static void L(Graphics g, Pen p, RectangleF r, float x1, float y1, float x2, float y2) { g.DrawLine(p, P(r, x1, y1), P(r, x2, y2)); }
        private static void Poly(Graphics g, Pen p, RectangleF r, bool close, params float[] xy)
        {
            PointF[] pts = new PointF[xy.Length / 2];
            for (int i = 0; i < pts.Length; i++) pts[i] = P(r, xy[i * 2], xy[i * 2 + 1]);
            if (close) g.DrawPolygon(p, pts); else g.DrawLines(p, pts);
        }
        public static void Draw(Graphics g, string name, RectangleF r, Color c, float w)
        {
            if (string.IsNullOrEmpty(name)) return;
            SmoothingMode old = g.SmoothingMode;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (Pen p = new Pen(c, w))
            {
                p.StartCap = LineCap.Round; p.EndCap = LineCap.Round; p.LineJoin = LineJoin.Round;
                switch (name)
                {
                    case "plus": L(g, p, r, 12, 5, 12, 19); L(g, p, r, 5, 12, 19, 12); break;
                    case "folder": Poly(g, p, r, true, 3, 6.5f, 9.5f, 6.5f, 11.5f, 8.5f, 21, 8.5f, 21, 18.5f, 3, 18.5f); break;
                    case "film":
                        using (GraphicsPath gp = Gfx.Round(R(r, 3.5f, 5, 17, 14), 2.2f * r.Width / 24f)) g.DrawPath(p, gp);
                        L(g, p, r, 7.5f, 5, 7.5f, 19); L(g, p, r, 16.5f, 5, 16.5f, 19);
                        L(g, p, r, 3.5f, 12, 7.5f, 12); L(g, p, r, 16.5f, 12, 20.5f, 12); break;
                    case "play": Poly(g, p, r, true, 8, 5.5f, 18.5f, 12, 8, 18.5f); break;
                    case "pause": L(g, p, r, 9, 6, 9, 18); L(g, p, r, 15, 6, 15, 18); break;
                    case "stop": using (GraphicsPath gp = Gfx.Round(R(r, 6.5f, 6.5f, 11, 11), 2f * r.Width / 24f)) g.DrawPath(p, gp); break;
                    case "check": Poly(g, p, r, false, 5, 12.5f, 10, 17, 19, 7.5f); break;
                    case "close": L(g, p, r, 6.5f, 6.5f, 17.5f, 17.5f); L(g, p, r, 17.5f, 6.5f, 6.5f, 17.5f); break;
                    case "alert":
                        Poly(g, p, r, true, 12, 4, 21, 19.5f, 3, 19.5f);
                        L(g, p, r, 12, 10, 12, 14); g.DrawEllipse(p, R(r, 11.6f, 16.4f, 0.8f, 0.8f)); break;
                    case "info":
                        g.DrawEllipse(p, R(r, 3.5f, 3.5f, 17, 17));
                        L(g, p, r, 12, 11, 12, 16.5f); g.DrawEllipse(p, R(r, 11.6f, 7.6f, 0.8f, 0.8f)); break;
                    case "spark": Poly(g, p, r, true, 12, 3, 13.8f, 10.2f, 21, 12, 13.8f, 13.8f, 12, 21, 10.2f, 13.8f, 3, 12, 10.2f, 10.2f); break;
                    case "chev-down": Poly(g, p, r, false, 6, 9.5f, 12, 15.5f, 18, 9.5f); break;
                    case "chev-right": Poly(g, p, r, false, 9.5f, 6, 15.5f, 12, 9.5f, 18); break;
                    case "min": L(g, p, r, 6.5f, 12, 17.5f, 12); break;
                    case "max": g.DrawRectangle(p, R(r, 6.5f, 6.5f, 11, 11).X, R(r, 6.5f, 6.5f, 11, 11).Y, R(r, 6.5f, 6.5f, 11, 11).Width, R(r, 6.5f, 6.5f, 11, 11).Height); break;
                    case "restore":
                        RectangleF rr = R(r, 6.5f, 9, 8.5f, 8.5f);
                        g.DrawRectangle(p, rr.X, rr.Y, rr.Width, rr.Height);
                        Poly(g, p, r, false, 9, 9, 9, 6.5f, 17.5f, 6.5f, 17.5f, 15, 15, 15); break;
                    case "clock": g.DrawEllipse(p, R(r, 3.5f, 3.5f, 17, 17)); Poly(g, p, r, false, 12, 7.5f, 12, 12, 15.5f, 14); break;
                    case "list": L(g, p, r, 5, 7, 19, 7); L(g, p, r, 5, 12, 19, 12); L(g, p, r, 5, 17, 14, 17); break;
                    case "skip": Poly(g, p, r, true, 6, 6, 14, 12, 6, 18); L(g, p, r, 17, 6, 17, 18); break;
                    case "gear":
                        g.DrawEllipse(p, R(r, 9, 9, 6, 6));
                        for (int i = 0; i < 8; i++)
                        {
                            double a = i * Math.PI / 4;
                            L(g, p, r, (float)(12 + Math.Cos(a) * 6.2), (float)(12 + Math.Sin(a) * 6.2), (float)(12 + Math.Cos(a) * 8.6), (float)(12 + Math.Sin(a) * 8.6));
                        }
                        g.DrawEllipse(p, R(r, 6.2f, 6.2f, 11.6f, 11.6f)); break;
                    case "eye": g.DrawEllipse(p, R(r, 9.5f, 9.5f, 5, 5)); Poly(g, p, r, false, 2.5f, 12, 7, 7, 12, 5.5f, 17, 7, 21.5f, 12, 17, 17, 12, 18.5f, 7, 17, 2.5f, 12); break;
                    case "file": Poly(g, p, r, true, 6, 3.5f, 14, 3.5f, 18.5f, 8, 18.5f, 20.5f, 6, 20.5f); Poly(g, p, r, false, 14, 3.5f, 14, 8, 18.5f, 8); break;
                    case "arrow-up": L(g, p, r, 12, 19, 12, 5); Poly(g, p, r, false, 6.5f, 10.5f, 12, 5, 17.5f, 10.5f); break;
                    default: break;
                }
            }
            g.SmoothingMode = old;
        }
    }

    // ===================== Кнопка: 0 — головна (акцент), 1 — звичайна, 2 — тиха, 3 — «закрити» =====================
    public class Btn : Control
    {
        public int Kind = 1;
        public string Icon = "";
        public int Radius = 8;
        public bool AlignLeft;
        public float IconSize = 16f;
        private readonly Tween hv;
        private bool down;

        public Btn()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer |
                     ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor, true);
            SetStyle(ControlStyles.Selectable, false);
            Cursor = Cursors.Hand;
            Font = Th.UI(9.75f);
            Size = new Size(120, 36);
            hv = new Tween(this, 0.3);
        }
        public void FitWidth(int min)
        {
            int w = 0;
            if (Text.Length > 0) w = TextRenderer.MeasureText(Text, Font).Width;
            if (Icon.Length > 0) w += (int)IconSize + (Text.Length > 0 ? 8 : 0);
            Width = Math.Max(min, w + (Text.Length > 0 ? 32 : 20));
        }
        protected override void OnMouseEnter(EventArgs e) { hv.To(1); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hv.To(0); down = false; base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { down = true; Invalidate(); base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { down = false; Invalidate(); base.OnMouseUp(e); }
        protected override void OnEnabledChanged(EventArgs e) { if (!Enabled) hv.Set(0); Invalidate(); base.OnEnabledChanged(e); }
        protected override void OnTextChanged(EventArgs e) { Invalidate(); base.OnTextChanged(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            Color pb = Th.ParentBack(this);
            g.Clear(pb);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            double h = hv.V;
            Color fill, fg; Color line = Color.Empty;
            if (Kind == 0)
            {
                fill = Enabled ? Th.Mix(Th.Accent, Th.AccentHi, h) : Th.Raised;
                fg = Enabled ? Th.OnAccent : Th.Faint;
            }
            else if (Kind == 1)
            {
                fill = Enabled ? Th.Mix(Th.Raised, Th.Hover, h) : Th.Mix(pb, Th.Raised, 0.5);
                line = Enabled ? Th.Mix(Th.Border, Th.BorderHi, h) : Th.Border;
                fg = Enabled ? Th.Fg : Th.Faint;
            }
            else if (Kind == 3)
            {
                fill = Th.Mix(pb, Th.CloseRed, h);
                fg = Th.Mix(Th.Sub, Color.White, h);
            }
            else
            {
                fill = Th.Mix(pb, Th.Hover, h * 0.85);
                fg = Enabled ? Th.Mix(Th.Sub, Th.Fg, h) : Th.Faint;
            }
            if (down && Enabled) fill = Th.Mix(fill, Color.Black, 0.12);
            RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            if (fill.ToArgb() != pb.ToArgb()) Gfx.Fill(g, r, Radius, fill);
            if (!line.IsEmpty) Gfx.Stroke(g, r, Radius, line, 1f);

            Size ts = Size.Empty;
            TextFormatFlags tf = TextFormatFlags.SingleLine | TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix;
            if (Text.Length > 0) ts = TextRenderer.MeasureText(g, Text, Font, new Size(int.MaxValue, Height), tf);
            int iw = Icon.Length > 0 ? (int)IconSize : 0;
            int gap = (iw > 0 && ts.Width > 0) ? 8 : 0;
            int total = iw + gap + ts.Width;
            int x = AlignLeft ? 12 : (Width - total) / 2;
            if (iw > 0) Icons.Draw(g, Icon, new RectangleF(x, (Height - IconSize) / 2f, IconSize, IconSize), fg, 1.5f);
            if (ts.Width > 0)
            {
                Rectangle tr = new Rectangle(x + iw + gap, 0, Math.Min(ts.Width + 2, Width - (x + iw + gap) - 4), Height);
                Th.Text(g, Text, Font, tr, fg, TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding);
            }
        }
    }

    // ===================== Сегментований перемикач =====================
    public class Seg : Control
    {
        private string[] items = new string[0];
        private int sel, hov = -1;
        private readonly Tween pos;
        public event EventHandler Changed;
        public Seg()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Font = Th.UI(9f);
            Height = 32;
            Cursor = Cursors.Hand;
            pos = new Tween(this, 0.3);
        }
        public void SetItems(string[] it) { items = it == null ? new string[0] : it; Invalidate(); }
        public int Count { get { return items.Length; } }
        public int SelectedIndex
        {
            get { return sel; }
            set { if (value < 0 || value >= items.Length) return; sel = value; pos.To(value); Invalidate(); }
        }
        public void SetNow(int i) { if (i < 0 || i >= items.Length) return; sel = i; pos.Set(i); }
        private float CellW { get { return items.Length == 0 ? 1 : (Width - 6f) / items.Length; } }
        private int At(int x) { int i = (int)((x - 3) / CellW); return Math.Max(0, Math.Min(items.Length - 1, i)); }
        protected override void OnMouseMove(MouseEventArgs e) { int i = At(e.X); if (i != hov) { hov = i; Invalidate(); } base.OnMouseMove(e); }
        protected override void OnMouseLeave(EventArgs e) { hov = -1; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (!Enabled || items.Length == 0 || e.Button != MouseButtons.Left) return;
            int i = At(e.X);
            if (i != sel) { SelectedIndex = i; if (Changed != null) Changed(this, EventArgs.Empty); }
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Th.ParentBack(this));
            g.SmoothingMode = SmoothingMode.AntiAlias;
            RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            Gfx.Fill(g, r, 8, Th.Inset);
            Gfx.Stroke(g, r, 8, Th.Border, 1f);
            if (items.Length == 0) return;
            float w = CellW;
            RectangleF pill = new RectangleF(3 + (float)pos.V * w, 3, w, Height - 7);
            Gfx.Fill(g, pill, 6, Enabled ? Th.Hover : Th.Raised);
            for (int i = 0; i < items.Length; i++)
            {
                Color c = !Enabled ? Th.Faint : (i == sel ? Th.Fg : (i == hov ? Th.Mix(Th.Sub, Th.Fg, 0.5) : Th.Sub));
                Rectangle tr = new Rectangle((int)(3 + i * w) + 4, 0, (int)w - 8, Height);
                Th.Text(g, items[i], Font, tr, c, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis);
            }
        }
    }

    // ===================== Повзунок =====================
    public class Slider : Control
    {
        private int min = 18, max = 28, val = 23;
        public bool Inverted = true;
        private bool drag, hover;
        public event EventHandler ValueChanged;
        public Slider()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer |
                     ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
            Height = 26; Cursor = Cursors.Hand; TabStop = true;
        }
        public int Minimum { get { return min; } set { min = value; Invalidate(); } }
        public int Maximum { get { return max; } set { max = value; Invalidate(); } }
        public int Value
        {
            get { return val; }
            set
            {
                int v = Math.Max(min, Math.Min(max, value));
                if (v == val) return;
                val = v; Invalidate();
                if (ValueChanged != null) ValueChanged(this, EventArgs.Empty);
            }
        }
        public void SetNow(int v) { val = Math.Max(min, Math.Min(max, v)); Invalidate(); }
        private double Frac { get { double f = max == min ? 0 : (double)(val - min) / (max - min); return Inverted ? 1 - f : f; } }
        private void FromX(int x)
        {
            double f = (x - 8.0) / Math.Max(1, Width - 16);
            f = Math.Max(0, Math.Min(1, f));
            if (Inverted) f = 1 - f;
            Value = min + (int)Math.Round(f * (max - min));
        }
        protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); if (!Enabled) return; Focus(); drag = true; FromX(e.X); }
        protected override void OnMouseMove(MouseEventArgs e) { base.OnMouseMove(e); if (drag) FromX(e.X); }
        protected override void OnMouseUp(MouseEventArgs e) { base.OnMouseUp(e); drag = false; }
        protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
        protected override bool IsInputKey(Keys k) { return k == Keys.Left || k == Keys.Right || base.IsInputKey(k); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Right) Value = val + (Inverted ? -1 : 1);
            else if (e.KeyCode == Keys.Left) Value = val + (Inverted ? 1 : -1);
            base.OnKeyDown(e);
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Th.ParentBack(this));
            g.SmoothingMode = SmoothingMode.AntiAlias;
            float x0 = 8, x1 = Width - 8, cy = Height / 2f;
            Gfx.Fill(g, new RectangleF(x0, cy - 2, x1 - x0, 4), 2, Th.Border);
            float cx = x0 + (x1 - x0) * (float)Frac;
            if (cx - x0 > 1) Gfx.Fill(g, new RectangleF(x0, cy - 2, cx - x0, 4), 2, Enabled ? Th.Accent : Th.Faint);
            float kr = (hover || drag) ? 8f : 7f;
            using (SolidBrush b = new SolidBrush(Enabled ? Th.Fg : Th.Sub)) g.FillEllipse(b, cx - kr, cy - kr, kr * 2, kr * 2);
            if (Focused)
                using (Pen p = new Pen(Th.Mix(Th.Accent, Th.Panel, 0.4), 1f)) g.DrawEllipse(p, cx - kr - 2, cy - kr - 2, kr * 2 + 4, kr * 2 + 4);
        }
    }

    // ===================== Перемикач увімк/вимк =====================
    public class Toggle : Control
    {
        private bool on;
        private readonly Tween t;
        public event EventHandler Changed;
        public Toggle()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Size = new Size(40, 22); Cursor = Cursors.Hand;
            t = new Tween(this, 0.3);
        }
        public bool Checked { get { return on; } set { on = value; t.To(on ? 1 : 0); } }
        public void SetNow(bool v) { on = v; t.Set(v ? 1 : 0); }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (!Enabled || e.Button != MouseButtons.Left) return;
            Checked = !on;
            if (Changed != null) Changed(this, EventArgs.Empty);
        }
        protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Th.ParentBack(this));
            g.SmoothingMode = SmoothingMode.AntiAlias;
            RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            Color track = Enabled ? Th.Mix(Th.BorderHi, Th.Accent, t.V) : Th.Border;
            Gfx.Fill(g, r, r.Height / 2, track);
            float d = Height - 7;
            float x = 3.5f + (float)t.V * (Width - 7 - d);
            using (SolidBrush b = new SolidBrush(Enabled ? Th.Fg : Th.Sub)) g.FillEllipse(b, x, 3.5f, d, d);
        }
    }

    // ===================== Тонка смужка прогресу з плавним заповненням =====================
    public class Bar : Control
    {
        private readonly Tween t;
        public Color Track = Color.Empty;
        public Bar()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Height = 3;
            t = new Tween(this, 0.15);
        }
        public double Value
        {
            get { return t.T; }
            set { double v = Math.Max(0, Math.Min(1, value)); if (v < t.V - 0.15) t.Set(v); else t.To(v); }
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Th.ParentBack(this));
            g.SmoothingMode = SmoothingMode.AntiAlias;
            float rad = Height / 2f;
            Color tr = Track.IsEmpty ? Th.Border : Track;
            Gfx.Fill(g, new RectangleF(0, 0, Width, Height), rad, tr);
            float w = (float)(Width * t.V);
            if (w >= 1) Gfx.Fill(g, new RectangleF(0, 0, Math.Max(w, Height), Height), rad, Th.Accent);
        }
    }

    // ===================== Панель із закругленням і тонкою межею =====================
    public class RoundPanel : Panel
    {
        private Color fill = Th.Panel, line = Th.Border;
        public int Radius = 12;
        public RoundPanel()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            BackColor = fill;
        }
        public Color Fill { get { return fill; } set { fill = value; BackColor = value; Invalidate(); } }
        public Color Line { get { return line; } set { line = value; Invalidate(); } }
        protected override void OnPaintBackground(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Parent != null ? Parent.BackColor : Th.Bg);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            Gfx.Fill(g, r, Radius, fill);
            if (!line.IsEmpty) Gfx.Stroke(g, r, Radius, line, 1f);
        }
    }

    // Панель, біля країв якої вікно можна тягнути/змінювати розмір (для вікна без рамки)
    public class EdgePanel : Panel
    {
        public bool Caption;           // порожні місця працюють як заголовок вікна (перетягування)
        public bool TopLine, BottomLine;
        public EdgePanel()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            if (TopLine || BottomLine)
                using (Pen p = new Pen(Th.Border, 1f))
                {
                    if (TopLine) e.Graphics.DrawLine(p, 0, 0, Width, 0);
                    if (BottomLine) e.Graphics.DrawLine(p, 0, Height - 1, Width, Height - 1);
                }
        }
        protected override void WndProc(ref Message m)
        {
            if (m.Msg == 0x84)
            {
                Form f = FindForm();
                if (f != null && f.FormBorderStyle == FormBorderStyle.None && f.WindowState == FormWindowState.Normal)
                {
                    long lp = m.LParam.ToInt64();
                    Point sp = new Point((short)(lp & 0xFFFF), (short)((lp >> 16) & 0xFFFF));
                    Point fp = f.PointToClient(sp);
                    const int b = 6;
                    if (fp.X < b || fp.Y < b || fp.X >= f.ClientSize.Width - b || fp.Y >= f.ClientSize.Height - b) { m.Result = (IntPtr)(-1); return; }
                }
                if (Caption) { m.Result = (IntPtr)(-1); return; }
            }
            base.WndProc(ref m);
        }
    }

    // ===================== Вікно без системної рамки (тінь, перетягування, зміна розміру) =====================
    public class ChromeForm : Form
    {
        public int CaptionHeight = 56;
        public ChromeForm()
        {
            FormBorderStyle = FormBorderStyle.None;
            BackColor = Th.Bg;
            DoubleBuffered = true;
            SetStyle(ControlStyles.ResizeRedraw, true);
        }
        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                cp.Style |= 0x00020000 | 0x00010000 | 0x00080000;   // згорнути, розгорнути, системне меню (для панелі задач)
                cp.ClassStyle |= 0x00020000;                         // тінь
                return cp;
            }
        }
        private void FixMax()
        {
            try
            {
                Screen s = Screen.FromHandle(Handle);
                Rectangle wa = s.WorkingArea;
                MaximizedBounds = new Rectangle(wa.X - s.Bounds.X, wa.Y - s.Bounds.Y, wa.Width, wa.Height);
            }
            catch { }
        }
        protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); FixMax(); }
        protected override void OnLocationChanged(EventArgs e) { base.OnLocationChanged(e); FixMax(); }
        public void ToggleMax() { WindowState = WindowState == FormWindowState.Maximized ? FormWindowState.Normal : FormWindowState.Maximized; }
        protected override void WndProc(ref Message m)
        {
            if (m.Msg == 0x84)
            {
                base.WndProc(ref m);
                long lp = m.LParam.ToInt64();
                Point p = PointToClient(new Point((short)(lp & 0xFFFF), (short)((lp >> 16) & 0xFFFF)));
                if (WindowState == FormWindowState.Normal)
                {
                    const int b = 6;
                    bool l = p.X < b, r = p.X >= ClientSize.Width - b, t = p.Y < b, bo = p.Y >= ClientSize.Height - b;
                    if (t && l) { m.Result = (IntPtr)13; return; }
                    if (t && r) { m.Result = (IntPtr)14; return; }
                    if (bo && l) { m.Result = (IntPtr)16; return; }
                    if (bo && r) { m.Result = (IntPtr)17; return; }
                    if (l) { m.Result = (IntPtr)10; return; }
                    if (r) { m.Result = (IntPtr)11; return; }
                    if (t) { m.Result = (IntPtr)12; return; }
                    if (bo) { m.Result = (IntPtr)15; return; }
                }
                if (p.Y < CaptionHeight) { m.Result = (IntPtr)2; return; }
                return;
            }
            if (m.Msg == 0xA3) { ToggleMax(); m.Result = IntPtr.Zero; return; }   // подвійний клік по заголовку
            base.WndProc(ref m);
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            if (WindowState == FormWindowState.Normal)
                using (Pen p = new Pen(Th.Border, 1f)) e.Graphics.DrawRectangle(p, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
        }
    }

    // Шапка вікна: логотип, назва, підзаголовок (порожні місця тягнуть вікно)
    public class HeaderBar : EdgePanel
    {
        public string Title = "", SubTitle = "";
        public Image Logo;
        public HeaderBar() { Caption = true; BackColor = Th.Bg; Height = 56; }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(BackColor);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            int x = 24;
            if (Logo != null) { g.DrawImage(Logo, new Rectangle(x, (Height - 24) / 2, 24, 24)); x += 36; }
            Size ts = TextRenderer.MeasureText(Title, Th.Light(14f));
            Th.Text(g, Title, Th.Light(14f), new Rectangle(x, 0, ts.Width + 4, Height), Th.Fg, TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
            Th.Text(g, SubTitle, Th.UI(9f), new Rectangle(x + ts.Width + 8, 2, 400, Height), Th.Faint, TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
        }
    }

    // ===================== Поле для перетягування =====================
    public class DropZone : Control
    {
        private bool compact, hot, hover;
        private readonly Tween hv;
        public string Title { get { return L.T("drop.title"); } }
        public string Hint { get { return L.T("drop.hint"); } }
        public string Formats = "MOV · MP4 · MKV · AVI · MTS · M2TS · 3GP · WEBM · TS";
        public string CompactText { get { return L.T("drop.compact"); } }
        public DropZone()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer |
                     ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor, true);
            Cursor = Cursors.Hand;
            BackColor = Th.Panel;
            hv = new Tween(this, 0.3);
        }
        public bool Compact { get { return compact; } set { compact = value; Invalidate(true); } }
        public bool Hot { get { return hot; } set { hot = value; Upd(); } }
        private void Upd() { hv.To(hot ? 1 : (hover ? 0.5 : 0)); }
        public Color CurrentFill { get { return hot ? Th.Mix(Th.Panel, Th.Accent, 0.07 * hv.V) : Th.Mix(Th.Panel, Th.Raised, hv.V * 0.7); } }
        public int ButtonsTop { get { return compact ? (Height - 32) / 2 : Math.Max(8, (Height - 196) / 2) + 158; } }
        protected override void OnMouseEnter(EventArgs e) { hover = true; Upd(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e)
        {
            Point p = PointToClient(Cursor.Position);
            hover = ClientRectangle.Contains(p);
            Upd(); base.OnMouseLeave(e);
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Parent != null ? Parent.BackColor : Th.Bg);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            Gfx.Fill(g, r, 12, CurrentFill);
            Color bc = hot ? Th.Mix(Th.BorderHi, Th.Accent, hv.V) : Th.Mix(Th.BorderHi, Th.Faint, hv.V);
            using (GraphicsPath p = Gfx.Round(r, 12))
            using (Pen pen = new Pen(bc, 1f))
            {
                pen.DashPattern = new float[] { 4f, 3f };
                g.DrawPath(pen, p);
            }
            Color ic = hot ? Th.Accent : Th.Mix(Th.Sub, Th.Fg, hv.V);
            if (!compact)
            {
                int top = Math.Max(8, (Height - 196) / 2);
                RectangleF c = new RectangleF(Width / 2f - 28, top, 56, 56);
                using (SolidBrush b = new SolidBrush(Th.Mix(CurrentFill, Th.Hover, 0.6))) g.FillEllipse(b, c);
                using (Pen p = new Pen(Th.Mix(Th.Border, hot ? Th.Accent : Th.BorderHi, hv.V), 1f)) g.DrawEllipse(p, c);
                Icons.Draw(g, "plus", new RectangleF(Width / 2f - 12, top + 16, 24, 24), ic, 1.5f);
                Th.Text(g, Title, Th.Light(15f), new Rectangle(0, top + 70, Width, 32), Th.Fg, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
                Th.Text(g, Hint, Th.UI(9.75f), new Rectangle(0, top + 104, Width, 20), Th.Sub, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
                Th.Text(g, Formats, Th.UI(8.25f), new Rectangle(0, top + 126, Width, 18), Th.Faint, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
            }
            else
            {
                Icons.Draw(g, "plus", new RectangleF(20, Height / 2f - 8, 16, 16), ic, 1.5f);
                Th.Text(g, CompactText, Th.UI(9.75f), new Rectangle(48, 0, Width - 48 - 140, Height), hot ? Th.Fg : Th.Sub,
                    TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis);
            }
        }
    }

    // ===================== Черга файлів (картки з мініатюрами) =====================
    public class FRow
    {
        public string Name = "", Meta = "", Status = "", Right = "";
        public int Kind;            // 0 очікує, 1 конвертується, 2 готово, 3 помилка, 4 пропущено/зупинено, 5 аналізується
        public double Progress, Shown;
        public bool Removable = true;
        public ProbeResult Probe;
        public object Tag;
    }

    public class FileList : Control
    {
        public List<FRow> Rows = new List<FRow>();
        public int RowH = 64, Gap = 8;
        public string EmptyText = "";
        private int scroll, hoverIdx = -1, sel = -1;
        private bool hoverX;
        private readonly System.Windows.Forms.Timer anim;
        public event EventHandler SelectionChanged;
        public event EventHandler RemoveRequested;
        public event MouseEventHandler RowRightClick;
        public event EventHandler RowDoubleClick;
        public FRow ActionRow;

        public FileList()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer |
                     ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
            TabStop = true;
            BackColor = Th.Bg;
            anim = new System.Windows.Forms.Timer();
            anim.Interval = 30;
            anim.Tick += new EventHandler(OnAnim);
        }
        public int Selected
        {
            get { return sel; }
            set { sel = (value >= -1 && value < Rows.Count) ? value : -1; EnsureVisible(sel); Invalidate(); if (SelectionChanged != null) SelectionChanged(this, EventArgs.Empty); }
        }
        public FRow SelectedRow { get { return (sel >= 0 && sel < Rows.Count) ? Rows[sel] : null; } }
        private int Step { get { return RowH + Gap; } }
        private int MaxScroll { get { return Math.Max(0, Rows.Count * Step - Gap - Height); } }
        public void Changed()
        {
            if (sel >= Rows.Count) sel = Rows.Count - 1;
            scroll = Math.Max(0, Math.Min(scroll, MaxScroll));
            bool need = false;
            foreach (FRow r in Rows) if (Math.Abs(r.Progress - r.Shown) > 0.001) { need = true; break; }
            if (need && Th.Animations) anim.Start();
            else foreach (FRow r in Rows) r.Shown = r.Progress;
            Invalidate();
        }
        public void EnsureVisible(int i)
        {
            if (i < 0) return;
            int y = i * Step;
            if (y < scroll) scroll = y;
            else if (y + RowH > scroll + Height) scroll = y + RowH - Height;
            scroll = Math.Max(0, Math.Min(scroll, MaxScroll));
        }
        private void OnAnim(object s, EventArgs e)
        {
            bool any = false;
            foreach (FRow r in Rows)
            {
                double d = r.Progress - r.Shown;
                if (Math.Abs(d) < 0.002) r.Shown = r.Progress;
                else { r.Shown += d * 0.2; any = true; }
            }
            if (!any) anim.Stop();
            Invalidate();
        }
        private int IndexAt(Point p)
        {
            int i = (p.Y + scroll) / Step;
            if (i < 0 || i >= Rows.Count) return -1;
            if ((p.Y + scroll) - i * Step > RowH) return -1;
            return i;
        }
        private Rectangle XRect(int i) { int y = i * Step - scroll; return new Rectangle(Width - 12 - 40, y + (RowH - 28) / 2, 28, 28); }
        protected override void OnMouseWheel(MouseEventArgs e)
        {
            scroll = Math.Max(0, Math.Min(MaxScroll, scroll - e.Delta / 120 * (RowH / 2 + Gap)));
            Invalidate(); base.OnMouseWheel(e);
        }
        protected override void OnMouseMove(MouseEventArgs e)
        {
            int i = IndexAt(e.Location);
            bool hx = i >= 0 && Rows[i].Removable && Rows[i].Kind != 1 && XRect(i).Contains(e.Location);
            if (i != hoverIdx || hx != hoverX) { hoverIdx = i; hoverX = hx; Invalidate(); }
            base.OnMouseMove(e);
        }
        protected override void OnMouseLeave(EventArgs e) { hoverIdx = -1; hoverX = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            Focus();
            int i = IndexAt(e.Location);
            if (i >= 0 && e.Button == MouseButtons.Left && Rows[i].Removable && Rows[i].Kind != 1 && XRect(i).Contains(e.Location))
            {
                ActionRow = Rows[i];
                if (RemoveRequested != null) RemoveRequested(this, EventArgs.Empty);
                base.OnMouseDown(e); return;
            }
            if (i >= 0 && i != sel) Selected = i;
            if (i >= 0 && e.Button == MouseButtons.Right && RowRightClick != null) { ActionRow = Rows[i]; RowRightClick(this, e); }
            base.OnMouseDown(e);
        }
        protected override void OnDoubleClick(EventArgs e)
        {
            base.OnDoubleClick(e);
            if (SelectedRow != null && RowDoubleClick != null) { ActionRow = SelectedRow; RowDoubleClick(this, e); }
        }
        protected override bool IsInputKey(Keys k) { return k == Keys.Up || k == Keys.Down || base.IsInputKey(k); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Delete && SelectedRow != null && RemoveRequested != null) { ActionRow = SelectedRow; RemoveRequested(this, EventArgs.Empty); e.Handled = true; }
            else if (e.KeyCode == Keys.Down && sel < Rows.Count - 1) Selected = sel + 1;
            else if (e.KeyCode == Keys.Up && sel > 0) Selected = sel - 1;
            base.OnKeyDown(e);
        }
        protected override void OnResize(EventArgs e) { base.OnResize(e); scroll = Math.Max(0, Math.Min(scroll, MaxScroll)); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(BackColor);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            if (Rows.Count == 0)
            {
                Th.Text(g, EmptyText, Th.UI(9.75f), ClientRectangle, Th.Faint, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.WordBreak);
                return;
            }
            int W = Width - 12;
            int first = Math.Max(0, scroll / Step);
            for (int i = first; i < Rows.Count; i++)
            {
                int y = i * Step - scroll;
                if (y > Height) break;
                FRow r = Rows[i];
                bool isSel = i == sel, isHov = i == hoverIdx;
                RectangleF rc = new RectangleF(0.5f, y + 0.5f, W - 1, RowH - 1);
                Gfx.Fill(g, rc, 10, isSel ? Th.Raised : (isHov ? Th.Mix(Th.Panel, Th.Raised, 0.5) : Th.Panel));
                Gfx.Stroke(g, rc, 10, isSel ? Th.BorderHi : Th.Border, 1f);

                // мініатюра або значок
                RectangleF tile = new RectangleF(12, y + (RowH - 40) / 2f, 56, 40);
                Image th = r.Probe != null ? r.Probe.Thumb : null;
                if (th != null)
                {
                    using (GraphicsPath gp = Gfx.Round(tile, 6))
                    {
                        Region old = g.Clip;
                        g.SetClip(gp, CombineMode.Intersect);
                        float ar = (float)th.Width / Math.Max(1, th.Height), tr = tile.Width / tile.Height;
                        RectangleF dst = tile;
                        if (ar > tr) { float w = tile.Height * ar; dst = new RectangleF(tile.X - (w - tile.Width) / 2, tile.Y, w, tile.Height); }
                        else { float h = tile.Width / ar; dst = new RectangleF(tile.X, tile.Y - (h - tile.Height) / 2, tile.Width, h); }
                        g.DrawImage(th, dst);
                        g.Clip = old;
                    }
                    if (r.Kind == 2 || r.Kind == 3)
                    {
                        RectangleF badge = new RectangleF(tile.Right - 16, tile.Bottom - 16, 18, 18);
                        using (SolidBrush b = new SolidBrush(Th.Panel)) g.FillEllipse(b, badge);
                        Icons.Draw(g, r.Kind == 2 ? "check" : "alert", new RectangleF(badge.X + 2, badge.Y + 2, 14, 14), r.Kind == 2 ? Th.Ok : Th.Err, 1.6f);
                    }
                }
                else
                {
                    Gfx.Fill(g, tile, 6, Th.Inset);
                    string ic = "film"; Color icc = Th.Sub;
                    if (r.Kind == 1) icc = Th.Accent;
                    else if (r.Kind == 2) { ic = "check"; icc = Th.Ok; }
                    else if (r.Kind == 3) { ic = "alert"; icc = Th.Err; }
                    else if (r.Kind == 4) { ic = "skip"; icc = Th.Faint; }
                    Icons.Draw(g, ic, new RectangleF(tile.X + 18, tile.Y + 10, 20, 20), icc, 1.4f);
                }

                bool showX = isHov && r.Removable && r.Kind != 1;
                int tx = 84;
                int rightW = Math.Min(230, Math.Max(120, (W - tx) / 3));
                int rx = W - 16 - (showX ? 40 : 0);
                int nameW = Math.Max(40, rx - rightW - tx - 12);
                Th.Text(g, r.Name, Th.UI(10f), new Rectangle(tx, y + 11, nameW, 22), Th.Fg, TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.VerticalCenter);
                Th.Text(g, r.Meta, Th.UI(8.75f), new Rectangle(tx, y + 34, nameW, 18), Th.Sub, TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.VerticalCenter);
                Color sc = Th.Sub;
                if (r.Kind == 1) sc = Th.Fg; else if (r.Kind == 2) sc = Th.Ok; else if (r.Kind == 3) sc = Th.Err; else if (r.Kind == 4) sc = Th.Faint;
                Th.Text(g, r.Status, Th.UI(9f), new Rectangle(rx - rightW, y + 11, rightW, 22), sc, TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.Right | TextFormatFlags.VerticalCenter);
                Th.Text(g, r.Right, Th.UI(8.75f), new Rectangle(rx - rightW, y + 34, rightW, 18), Th.Faint, TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.Right | TextFormatFlags.VerticalCenter);
                if (r.Kind == 1)
                {
                    float bw = W - tx - 16;
                    Gfx.Fill(g, new RectangleF(tx, y + RowH - 8, bw, 3), 1.5f, Th.Border);
                    float fw = (float)(bw * Math.Max(0, Math.Min(1, r.Shown)));
                    if (fw >= 1) Gfx.Fill(g, new RectangleF(tx, y + RowH - 8, Math.Max(3, fw), 3), 1.5f, Th.Accent);
                }
                if (showX)
                {
                    Rectangle xr = XRect(i);
                    if (hoverX) Gfx.Fill(g, new RectangleF(xr.X, xr.Y, xr.Width, xr.Height), 6, Th.Hover);
                    Icons.Draw(g, "close", new RectangleF(xr.X + 6, xr.Y + 6, 16, 16), hoverX ? Th.Fg : Th.Sub, 1.5f);
                }
            }
            if (MaxScroll > 0)
            {
                float content = Rows.Count * Step - Gap;
                float th2 = Math.Max(28, Height * Height / content);
                float ty = (Height - th2) * scroll / MaxScroll;
                Gfx.Fill(g, new RectangleF(Width - 5, ty, 4, th2), 2, Th.BorderHi);
            }
        }
    }

    // ===================== Картка «Про файл» =====================
    public class InfoView : Control
    {
        public string Title = "";
        public string[] Keys = new string[0];
        public string[] Vals = new string[0];
        public string Note = "";
        public bool NoteAccent = true;
        private const int RowH = 24, KeyW = 104;
        public InfoView()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        }
        private int NoteH()
        {
            if (string.IsNullOrEmpty(Note)) return 0;
            Size s = TextRenderer.MeasureText(Note, Th.UI(9f), new Size(Math.Max(40, Width - 24 - 24), 2000), TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix);
            return s.Height + 22;
        }
        public int Measure()
        {
            int h = 30 + Keys.Length * RowH;
            int nh = NoteH();
            if (nh > 0) h += 10 + nh;
            return h;
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Th.ParentBack(this));
            g.SmoothingMode = SmoothingMode.AntiAlias;
            Th.Text(g, Title, Th.UI(10.5f), new Rectangle(0, 0, Width, 24), Th.Fg, TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.VerticalCenter);
            int y = 30;
            for (int i = 0; i < Keys.Length; i++)
            {
                Th.Text(g, Keys[i], Th.UI(9f), new Rectangle(0, y, KeyW, RowH), Th.Sub, TextFormatFlags.SingleLine | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
                string v = i < Vals.Length ? Vals[i] : "";
                Th.Text(g, v, Th.UI(9f), new Rectangle(KeyW, y, Width - KeyW, RowH), Th.Fg, TextFormatFlags.SingleLine | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
                y += RowH;
            }
            int nh = NoteH();
            if (nh > 0)
            {
                y += 10;
                RectangleF box = new RectangleF(0.5f, y + 0.5f, Width - 1.5f, nh - 1);
                Gfx.Fill(g, box, 8, NoteAccent ? Th.Mix(Th.Panel, Th.Accent, 0.07) : Th.Raised);
                Gfx.Stroke(g, box, 8, NoteAccent ? Th.Mix(Th.Border, Th.Accent, 0.30) : Th.Border, 1f);
                Icons.Draw(g, NoteAccent ? "spark" : "info", new RectangleF(12, y + 12, 15, 15), NoteAccent ? Th.Accent : Th.Sub, 1.4f);
                Th.Text(g, Note, Th.UI(9f), new Rectangle(36, y + 11, Width - 36 - 12, nh - 18), Th.Fg, TextFormatFlags.WordBreak);
            }
        }
    }

    // ===================== Акуратне діалогове вікно =====================
    public class Dlg : Form
    {
        private int result = -1, cancelIdx, primaryIdx;
        private readonly string icon, title, text;
        private readonly string[] keys, vals;
        private readonly int textX, textW, textH;
        private const int Pad = 24, W = 480;

        public static int Ask(IWin32Window owner, string icon, string title, string text, string[] buttons, int primary, int cancel)
        {
            return Stats(owner, icon, title, text, null, null, buttons, primary, cancel);
        }
        public static void Info(IWin32Window owner, string icon, string title, string text)
        {
            Stats(owner, icon, title, text, null, null, new string[] { L.T("btn.ok") }, 0, 0);
        }
        public static int Stats(IWin32Window owner, string icon, string title, string text, string[] keys, string[] vals, string[] buttons, int primary, int cancel)
        {
            using (Dlg d = new Dlg(icon, title, text, keys, vals, buttons, primary, cancel))
            {
                Form of = owner as Form;
                if (of != null && of.Visible && of.WindowState != FormWindowState.Minimized) { d.StartPosition = FormStartPosition.CenterParent; d.ShowDialog(owner); }
                else { d.StartPosition = FormStartPosition.CenterScreen; d.ShowDialog(); }
                return d.result < 0 ? cancel : d.result;
            }
        }
        private Dlg(string icon, string title, string text, string[] keys, string[] vals, string[] buttons, int primary, int cancel)
        {
            this.icon = icon ?? ""; this.title = title ?? ""; this.text = text ?? "";
            this.keys = keys ?? new string[0]; this.vals = vals ?? new string[0];
            primaryIdx = primary; cancelIdx = cancel;
            FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; KeyPreview = true;
            BackColor = Th.Panel; Font = Th.UI(9.75f); DoubleBuffered = true; Text = this.title;
            textX = Pad + (this.icon.Length > 0 ? 44 : 0);
            textW = W - textX - Pad;
            textH = this.text.Length == 0 ? 0 : TextRenderer.MeasureText(this.text, Th.UI(9.75f), new Size(textW, 4000), TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix | TextFormatFlags.TextBoxControl).Height;
            int h = Pad + 34 + textH + (this.keys.Length > 0 ? 14 + this.keys.Length * 26 : 0) + 28 + 36 + Pad;
            ClientSize = new Size(W, h);
            if (buttons == null || buttons.Length == 0) buttons = new string[] { "OK" };
            int x = W - Pad;
            for (int i = buttons.Length - 1; i >= 0; i--)
            {
                Btn b = new Btn();
                b.Kind = i == primary ? 0 : 1;
                b.Text = buttons[i];
                b.Height = 36;
                b.FitWidth(100);
                x -= b.Width;
                b.Location = new Point(x, h - Pad - 36);
                x -= 8;
                b.Tag = i;
                b.Click += new EventHandler(OnBtn);
                Controls.Add(b);
            }
        }
        private void OnBtn(object s, EventArgs e) { result = (int)((Control)s).Tag; Close(); }
        protected override CreateParams CreateParams { get { CreateParams cp = base.CreateParams; cp.ClassStyle |= 0x00020000; return cp; } }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Escape) { result = cancelIdx; Close(); }
            else if (e.KeyCode == Keys.Enter) { result = primaryIdx; Close(); }
            base.OnKeyDown(e);
        }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button == MouseButtons.Left) { Native.ReleaseCapture(); Native.SendMessage(Handle, 0xA1, (IntPtr)2, IntPtr.Zero); }
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (Pen p = new Pen(Th.BorderHi, 1f)) g.DrawRectangle(p, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
            if (icon.Length > 0)
            {
                Color ic = icon == "alert" ? Th.Err : (icon == "check" ? Th.Ok : Th.Accent);
                RectangleF c = new RectangleF(Pad, Pad, 32, 32);
                using (SolidBrush b = new SolidBrush(Th.Mix(Th.Panel, ic, 0.12))) g.FillEllipse(b, c);
                Icons.Draw(g, icon, new RectangleF(Pad + 6, Pad + 6, 20, 20), ic, 1.5f);
            }
            Th.Text(g, title, Th.Light(14f), new Rectangle(textX, Pad - 2, textW, 30), Th.Fg, TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.VerticalCenter);
            int y = Pad + 34;
            if (textH > 0) Th.Text(g, text, Th.UI(9.75f), new Rectangle(textX, y, textW, textH + 4), Th.Mix(Th.Sub, Th.Fg, 0.35), TextFormatFlags.WordBreak | TextFormatFlags.TextBoxControl);
            y += textH;
            if (keys.Length > 0)
            {
                y += 14;
                for (int i = 0; i < keys.Length; i++)
                {
                    Th.Text(g, keys[i], Th.UI(9.5f), new Rectangle(textX, y, 150, 26), Th.Sub, TextFormatFlags.SingleLine | TextFormatFlags.VerticalCenter);
                    Th.Text(g, i < vals.Length ? vals[i] : "", Th.UI(9.5f), new Rectangle(textX + 150, y, textW - 150, 26), Th.Fg, TextFormatFlags.SingleLine | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
                    if (i < keys.Length - 1) using (Pen p = new Pen(Th.Border, 1f)) g.DrawLine(p, textX, y + 26, textX + textW, y + 26);
                    y += 26;
                }
            }
        }
    }

    // ===================== Привітання при першому запуску =====================
    public class Welcome : Form
    {
        private readonly string[] heads, texts, icons;
        private const int W = 560, Pad = 32;
        public Welcome(string[] icons, string[] heads, string[] texts)
        {
            this.icons = icons; this.heads = heads; this.texts = texts;
            FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; KeyPreview = true;
            BackColor = Th.Panel; DoubleBuffered = true; StartPosition = FormStartPosition.CenterParent;
            int h = Pad + 40 + 30 + heads.Length * 74 + 24 + 36 + Pad;
            ClientSize = new Size(W, h);
            Btn skip = new Btn(); skip.Kind = 2; skip.Text = L.T("welcome.skip"); skip.FitWidth(100);
            Btn go = new Btn(); go.Kind = 0; go.Text = L.T("welcome.go"); go.FitWidth(120);
            go.Location = new Point(W - Pad - go.Width, h - Pad - 36);
            skip.Location = new Point(go.Left - 8 - skip.Width, h - Pad - 36);
            skip.Click += new EventHandler(OnClose); go.Click += new EventHandler(OnClose);
            Controls.Add(skip); Controls.Add(go);
        }
        private void OnClose(object s, EventArgs e) { Close(); }
        protected override CreateParams CreateParams { get { CreateParams cp = base.CreateParams; cp.ClassStyle |= 0x00020000; return cp; } }
        protected override void OnKeyDown(KeyEventArgs e) { if (e.KeyCode == Keys.Escape || e.KeyCode == Keys.Enter) Close(); base.OnKeyDown(e); }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button == MouseButtons.Left) { Native.ReleaseCapture(); Native.SendMessage(Handle, 0xA1, (IntPtr)2, IntPtr.Zero); }
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (Pen p = new Pen(Th.BorderHi, 1f)) g.DrawRectangle(p, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
            Th.Text(g, L.T("welcome.title"), Th.Light(18f), new Rectangle(Pad, Pad - 4, W - 2 * Pad, 40), Th.Fg, TextFormatFlags.SingleLine | TextFormatFlags.VerticalCenter);
            Th.Text(g, L.T("welcome.sub"), Th.UI(9.75f), new Rectangle(Pad, Pad + 36, W - 2 * Pad, 22), Th.Sub, TextFormatFlags.SingleLine | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
            int y = Pad + 76;
            for (int i = 0; i < heads.Length; i++)
            {
                RectangleF c = new RectangleF(Pad, y + 4, 40, 40);
                using (SolidBrush b = new SolidBrush(Th.Raised)) g.FillEllipse(b, c);
                using (Pen p = new Pen(Th.Border, 1f)) g.DrawEllipse(p, c);
                Icons.Draw(g, icons[i], new RectangleF(Pad + 10, y + 14, 20, 20), Th.Accent, 1.5f);
                Th.Text(g, heads[i], Th.UI(10.5f), new Rectangle(Pad + 56, y, W - 2 * Pad - 56, 24), Th.Fg, TextFormatFlags.SingleLine | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
                Th.Text(g, texts[i], Th.UI(9f), new Rectangle(Pad + 56, y + 24, W - 2 * Pad - 56, 40), Th.Sub, TextFormatFlags.WordBreak);
                y += 74;
            }
        }
    }

    // ===================== Заставка =====================
    public class Splash : Form
    {
        private readonly Image logo;
        private readonly string version;
        private readonly System.Windows.Forms.Timer fade;
        public Splash(Image logo, string version)
        {
            this.logo = logo; this.version = version ?? "";
            FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.CenterScreen;
            BackColor = Th.Bg; ClientSize = new Size(420, 240); DoubleBuffered = true; TopMost = true;
            fade = new System.Windows.Forms.Timer(); fade.Interval = 15; fade.Tick += new EventHandler(OnFade);
        }
        protected override CreateParams CreateParams { get { CreateParams cp = base.CreateParams; cp.ClassStyle |= 0x00020000; return cp; } }
        public void FadeOut() { if (!Th.Animations) { Close(); return; } fade.Start(); }
        private void OnFade(object s, EventArgs e)
        {
            double o = Opacity - 0.08;
            if (o <= 0) { fade.Stop(); Close(); } else Opacity = o;
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            using (Pen p = new Pen(Th.Border, 1f)) g.DrawRectangle(p, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
            if (logo != null) g.DrawImage(logo, new Rectangle((Width - 64) / 2, 48, 64, 64));
            Th.Text(g, "Konvi", Th.Light(18f), new Rectangle(0, 124, Width, 36), Th.Fg, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
            Th.Text(g, "H.265  →  H.264", Th.UI(9.5f), new Rectangle(0, 160, Width, 20), Th.Sub, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
            Th.Text(g, version, Th.UI(8.25f), new Rectangle(0, Height - 34, Width, 18), Th.Faint, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
        }
    }

    // ===================== Темні підказки й контекстне меню =====================
    public class DarkTip : ToolTip
    {
        public DarkTip()
        {
            OwnerDraw = true; InitialDelay = 450; ReshowDelay = 100; AutoPopDelay = 8000;
            Draw += new DrawToolTipEventHandler(OnDraw);
            Popup += new PopupEventHandler(OnPopup);
        }
        private void OnPopup(object s, PopupEventArgs e)
        {
            string t = GetToolTip(e.AssociatedControl);
            Size sz = TextRenderer.MeasureText(t, Th.UI(9f));
            e.ToolTipSize = new Size(sz.Width + 20, sz.Height + 12);
        }
        private void OnDraw(object s, DrawToolTipEventArgs e)
        {
            using (SolidBrush b = new SolidBrush(Th.Raised)) e.Graphics.FillRectangle(b, e.Bounds);
            using (Pen p = new Pen(Th.BorderHi, 1f)) e.Graphics.DrawRectangle(p, 0, 0, e.Bounds.Width - 1, e.Bounds.Height - 1);
            Th.Text(e.Graphics, e.ToolTipText, Th.UI(9f), e.Bounds, Th.Fg, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
        }
    }

    public class DarkColors : ProfessionalColorTable
    {
        public override Color ToolStripDropDownBackground { get { return Th.Raised; } }
        public override Color ImageMarginGradientBegin { get { return Th.Raised; } }
        public override Color ImageMarginGradientMiddle { get { return Th.Raised; } }
        public override Color ImageMarginGradientEnd { get { return Th.Raised; } }
        public override Color MenuBorder { get { return Th.BorderHi; } }
        public override Color MenuItemBorder { get { return Th.Hover; } }
        public override Color MenuItemSelected { get { return Th.Hover; } }
        public override Color SeparatorDark { get { return Th.Border; } }
        public override Color SeparatorLight { get { return Th.Border; } }
    }
    public class DarkRenderer : ToolStripProfessionalRenderer
    {
        public DarkRenderer() : base(new DarkColors()) { RoundedEdges = false; }
        protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
        {
            e.TextColor = e.Item.Enabled ? Th.Fg : Th.Faint;
            base.OnRenderItemText(e);
        }
    }
    public static class Menus
    {
        public static ContextMenuStrip Create()
        {
            ContextMenuStrip m = new ContextMenuStrip();
            m.Renderer = new DarkRenderer();
            m.ShowImageMargin = false;
            m.Font = Th.UI(9.5f);
            m.BackColor = Th.Raised;
            m.ForeColor = Th.Fg;
            return m;
        }
        public static ToolStripMenuItem Add(ContextMenuStrip m, string text, string keys, object tag)
        {
            ToolStripMenuItem it = new ToolStripMenuItem(text);
            it.ShortcutKeyDisplayString = keys;
            it.Tag = tag;
            it.Padding = new Padding(4, 4, 4, 4);
            m.Items.Add(it);
            return it;
        }
    }

    // ===================== Запуск ffmpeg у фоні =====================
    public class Runner
    {
        private Process p;
        private readonly StringBuilder log = new StringBuilder();
        private readonly object lk = new object();
        public double OutTimeSec;
        public double SpeedX;
        public bool Paused;
        public string Exe = "", Args = "";
        // режим копіювання (відео вже H.264): у фоновому потоці, з прогресом
        private volatile bool copying, copyDone, cancel;
        private volatile int copyCode = -1;
        public double CopyFrac;

        public bool StartCopy(string src, string dst)
        {
            Exe = "copy"; Args = src + " -> " + dst;
            copying = true; copyDone = false; cancel = false; copyCode = -1; CopyFrac = 0; Paused = false;
            Thread t = new Thread(delegate ()
            {
                try
                {
                    using (FileStream i = new FileStream(src, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 1 << 16))
                    using (FileStream o = new FileStream(dst, FileMode.Create, FileAccess.Write, FileShare.None, 1 << 16))
                    {
                        long total = i.Length, done = 0;
                        byte[] buf = new byte[4 << 20];
                        int n;
                        while ((n = i.Read(buf, 0, buf.Length)) > 0)
                        {
                            while (Paused && !cancel) Thread.Sleep(100);
                            if (cancel) throw new OperationCanceledException("cancelled");
                            o.Write(buf, 0, n);
                            done += n;
                            CopyFrac = total > 0 ? (double)done / total : 1.0;
                        }
                    }
                    copyCode = 0;
                }
                catch (Exception ex) { Append(ex.Message); copyCode = 1; }
                copyDone = true;
            });
            t.IsBackground = true;
            t.Start();
            return true;
        }

        public bool Start(string exe, string args, bool lowPriority)
        {
            Exe = exe; Args = args;
            ProcessStartInfo psi = new ProcessStartInfo(exe, args);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;
            psi.StandardOutputEncoding = Encoding.UTF8;
            psi.StandardErrorEncoding = Encoding.UTF8;
            p = new Process();
            p.StartInfo = psi;
            p.OutputDataReceived += new DataReceivedEventHandler(OnOut);
            p.ErrorDataReceived += new DataReceivedEventHandler(OnErr);
            OutTimeSec = 0; SpeedX = 0; Paused = false;
            try
            {
                if (!p.Start()) { p = null; return false; }
                Jobs.Add(p);
                if (lowPriority) { try { p.PriorityClass = ProcessPriorityClass.BelowNormal; } catch { } }
                p.BeginOutputReadLine();
                p.BeginErrorReadLine();
                return true;
            }
            catch (Exception ex) { p = null; Append(L.T("run.startfail") + " " + ex.Message); return false; }
        }
        private void OnOut(object s, DataReceivedEventArgs e)
        {
            string l = e.Data;
            if (l == null) return;
            if (l.StartsWith("out_time_us=") || l.StartsWith("out_time_ms="))
            {
                long us;
                if (long.TryParse(l.Substring(12), out us) && us >= 0) OutTimeSec = us / 1000000.0;
            }
            else if (l.StartsWith("speed="))
            {
                string sp = l.Substring(6).Trim().TrimEnd('x');
                double d;
                if (double.TryParse(sp, NumberStyles.Float, CultureInfo.InvariantCulture, out d)) SpeedX = d;
            }
        }
        private void OnErr(object s, DataReceivedEventArgs e) { if (e.Data != null && e.Data.Trim().Length > 0) Append(e.Data); }
        public void Append(string t) { lock (lk) { if (log.Length < 200000) log.AppendLine(t); } }
        public string TakeLog() { lock (lk) { string s = log.ToString(); log.Length = 0; return s; } }
        public bool HasExited { get { if (copying) return copyDone; try { return p == null || p.HasExited; } catch { return true; } } }
        public int ExitCode { get { if (copying) return copyCode; try { if (p == null) return -1; p.WaitForExit(); return p.ExitCode; } catch { return -1; } } }

        [DllImport("ntdll.dll")] private static extern int NtSuspendProcess(IntPtr h);
        [DllImport("ntdll.dll")] private static extern int NtResumeProcess(IntPtr h);
        public void Pause() { if (copying) { Paused = true; return; } try { if (!HasExited && !Paused) { NtSuspendProcess(p.Handle); Paused = true; } } catch { } }
        public void Resume() { if (copying) { Paused = false; return; } try { if (!HasExited && Paused) { NtResumeProcess(p.Handle); Paused = false; } } catch { } }
        public void Kill()
        {
            if (copying)
            {
                cancel = true; Paused = false;
                for (int i = 0; i < 50 && !copyDone; i++) Thread.Sleep(100);
                return;
            }
            try { Resume(); if (!HasExited) { p.Kill(); p.WaitForExit(5000); } } catch { }
        }
    }

    // ===================== Аналіз файлів (ffprobe) і мініатюри — у фоні, не більше 2 одночасно =====================
    public class ProbeResult
    {
        public string Path = "";
        public string VCodec = "", ACodec = "", Transfer = "", PixFmt = "", Profile = "";
        public int Width, Height, AChannels, ACount, SubCount;
        public long VBitrate, FBitrate, ABitrate, Size;
        public double Duration, Fps;
        public volatile bool Done;
        public volatile Image Thumb;
        public bool WantThumb = true;
        public int BitDepth { get { return (PixFmt.IndexOf("10") >= 0) ? 10 : (PixFmt.IndexOf("12") >= 0 ? 12 : 8); } }
        public bool Hdr { get { return Transfer == "arib-std-b67" || Transfer == "smpte2084"; } }
    }

    public static class Prober
    {
        public static string FFprobe = "", FFmpeg = "", ThumbDir = "";
        private static readonly Queue<ProbeResult> q = new Queue<ProbeResult>();
        private static readonly Queue<ProbeResult> tq = new Queue<ProbeResult>();
        private static int workers;
        private const int MaxWorkers = 2;
        public static ProbeResult Begin(string path)
        {
            ProbeResult r = new ProbeResult();
            r.Path = path;
            lock (q)
            {
                q.Enqueue(r);
                if (workers < MaxWorkers)
                {
                    workers++;
                    Thread t = new Thread(new ThreadStart(Work));
                    t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal;
                    t.Start();
                }
            }
            return r;
        }
        private static void Work()
        {
            while (true)
            {
                ProbeResult r = null; bool thumb = false;
                lock (q)
                {
                    if (q.Count > 0) r = q.Dequeue();
                    else if (tq.Count > 0) { r = tq.Dequeue(); thumb = true; }
                    else { workers--; return; }
                }
                try
                {
                    if (thumb) MakeThumb(r);
                    else
                    {
                        Probe(r);
                        if (r.WantThumb && r.VCodec.Length > 0 && FFmpeg.Length > 0) lock (q) tq.Enqueue(r);
                    }
                }
                catch { }
                if (!thumb) r.Done = true;
            }
        }
        private static string Run(string exe, string args, int timeoutMs)
        {
            ProcessStartInfo psi = new ProcessStartInfo(exe, args);
            psi.UseShellExecute = false; psi.CreateNoWindow = true;
            psi.RedirectStandardOutput = true; psi.StandardOutputEncoding = Encoding.UTF8;
            psi.RedirectStandardError = false;
            using (Process p = Process.Start(psi))
            {
                Jobs.Add(p);
                StringBuilder sb = new StringBuilder();
                Thread rd = new Thread(delegate () { try { sb.Append(p.StandardOutput.ReadToEnd()); } catch { } });
                rd.IsBackground = true; rd.Start();
                if (!p.WaitForExit(timeoutMs)) { try { p.Kill(); } catch { } }
                rd.Join(2000);
                return sb.ToString();
            }
        }
        private static double Rate(string s)
        {
            if (string.IsNullOrEmpty(s)) return 0;
            int i = s.IndexOf('/');
            double a, b;
            if (i < 0) return double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out a) ? a : 0;
            if (double.TryParse(s.Substring(0, i), NumberStyles.Float, CultureInfo.InvariantCulture, out a) &&
                double.TryParse(s.Substring(i + 1), NumberStyles.Float, CultureInfo.InvariantCulture, out b) && b > 0) return a / b;
            return 0;
        }
        private static void Probe(ProbeResult r)
        {
            string outp = Run(FFprobe,
                "-v error -show_entries stream=codec_type,codec_name,profile,width,height,color_transfer,bit_rate,avg_frame_rate,r_frame_rate,pix_fmt,channels:stream_disposition=attached_pic:format=duration,bit_rate,size -of compact \"" + r.Path + "\"", 60000);
            foreach (string line in outp.Split('\n'))
            {
                string[] parts = line.Trim().Split('|');
                if (parts.Length < 2) continue;
                Dictionary<string, string> kv = new Dictionary<string, string>();
                for (int i = 1; i < parts.Length; i++)
                {
                    int eq = parts[i].IndexOf('=');
                    if (eq > 0) kv[parts[i].Substring(0, eq)] = parts[i].Substring(eq + 1);
                }
                string v, t; long l; int n; double d;
                if (parts[0] == "format")
                {
                    if (kv.TryGetValue("duration", out v) && double.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out d)) r.Duration = d;
                    if (kv.TryGetValue("bit_rate", out v) && long.TryParse(v, out l)) r.FBitrate = l;
                    if (kv.TryGetValue("size", out v) && long.TryParse(v, out l)) r.Size = l;
                }
                else if (parts[0] == "stream" && kv.TryGetValue("codec_type", out v))
                {
                    bool pic = kv.TryGetValue("disposition:attached_pic", out t) && t == "1";
                    if (v == "video" && r.VCodec.Length == 0 && !pic)
                    {
                        if (kv.TryGetValue("codec_name", out t)) r.VCodec = t ?? "";
                        if (kv.TryGetValue("profile", out t)) r.Profile = t ?? "";
                        if (kv.TryGetValue("color_transfer", out t)) r.Transfer = t ?? "";
                        if (kv.TryGetValue("pix_fmt", out t)) r.PixFmt = t ?? "";
                        if (kv.TryGetValue("width", out t) && int.TryParse(t, out n)) r.Width = n;
                        if (kv.TryGetValue("height", out t) && int.TryParse(t, out n)) r.Height = n;
                        if (kv.TryGetValue("bit_rate", out t) && long.TryParse(t, out l)) r.VBitrate = l;
                        double f = 0;
                        if (kv.TryGetValue("avg_frame_rate", out t)) f = Rate(t);
                        if ((f <= 0 || f > 300) && kv.TryGetValue("r_frame_rate", out t)) f = Rate(t);
                        if (f > 0 && f <= 300) r.Fps = f;
                    }
                    else if (v == "audio")
                    {
                        r.ACount++;
                        if (r.ACodec.Length == 0)
                        {
                            if (kv.TryGetValue("codec_name", out t)) r.ACodec = t ?? "";
                            if (kv.TryGetValue("channels", out t) && int.TryParse(t, out n)) r.AChannels = n;
                            if (kv.TryGetValue("bit_rate", out t) && long.TryParse(t, out l)) r.ABitrate = l;
                        }
                    }
                    else if (v == "subtitle") r.SubCount++;
                }
            }
            if (r.Size <= 0) { try { r.Size = new FileInfo(r.Path).Length; } catch { } }
        }
        private static void MakeThumb(ProbeResult r)
        {
            if (ThumbDir.Length == 0) return;
            try { Directory.CreateDirectory(ThumbDir); } catch { return; }
            string name = ((uint)(r.Path.ToLowerInvariant().GetHashCode())).ToString("x8") + "_" + r.Size.ToString(CultureInfo.InvariantCulture) + ".jpg";
            string f = System.IO.Path.Combine(ThumbDir, name);
            if (!File.Exists(f))
            {
                double at = r.Duration > 4 ? Math.Min(3.0, r.Duration / 3) : 0;
                string tone = r.Hdr ? "zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv," : "";
                Run(FFmpeg, "-hide_banner -loglevel error -nostdin -y -ss " + at.ToString("0.###", CultureInfo.InvariantCulture) +
                    " -i \"" + r.Path + "\" -frames:v 1 -vf \"" + tone + "scale=160:-2,format=yuvj420p\" \"" + f + "\"", 30000);
                if (!File.Exists(f) && tone.Length > 0)
                    Run(FFmpeg, "-hide_banner -loglevel error -nostdin -y -ss " + at.ToString("0.###", CultureInfo.InvariantCulture) +
                        " -i \"" + r.Path + "\" -frames:v 1 -vf \"scale=160:-2,format=yuvj420p\" \"" + f + "\"", 30000);
            }
            if (!File.Exists(f)) return;
            byte[] data = File.ReadAllBytes(f);
            using (MemoryStream ms = new MemoryStream(data))
            using (Image img = Image.FromStream(ms))
                r.Thumb = new Bitmap(img);
        }
    }

    // ===================== Відеокарта й швидкість комп'ютера (один раз, у фоні) =====================
    public class HwInfo
    {
        public volatile bool Done;
        public double CpuFps, GpuFps;
        public string GpuEnc = "", GpuName = "";
        public readonly StringBuilder Report = new StringBuilder();
    }

    public static class Hw
    {
        public static HwInfo Begin(string ffmpeg, bool bench, bool gpu)
        {
            HwInfo h = new HwInfo();
            Thread t = new Thread(delegate ()
            {
                try { Work(h, ffmpeg, bench, gpu); }
                catch (Exception ex) { h.Report.AppendLine(L.T("hw.err") + " " + ex.Message); }
                h.Done = true;
            });
            t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal;
            t.Start();
            return h;
        }
        private static int RunTimed(string exe, string args, int timeoutMs, out double sec)
        {
            sec = 0;
            ProcessStartInfo psi = new ProcessStartInfo(exe, args);
            psi.UseShellExecute = false; psi.CreateNoWindow = true;
            psi.RedirectStandardError = true; psi.RedirectStandardOutput = true;
            Stopwatch sw = Stopwatch.StartNew();
            using (Process p = Process.Start(psi))
            {
                Jobs.Add(p);
                try { p.PriorityClass = ProcessPriorityClass.BelowNormal; } catch { }
                p.ErrorDataReceived += delegate (object s, DataReceivedEventArgs e) { };
                p.OutputDataReceived += delegate (object s, DataReceivedEventArgs e) { };
                p.BeginErrorReadLine(); p.BeginOutputReadLine();
                if (!p.WaitForExit(timeoutMs)) { try { p.Kill(); } catch { } sec = sw.Elapsed.TotalSeconds; return -999; }
                p.WaitForExit();
                sec = sw.Elapsed.TotalSeconds;
                return p.ExitCode;
            }
        }
        private static void Work(HwInfo h, string ff, bool bench, bool gpu)
        {
            double sec;
            if (bench)
            {
                int rc = RunTimed(ff, "-hide_banner -nostdin -loglevel error -f lavfi -i testsrc2=s=1920x1080:r=30 -t 2 -c:v libx264 -preset medium -crf 23 -f null -", 120000, out sec);
                if (rc == 0 && sec > 0.05) h.CpuFps = 60.0 / sec;
                h.Report.AppendLine(L.T("hw.cpu") + " " + (h.CpuFps > 0 ? string.Format(L.T("hw.fps"), h.CpuFps.ToString("0.0", CultureInfo.InvariantCulture)) : L.T("hw.nomeasure")));
            }
            if (gpu)
            {
                try
                {
                    ProcessStartInfo psi = new ProcessStartInfo("wmic", "path win32_VideoController get name");
                    psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.RedirectStandardOutput = true;
                    using (Process p = Process.Start(psi))
                    {
                        string o = p.StandardOutput.ReadToEnd(); p.WaitForExit(10000);
                        List<string> names = new List<string>();
                        foreach (string ln in o.Split('\n')) { string s = ln.Trim(); if (s.Length > 0 && s != "Name") names.Add(s); }
                        h.GpuName = string.Join(", ", names.ToArray());
                    }
                }
                catch { }
                h.Report.AppendLine(L.T("hw.gpu") + " " + (h.GpuName.Length > 0 ? h.GpuName : L.T("hw.unknown")));
                string[] encs = new string[] { "h264_nvenc", "h264_qsv", "h264_amf" };
                foreach (string enc in encs)
                {
                    string fmt = enc == "h264_qsv" ? "nv12" : "yuv420p";
                    int rc = RunTimed(ff, "-hide_banner -nostdin -loglevel error -f lavfi -i testsrc2=s=1280x720:r=30 -t 3 -vf format=" + fmt + " -c:v " + enc + " -f null -", 30000, out sec);
                    if (rc == 0 && sec > 0.05)
                    {
                        h.GpuEnc = enc;
                        h.GpuFps = 90.0 / sec * (1280.0 * 720.0) / (1920.0 * 1080.0);
                        h.Report.AppendLine(string.Format(L.T("hw.accel"), enc, h.GpuFps.ToString("0", CultureInfo.InvariantCulture)));
                        break;
                    }
                    h.Report.AppendLine("  " + enc + ": " + L.T("hw.na"));
                }
                if (h.GpuEnc.Length == 0) h.Report.AppendLine(L.T("hw.noaccel"));
            }
        }
    }

    // ===================== Порадник: якість, прогноз розміру й часу =====================
    public class Advice
    {
        public int Crf = 23;
        public string Preset = "medium";
        public bool Gpu;
        public string Encoder = "libx264";
        public double EstBytes, EstSec;
        public int OutW, OutH;
    }

    public static class Advisor
    {
        public static double CpuFps, GpuFps;
        public static string GpuEnc = "";

        private static long VideoBitrate(ProbeResult p)
        {
            if (p.VBitrate > 0) return p.VBitrate;
            if (p.FBitrate > 0) return Math.Max(100000, p.FBitrate - Math.Max(0, p.ABitrate));
            if (p.Size > 0 && p.Duration > 0) return (long)(p.Size * 8 / p.Duration * 0.92);
            return 0;
        }
        public static int Recommend(ProbeResult p, out string why)
        {
            long vbr = VideoBitrate(p);
            double fps = p.Fps > 1 ? p.Fps : 30;
            if (vbr <= 0 || p.Width <= 0 || p.Height <= 0)
            {
                why = L.T("adv.unknown");
                return 22;
            }
            double bpp = vbr / ((double)p.Width * p.Height * fps);
            int crf; string w;
            if (Math.Min(p.Width, p.Height) < 720) { crf = 20; w = L.T("adv.small"); }
            else if (bpp >= 0.10) { crf = 20; w = L.T("adv.vhigh"); }
            else if (bpp >= 0.05) { crf = 21; w = L.T("adv.high"); }
            else if (bpp >= 0.025) { crf = 23; w = L.T("adv.normal"); }
            else { crf = 25; w = L.T("adv.low"); }
            why = string.Format(L.T("adv.rec"), crf, w);
            return crf;
        }
        public static Advice Make(ProbeResult p, int crf, string preset, string res, bool audioCopy, bool useGpu)
        {
            Advice a = new Advice();
            a.Crf = crf; a.Preset = string.IsNullOrEmpty(preset) ? "medium" : preset;
            a.Gpu = useGpu && GpuEnc.Length > 0;
            a.Encoder = a.Gpu ? GpuEnc : "libx264";
            int w = Math.Max(2, p.Width), h = Math.Max(2, p.Height);
            int limit = res == "1080" ? 1080 : (res == "720" ? 720 : 0);
            a.OutW = w; a.OutH = h;
            if (limit > 0 && Math.Min(w, h) > limit)
            {
                if (w >= h) { a.OutH = limit; a.OutW = (int)(w * (double)limit / h) / 2 * 2; }
                else { a.OutW = limit; a.OutH = (int)(h * (double)limit / w) / 2 * 2; }
            }
            double inPx = (double)w * h, outPx = (double)a.OutW * a.OutH;
            double dur = Math.Max(0, p.Duration);

            // розмір
            double vbr = VideoBitrate(p);
            if (vbr <= 0) vbr = 8000000;
            string c = p.VCodec;
            double k = 0.7;
            if (c == "hevc" || c == "av1" || c == "vp9") k = 1.55;
            else if (c == "h264") k = 1.0;
            else if (c == "prores" || c == "dnxhd" || c == "mjpeg" || c == "rawvideo" || c == "cfhd") k = 0.22;
            double est = vbr * k * Math.Pow(0.885, crf - 21) * Math.Pow(outPx / inPx, 0.75);
            if (a.Gpu) est *= 1.3;
            est = Math.Max(250000, est);
            double abr = 0;
            if (p.ACodec.Length > 0) abr = audioCopy ? (p.ABitrate > 0 ? p.ABitrate : 160000) : 192000;
            a.EstBytes = (est + abr) * dur / 8.0 * 1.01;

            // час
            double fps = p.Fps > 1 ? p.Fps : 30;
            double frames = dur * fps;
            double pixEff = 0.8 * outPx + 0.2 * inPx;
            double encFps;
            if (a.Gpu) encFps = (GpuFps > 0 ? GpuFps : 150) * (2073600.0 / Math.Max(1, outPx)) * 0.8;
            else
            {
                double pf = 1.0;
                if (a.Preset == "veryfast") pf = 2.4; else if (a.Preset == "slow") pf = 0.45;
                encFps = (CpuFps > 0 ? CpuFps : 25) * pf * (2073600.0 / Math.Max(1, pixEff));
            }
            if (p.Hdr) encFps *= 0.6;
            a.EstSec = encFps > 0 ? frames / encFps : 0;
            return a;
        }
    }

    // ===================== Захист від вильотів =====================
    public static class Guard
    {
        public static Form Owner;
        public static readonly List<string> Pending = new List<string>();
        private static bool showing;
        private static string lastMsg = "";
        private static DateTime lastTime = DateTime.MinValue;
        public static void Install()
        {
            try { Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException); } catch { }
            Application.ThreadException += new ThreadExceptionEventHandler(OnThread);
            AppDomain.CurrentDomain.UnhandledException += new UnhandledExceptionEventHandler(OnDomain);
        }
        public static string CrashFile = "";
        public static void Note(string s) { lock (Pending) { if (Pending.Count < 500) Pending.Add(s); } }
        public static void WriteCrash(string where, string details)
        {
            if (string.IsNullOrEmpty(CrashFile)) return;
            try
            {
                string head = "==== " + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture) + " · " + where + " ====\r\n";
                string env = "Windows " + Environment.OSVersion.VersionString + ", .NET " + Environment.Version + ", " + (IntPtr.Size * 8) + "-bit\r\n";
                FileInfo fi = new FileInfo(CrashFile);
                if (fi.Exists && fi.Length > 1024 * 1024) { try { File.Delete(CrashFile + ".old"); File.Move(CrashFile, CrashFile + ".old"); } catch { } }
                File.AppendAllText(CrashFile, head + env + details + "\r\n\r\n", Encoding.UTF8);
            }
            catch { }
        }
        public static string[] Take() { lock (Pending) { string[] a = Pending.ToArray(); Pending.Clear(); return a; } }
        private static void OnDomain(object s, UnhandledExceptionEventArgs e)
        {
            Exception ex = e.ExceptionObject as Exception;
            string d = ex != null ? ex.ToString() : "?";
            Note(L.T("crash.bg") + " " + d);
            WriteCrash("background thread", d);
            if (e.IsTerminating)
            {
                try
                {
                    MessageBox.Show(string.Format(L.T("crash.fatal"), CrashFile),
                        "Konvi", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
                catch { }
            }
        }
        private static void OnThread(object s, ThreadExceptionEventArgs e) { Report(e.Exception); }
        public static void Report(Exception ex)
        {
            string msg = ex == null ? "?" : ex.Message;
            Note(L.T("crash.ui") + " " + (ex != null ? ex.ToString() : "?"));
            WriteCrash("UI", ex != null ? ex.ToString() : "?");
            if (showing) return;
            if (msg == lastMsg && (DateTime.Now - lastTime).TotalSeconds < 20) return;
            lastMsg = msg; lastTime = DateTime.Now;
            showing = true;
            try
            {
                Dlg.Info(Owner, "alert", L.T("crash.title"), string.Format(L.T("crash.text"), CrashFile));
            }
            catch { }
            showing = false;
        }
    }

    // ===================== Логотип (графіт + приглушене золото) =====================
    public static class Brand
    {
        // Логотип Konvi: «плей» зі слідом руху. Та сама геометрія, що в website/img/logo.svg (одиниці 256×256).
        public static Bitmap Logo(int s)
        {
            bool small = s <= 24;
            Bitmap b = new Bitmap(s, s, PixelFormat.Format32bppArgb);
            using (Graphics g = Graphics.FromImage(b))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.Clear(Color.Transparent);
                float k = s / 256f;
                RectangleF r = small ? new RectangleF(0, 0, s, s) : new RectangleF(8 * k, 8 * k, 240 * k, 240 * k);
                float rad = (small ? 60 : 56) * k;
                using (GraphicsPath p = Gfx.Round(r, rad))
                using (LinearGradientBrush br = new LinearGradientBrush(new RectangleF(0, -1, s, s + 2), Color.FromArgb(0x36, 0x36, 0x3C), Color.FromArgb(0x16, 0x16, 0x19), 90f))
                    g.FillPath(br, p);
                if (!small)
                    using (GraphicsPath p = Gfx.Round(r, rad))
                    using (Pen pen = new Pen(Color.FromArgb(96, 0xE4, 0xCC, 0x9A), Math.Max(1f, 2.2f * k)))
                        g.DrawPath(pen, p);
                PointF[] tri = small
                    ? new PointF[] { new PointF(106 * k, 58 * k), new PointF(106 * k, 198 * k), new PointF(214 * k, 128 * k) }
                    : new PointF[] { new PointF(116 * k, 74 * k), new PointF(116 * k, 182 * k), new PointF(204 * k, 128 * k) };
                float tr = (small ? 14 : 12) * k;
                float cx = (tri[0].X + tri[1].X + tri[2].X) / 3f, cy = (tri[0].Y + tri[1].Y + tri[2].Y) / 3f;
                PointF[] inner = new PointF[3];
                for (int i = 0; i < 3; i++)
                {
                    float dx = cx - tri[i].X, dy = cy - tri[i].Y; float l = (float)Math.Sqrt(dx * dx + dy * dy);
                    inner[i] = new PointF(tri[i].X + dx / l * tr * 2, tri[i].Y + dy / l * tr * 2);
                }
                using (LinearGradientBrush gb = new LinearGradientBrush(new RectangleF(0, -1, s, s + 2), Color.FromArgb(0xE4, 0xCC, 0x9A), Color.FromArgb(0xB5, 0x91, 0x55), 90f))
                {
                    g.FillPolygon(gb, inner);
                    using (Pen pp = new Pen(gb, tr * 2)) { pp.LineJoin = LineJoin.Round; g.DrawPolygon(pp, inner); }
                    float[][] bars = small ? new float[][] { new float[] { 30, 128, 84, 34 } }
                                           : new float[][] { new float[] { 52, 104, 98, 16 }, new float[] { 70, 152, 98, 16 } };
                    foreach (float[] bar in bars)
                    {
                        RectangleF br2 = new RectangleF(bar[0] * k, (bar[1] - bar[3] / 2) * k, (bar[2] - bar[0]) * k, bar[3] * k);
                        using (GraphicsPath bp = Gfx.Round(br2, bar[3] / 2 * k)) g.FillPath(gb, bp);
                    }
                }
            }
            return b;
        }
        // Іконка вікна й панелі задач: з Konvi.exe (там 16–256 px), інакше намальована
        public static Icon AppIcon(string ico, string exe)
        {
            try { if (File.Exists(ico)) return new Icon(ico); } catch { }
            try { if (File.Exists(exe)) { Icon i = Icon.ExtractAssociatedIcon(exe); if (i != null) return i; } } catch { }
            try { return Icon.FromHandle(Logo(32).GetHicon()); } catch { return null; }
        }
    }

    public static class Native
    {
        [DllImport("kernel32.dll")] private static extern uint SetThreadExecutionState(uint f);
        public static void StayAwake(bool on) { try { SetThreadExecutionState(on ? 0x80000001u : 0x80000000u); } catch { } }
        [DllImport("user32.dll")] public static extern bool ReleaseCapture();
        [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
        private static extern bool GetDiskFreeSpaceEx(string dir, out ulong avail, out ulong total, out ulong free);
        // Власний ідентифікатор для панелі задач Windows 7+: вікно не змішується з PowerShell і має свою іконку
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)] private static extern int SetCurrentProcessExplicitAppUserModelID(string id);
        public static void SetAppId(string id) { try { SetCurrentProcessExplicitAppUserModelID(id); } catch { } }
        public static long FreeBytes(string dir)
        {
            ulong a, t, f;
            try { if (GetDiskFreeSpaceEx(dir, out a, out t, out f)) return (long)a; } catch { }
            return -1;
        }
        // Чи можна прочитати файл: "" — так; інакше busy / denied / missing / long / текст помилки
        public static string CanRead(string path)
        {
            try
            {
                using (FileStream s = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 4096))
                {
                    byte[] b = new byte[1]; s.Read(b, 0, 1);
                }
                return "";
            }
            catch (PathTooLongException) { return "long"; }
            catch (FileNotFoundException) { return "missing"; }
            catch (DirectoryNotFoundException) { return "missing"; }
            catch (UnauthorizedAccessException) { return "denied"; }
            catch (IOException ex)
            {
                int hr = Marshal.GetHRForException(ex) & 0xFFFF;
                if (hr == 32 || hr == 33) return "busy";   // ERROR_SHARING_VIOLATION / ERROR_LOCK_VIOLATION
                return ex.Message;
            }
            catch (Exception ex) { return ex.Message; }
        }
        // Чи можна писати в папку: "" — так; інакше denied / long / missing / текст помилки
        public static string CanWrite(string dir)
        {
            string f = "";
            try
            {
                if (!Directory.Exists(dir)) return "missing";
                f = Path.Combine(dir, ".kh264-test-" + Guid.NewGuid().ToString("N").Substring(0, 8) + ".tmp");
                using (FileStream s = new FileStream(f, FileMode.CreateNew, FileAccess.Write, FileShare.None, 4096, FileOptions.DeleteOnClose)) { s.WriteByte(1); }
                return "";
            }
            catch (PathTooLongException) { return "long"; }
            catch (UnauthorizedAccessException) { return "denied"; }
            catch (Exception ex) { return ex.Message; }
            finally { try { if (f.Length > 0 && File.Exists(f)) File.Delete(f); } catch { } }
        }
        // Видалити файл, навіть якщо його ще кілька секунд тримає ffmpeg чи антивірус
        public static bool DeleteRetry(string path, int ms)
        {
            if (string.IsNullOrEmpty(path)) return true;
            DateTime end = DateTime.Now.AddMilliseconds(ms);
            while (true)
            {
                try { if (!File.Exists(path)) return true; File.SetAttributes(path, FileAttributes.Normal); File.Delete(path); return true; }
                catch { }
                if (DateTime.Now > end) return false;
                Thread.Sleep(150);
            }
        }
    }

    // ===================== Дочірні процеси (ffmpeg, ffprobe) закриваються разом з програмою =====================
    public static class Jobs
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct BASIC { public long PerProcessUserTimeLimit, PerJobUserTimeLimit; public uint LimitFlags; public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize; public uint ActiveProcessLimit; public UIntPtr Affinity; public uint PriorityClass, SchedulingClass; }
        [StructLayout(LayoutKind.Sequential)]
        private struct IOC { public ulong a, b, c, d, e, f; }
        [StructLayout(LayoutKind.Sequential)]
        private struct EXT { public BASIC Basic; public IOC Io; public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed; }
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr CreateJobObject(IntPtr a, string name);
        [DllImport("kernel32.dll")] private static extern bool SetInformationJobObject(IntPtr job, int cls, IntPtr info, uint len);
        [DllImport("kernel32.dll")] private static extern bool AssignProcessToJobObject(IntPtr job, IntPtr proc);
        private static IntPtr job = IntPtr.Zero;
        private static bool tried;
        private static readonly object lk = new object();
        public static void Add(Process p)
        {
            try
            {
                lock (lk)
                {
                    if (!tried)
                    {
                        tried = true;
                        IntPtr h = CreateJobObject(IntPtr.Zero, null);
                        if (h != IntPtr.Zero)
                        {
                            EXT info = new EXT();
                            info.Basic.LimitFlags = 0x2000;   // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
                            int len = Marshal.SizeOf(typeof(EXT));
                            IntPtr ptr = Marshal.AllocHGlobal(len);
                            try { Marshal.StructureToPtr(info, ptr, false); if (SetInformationJobObject(h, 9, ptr, (uint)len)) job = h; }
                            finally { Marshal.FreeHGlobal(ptr); }
                        }
                    }
                    // на Windows 7 процес, що вже в іншому «завданні», додати не вийде — тоді просто працюємо без цього
                    if (job != IntPtr.Zero) AssignProcessToJobObject(job, p.Handle);
                }
            }
            catch { }
        }
    }

    // ===================== Список файлів папки у фоні (мережеві диски не підвішують вікно) =====================
    public class DirScan
    {
        public volatile bool Done;
        public string[] Paths = new string[0];
        public long[] Sizes = new long[0];
        public long[] Ticks = new long[0];
        public static DirScan Begin(string dir)
        {
            DirScan d = new DirScan();
            Thread t = new Thread(delegate ()
            {
                try
                {
                    string[] fs = Directory.GetFiles(dir);
                    List<string> p = new List<string>(); List<long> s = new List<long>(); List<long> k = new List<long>();
                    foreach (string f in fs)
                    {
                        try { FileInfo fi = new FileInfo(f); p.Add(fi.FullName); s.Add(fi.Length); k.Add(fi.LastWriteTimeUtc.Ticks); } catch { }
                    }
                    d.Paths = p.ToArray(); d.Sizes = s.ToArray(); d.Ticks = k.ToArray();
                }
                catch { }
                d.Done = true;
            });
            t.IsBackground = true; t.Start();
            return d;
        }
    }
}
