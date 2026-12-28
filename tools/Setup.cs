using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;

internal sealed class NightChaseSetup : Form {
    const string NameOfMod = "The SVO Drive 0.2.0";
    const string DefaultGame = @"C:\Program Files (x86)\Steam\steamapps\common\The Long Drive";
    const string AutoloadKey = "NightChaseBoot";
    const string Hook = "\"*user://night_chase_mod_pack/boot.gd\"";
    const string Stamp = "The SVO Drive 0.2.0 / 4.8";
    const string PckName = "mod.pck";
    const string PckGzResource = "mod.pck.gz";
    static readonly UTF8Encoding Utf8 = new UTF8Encoding(false, true);

    static string Home {
        get {
            string appData = Environment.GetEnvironmentVariable("APPDATA");
            if (String.IsNullOrEmpty(appData)) appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            return Path.GetFullPath(Path.Combine(appData, "TLD"));
        }
    }
    static string Mod { get { return Path.Combine(Home, "night_chase_mod_pack"); } }
    static void MakeAudioDirectory() {
        string data = Path.Combine(Home, "night_chase_mod");
        string assets = Path.Combine(data, "assets");
        string audio = Path.Combine(assets, "audio");
        CheckLink(data); CheckLink(assets); CheckLink(audio);
        Directory.CreateDirectory(audio);
    }
    static string Cfg { get { return Path.Combine(Home, "override.cfg"); } }
    static string Marker { get { return Path.Combine(Mod, ".installed"); } }
    static string Prior { get { return Path.Combine(Mod, "override.before"); } }
    static string Installed { get { return Path.Combine(Mod, "override.after"); } }
    static string History { get { return Path.Combine(Home, "NightChaseBoot-backups"); } }

    static string Unique(string prefix) {
        return prefix + "-" + DateTime.Now.ToString("yyyyMMdd-HHmmss") + "-" + Guid.NewGuid().ToString("N").Substring(0, 8);
    }

    static void CheckLink(string p) {
        if ((Directory.Exists(p) || File.Exists(p)) && (File.GetAttributes(p) & FileAttributes.ReparsePoint) != 0)
            throw new IOException("Операция отменена. Найдена ссылка: " + p);
    }

    static void CheckGame(string dir) {
        if (String.IsNullOrEmpty(dir) || !Directory.Exists(dir))
            throw new IOException("Указанная папка игры не существует.");
        string p = Path.Combine(dir, "TheLongDrive.exe");
        if (!File.Exists(p))
            throw new IOException("В выбранной папке нет TheLongDrive.exe.");
        using (var stream = File.Open(p, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        using (var r = new BinaryReader(stream)) {
            if (stream.Length < 100 || r.ReadUInt16() != 0x5a4d)
                throw new IOException("Неверный формат TheLongDrive.exe.");
            stream.Position = stream.Length - 12;
            long pack = r.ReadInt64();
            if (pack < 64 || pack > stream.Length - 12 || r.ReadUInt32() != 0x43504447)
                throw new IOException("В TheLongDrive.exe нет встроенного пакета Godot.");
            stream.Position = stream.Length - 12 - pack;
            if (r.ReadUInt32() != 0x43504447 || r.ReadUInt32() != 4 || r.ReadUInt32() != 4 || r.ReadUInt32() != 8)
                throw new IOException("Требуется сборка The Long Drive на Godot 4.8.");
        }
    }

    static byte[] Read(string p) { return File.Exists(p) ? File.ReadAllBytes(p) : new byte[0]; }

    static void ReplaceFile(string path, byte[] bytes) {
        CheckLink(path);
        string tmp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try {
            File.WriteAllBytes(tmp, bytes);
            if (File.Exists(path)) File.Replace(tmp, path, null);
            else File.Move(tmp, path);
        } finally {
            if (File.Exists(tmp)) File.Delete(tmp);
        }
    }

    static string Digest(byte[] bytes) {
        using (var h = SHA256.Create()) return Convert.ToBase64String(h.ComputeHash(bytes));
    }

    static string StampText() { return File.Exists(Marker) ? File.ReadAllText(Marker) : ""; }
    static bool IsInstalled() { return File.Exists(Marker) && (StampText().StartsWith("Night Chase ", StringComparison.Ordinal) || StampText().StartsWith("The SVO Drive ", StringComparison.Ordinal)); }
    static bool IsCurrentInstalled() { return StampText().StartsWith(Stamp + "\n", StringComparison.Ordinal); }

    static void RequireGameClosed() {
        string userHome = Path.GetFullPath(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "TLD"));
        if (String.Equals(userHome, Home, StringComparison.OrdinalIgnoreCase) && Process.GetProcessesByName("TheLongDrive").Length > 0)
            throw new InvalidOperationException("Сначала выйдите из The Long Drive. Игра перезаписывает настройки при выходе.");
    }

    sealed class Ini {
        readonly string newline;
        readonly bool bom;
        readonly List<string> lines;
        static readonly Regex section = new Regex(@"^\s*\[([^\]]+)\]\s*(?:[;#].*)?$");

        public Ini(byte[] src) {
            var text = Utf8.GetString(src);
            bom = text.StartsWith("\ufeff", StringComparison.Ordinal);
            if (bom) text = text.Substring(1);
            newline = text.Contains("\r\n") ? "\r\n" : "\n";
            lines = new List<string>(text.Replace("\r\n", "\n").Split('\n'));
            if (lines.Count > 0 && lines.Last() == "") lines.RemoveAt(lines.Count - 1);
        }

        int FindSection(string s) {
            int found = -1;
            for (int i = 0; i < lines.Count; i++) {
                Match m = section.Match(lines[i]);
                if (!m.Success || m.Groups[1].Value != s) continue;
                if (found >= 0) throw new IOException("Две секции [" + s + "] в override.cfg. Изменения отменены.");
                found = i;
            }
            return found;
        }

        int End(int start) {
            for (int i = start + 1; i < lines.Count; i++)
                if (section.IsMatch(lines[i])) return i;
            return lines.Count;
        }

        int Index(string s, string k) {
            int a = FindSection(s);
            if (a < 0) return -1;
            int b = End(a), found = -1;
            var re = new Regex(@"^\s*" + Regex.Escape(k) + @"\s*=");
            for (int i = a + 1; i < b; i++) {
                if (!re.IsMatch(lines[i])) continue;
                if (found >= 0) throw new IOException("Дубликат ключа " + k + " в override.cfg.");
                found = i;
            }
            return found;
        }

        public string Original(string s, string k) {
            int i = Index(s, k);
            return i < 0 ? null : lines[i];
        }

        public string Get(string s, string k) {
            string l = Original(s, k);
            return l == null ? null : l.Substring(l.IndexOf('=') + 1).Trim();
        }

        public void Set(string s, string k, string raw) {
            int i = Index(s, k);
            if (i >= 0) {
                if (raw == null) lines.RemoveAt(i);
                else lines[i] = raw;
                return;
            }
            if (raw == null) return;
            int a = FindSection(s);
            if (a < 0) {
                if (lines.Count > 0 && lines.Last().Trim().Length > 0) lines.Add("");
                a = lines.Count;
                lines.Add("[" + s + "]");
            }
            int b = End(a);
            while (b > a + 1 && lines[b - 1].Trim() == "") b--;
            lines.Insert(b, raw);
        }

        public byte[] GodotLayout() {
            var dst = new List<string>();
            string heading = null;
            foreach (string l in lines) {
                if (l == "") continue;
                if (section.IsMatch(l)) { heading = l; continue; }
                if (heading != null) {
                    if (dst.Count > 0) dst.Add("");
                    dst.Add(heading);
                    dst.Add("");
                    heading = null;
                }
                dst.Add(l);
            }
            return Utf8.GetBytes(String.Join("\n", dst) + (dst.Count == 0 ? "" : "\n"));
        }

        public byte[] Bytes() {
            return Utf8.GetBytes((bom ? "\ufeff" : "") + String.Join(newline, lines) + (lines.Count == 0 ? "" : newline));
        }
    }

    static byte[] Merge(byte[] src) {
        var ini = new Ini(src);
        string existing = ini.Get("autoload", AutoloadKey);
        if (existing != null && existing != Hook)
            throw new IOException("В override.cfg уже есть другая запись " + AutoloadKey + ". Изменения отменены.");
        ini.Set("autoload", AutoloadKey, AutoloadKey + "=" + Hook);
        return ini.Bytes();
    }

    static byte[] Unmerge(byte[] now, byte[] before, byte[] after) {
        if (now.SequenceEqual(after)) return before;
        var cur = new Ini(now);
        var original = new Ini(before);
        var installed = new Ini(after);
        if (now.SequenceEqual(installed.GodotLayout())) return before;
        string c = cur.Get("autoload", AutoloadKey);
        if (c == Hook) {
            cur.Set("autoload", AutoloadKey, original.Original("autoload", AutoloadKey));
        } else if (c != null) {
            throw new IOException("Путь " + AutoloadKey + " в override.cfg был изменён вручную. Файлы сохранены.");
        }
        return cur.Bytes();
    }

    static byte[] Bundle(string name) {
        using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream(name)) {
            if (s == null) throw new IOException("В установщике нет ресурса: " + name);
            using (var dst = new MemoryStream()) { s.CopyTo(dst); return dst.ToArray(); }
        }
    }

    static byte[] BundleGzip(string name) {
        using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream(name)) {
            if (s == null) throw new IOException("В установщике нет ресурса: " + name);
            using (var gz = new GZipStream(s, CompressionMode.Decompress))
            using (var dst = new MemoryStream()) {
                gz.CopyTo(dst);
                return dst.ToArray();
            }
        }
    }

    static void ValidateStamp(out byte[] orig, out byte[] added, out string hadFlag) {
        CheckLink(Marker); CheckLink(Prior); CheckLink(Installed);
        if (!IsInstalled() || !File.Exists(Prior) || !File.Exists(Installed))
            throw new IOException("Не найдена резервная копия The SVO Drive.");
        orig = Read(Prior);
        added = Read(Installed);
        string[] stamp = StampText().TrimEnd().Split('\n');
        if (stamp.Length != 4 || stamp[1] != Digest(orig) || stamp[2] != Digest(added) || (stamp[3] != "new" && stamp[3] != "existing"))
            throw new IOException("Резервная копия изменилась. Операция отменена, текущая конфигурация сохранена.");
        hadFlag = stamp[3];
    }

    static void CopyDirectoryFiles(string srcDir, string dstDir) {
        Directory.CreateDirectory(dstDir);
        foreach (string file in Directory.GetFiles(srcDir)) {
            CheckLink(file);
            File.Copy(file, Path.Combine(dstDir, Path.GetFileName(file)), false);
        }
    }

    static string UpgradeExisting(string game) {
        CheckGame(game); RequireGameClosed(); CheckLink(Home); CheckLink(Cfg); CheckLink(Mod); CheckLink(History);
        byte[] orig, added;
        string hadFlag;
        ValidateStamp(out orig, out added, out hadFlag);
        if (!File.Exists(Cfg)) throw new IOException("Файл override.cfg отсутствует. Обновление отменено.");
        var cur = new Ini(Read(Cfg));
        string curHook = cur.Get("autoload", AutoloadKey);
        if (curHook != Hook) throw new IOException("Путь " + AutoloadKey + " был изменён вручную. Обновление отменено.");

        Directory.CreateDirectory(History);
        string backup = Path.Combine(History, Unique("update"));
        CopyDirectoryFiles(Mod, backup);

        byte[] newBoot = Bundle("boot.gd");
        byte[] newPck = BundleGzip(PckGzResource);
        string newMarker = Stamp + "\n" + Digest(orig) + "\n" + Digest(added) + "\n" + hadFlag;

        RequireGameClosed();
        ReplaceFile(Path.Combine(Mod, PckName), newPck);
        ReplaceFile(Path.Combine(Mod, "boot.gd"), newBoot);
        ReplaceFile(Marker, Utf8.GetBytes(newMarker));
        return "The SVO Drive обновлён/переустановлен.\nДругие моды, локализация и сохранения не затронуты.\nКопия в " + backup;
    }

    static string Install(string game) {
        CheckGame(game); RequireGameClosed(); CheckLink(Home); CheckLink(Cfg); CheckLink(Mod);
        MakeAudioDirectory();
        if (IsInstalled()) return UpgradeExisting(game);
        if (Directory.Exists(Mod) || File.Exists(Mod))
            throw new IOException("Папка night_chase_mod_pack уже существует, но не содержит метку установщика. Текущие файлы сохранены.");

        Directory.CreateDirectory(Home);
        if (Directory.Exists(Cfg)) throw new IOException("Ожидался файл override.cfg, но найдена папка.");
        bool had = File.Exists(Cfg);
        byte[] before = Read(Cfg);
        byte[] merged = Merge(before);
        var stage = Path.Combine(Home, Unique(".nightchase-install"));
        Directory.CreateDirectory(stage);
        try {
            File.WriteAllBytes(Path.Combine(stage, "boot.gd"), Bundle("boot.gd"));
            File.WriteAllBytes(Path.Combine(stage, PckName), BundleGzip(PckGzResource));
            File.WriteAllBytes(Path.Combine(stage, "override.before"), before);
            File.WriteAllBytes(Path.Combine(stage, "override.after"), merged);
            File.WriteAllText(
                Path.Combine(stage, ".installed"),
                Stamp + "\n" + Digest(before) + "\n" + Digest(merged) + "\n" + (had ? "existing" : "new"),
                Utf8
            );
            if (had != File.Exists(Cfg) || !Read(Cfg).SequenceEqual(before))
                throw new IOException("Профиль игры изменился во время установки. Повторите после закрытия игры.");
            RequireGameClosed();
            Directory.Move(stage, Mod);
            try { ReplaceFile(Cfg, merged); }
            catch { Directory.Move(Mod, stage); throw; }
        } finally {
            if (Directory.Exists(stage)) {
                foreach (string n in new[] { "boot.gd", PckName, "override.before", "override.after", ".installed" }) {
                    string f = Path.Combine(stage, n);
                    if (File.Exists(f)) File.Delete(f);
                }
                if (Directory.GetFileSystemEntries(stage).Length == 0) Directory.Delete(stage);
            }
        }
        return "Готово! The SVO Drive установлен.\nЗапустите The Long Drive через Steam. Возьмите любой предмет для звонка.\nДругие моды, русификатор и сохранения не затронуты.";
    }

    static string Restore() {
        RequireGameClosed(); CheckLink(Home); CheckLink(Cfg); CheckLink(Mod); CheckLink(History);
        byte[] orig, added;
        string hadFlag;
        ValidateStamp(out orig, out added, out hadFlag);
        bool created = hadFlag == "new";
        if (!File.Exists(Cfg))
            throw new IOException("Файл override.cfg отсутствует. Копии сохранены в night_chase_mod_pack.");
        byte[] now = Read(Cfg);
        byte[] result = Unmerge(now, orig, added);
        Directory.CreateDirectory(History);
        string backup = Path.Combine(History, Unique("uninstall"));
        Directory.CreateDirectory(backup);
        File.WriteAllBytes(Path.Combine(backup, "override.at-uninstall"), now);
        if (!File.Exists(Cfg) || !Read(Cfg).SequenceEqual(now))
            throw new IOException("Во время удаления настройки изменились.");
        bool erase = created && result.Length == 0;
        RequireGameClosed();
        if (erase) File.Delete(Cfg);
        else ReplaceFile(Cfg, result);
        try { Directory.Move(Mod, Path.Combine(backup, "night_chase_mod_pack")); }
        catch { ReplaceFile(Cfg, now); throw; }
        return "The SVO Drive удалён. Прежний override.cfg восстановлен.\nКаталог звуков сохранён.\nРезервная копия в " + backup;
    }

    readonly TextBox pathBox = new TextBox();
    readonly Button apply = new Button(), restore = new Button();
    readonly Label state = new Label();
    static readonly Color Ink = Color.FromArgb(230, 236, 238);
    static readonly Color Dim = Color.FromArgb(182, 196, 202);
    static readonly Color Accent = Color.FromArgb(245, 190, 74);

    Label LabelAt(string text, int x, int y, int width, int height, float size, Color color, FontStyle style = FontStyle.Regular) {
        var l = new Label { Text = text, ForeColor = color, Font = new Font("Segoe UI", size, style), AutoSize = false, UseMnemonic = false };
        l.SetBounds(x, y, width, height);
        Controls.Add(l);
        return l;
    }

    void ButtonAt(Button b, string title, int x, int y, int width, Color fg, Color bg, EventHandler click) {
        b.Text = title;
        b.Cursor = Cursors.Hand;
        b.ForeColor = fg;
        b.BackColor = bg;
        b.FlatStyle = FlatStyle.Flat;
        b.FlatAppearance.BorderSize = 0;
        b.Font = new Font("Segoe UI", 10, FontStyle.Bold);
        b.SetBounds(x, y, width, 40);
        b.Click += click;
        Controls.Add(b);
    }

    void ShowState() {
        if (IsCurrentInstalled()) {
            state.Text = "Установлен The SVO Drive 0.2.0   •   можно переустановить/обновить или удалить";
            state.ForeColor = Color.FromArgb(148, 228, 178);
            apply.Text = "Обновить / Переуст.";
            apply.Enabled = true;
            restore.Enabled = true;
        } else if (IsInstalled()) {
            state.Text = "Найдена предыдущая версия мода   •   доступно обновление до 0.2.0";
            state.ForeColor = Accent;
            apply.Text = "Обновить до 0.2.0";
            apply.Enabled = true;
            restore.Enabled = true;
        } else {
            state.Text = "Готов к установке   •   профиль %APPDATA%\\TLD";
            state.ForeColor = Accent;
            apply.Text = "Установить";
            apply.Enabled = true;
            restore.Enabled = false;
        }
    }

    void Execute(bool remove) {
        try {
            Cursor = Cursors.WaitCursor;
            apply.Enabled = false;
            restore.Enabled = false;
            string msg = remove ? Restore() : Install(pathBox.Text.Trim());
            ShowState();
            MessageBox.Show(this, msg, NameOfMod, MessageBoxButtons.OK, MessageBoxIcon.Information);
        } catch (Exception e) {
            ShowState();
            MessageBox.Show(this, e.Message, NameOfMod, MessageBoxButtons.OK, MessageBoxIcon.Warning);
        } finally {
            Cursor = Cursors.Default;
        }
    }

    NightChaseSetup(string game) {
        Text = NameOfMod;
        AutoScaleDimensions = new SizeF(96, 96);
        AutoScaleMode = AutoScaleMode.Dpi;
        Font = new Font("Segoe UI", 10);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(660, 412);
        ForeColor = Ink;
        BackColor = Color.FromArgb(20, 28, 32);

        LabelAt("THE LONG DRIVE    /    GODOT 4.8", 24, 18, 520, 24, 9, Accent, FontStyle.Bold);
        LabelAt("The SVO Drive   /   0.2.0", 23, 41, 600, 44, 21, Ink, FontStyle.Bold);
        state.SetBounds(25, 92, 610, 28);
        state.Font = new Font("Segoe UI", 10, FontStyle.Bold);
        Controls.Add(state);

        LabelAt("Папка игры The Long Drive", 25, 130, 570, 23, 10, Dim);
        pathBox.Text = game;
        pathBox.BorderStyle = BorderStyle.FixedSingle;
        pathBox.SetBounds(27, 162, 492, 30);
        pathBox.BackColor = Color.FromArgb(237, 242, 242);
        Controls.Add(pathBox);

        Color minor = Color.FromArgb(49, 65, 74);
        ButtonAt(new Button(), "Обзор…", 530, 154, 102, Ink, minor, delegate {
            using (var dlg = new FolderBrowserDialog { SelectedPath = pathBox.Text, ShowNewFolderButton = false }) {
                if (dlg.ShowDialog(this) == DialogResult.OK) pathBox.Text = dlg.SelectedPath;
            }
        });

        LabelAt(
            "Сначала закройте игру. TheLongDrive.exe и сохранения не изменяются.\n" +
            "Первый предмет запускает звонок. Клавиша Y открывает сообщения.\n" +
            "Ночью вас ищет фургон. Воздушная тревога возможна и днём.\n" +
            "Положите свои WAV в %APPDATA%\\TLD\\night_chase_mod\\assets\\audio.\n" +
            "Для совместной игры поставьте одну версию мода всем участникам.",
            25, 206, 610, 108, 10, Dim
        );

        ButtonAt(apply, "Установить", 27, 340, 204, BackColor, Accent, delegate { Execute(false); });
        ButtonAt(restore, "Удалить мод", 242, 340, 174, Ink, minor, delegate {
            if (MessageBox.Show(this, "Удалить The SVO Drive и вернуть прежний override.cfg?\nКаталог звуков останется на месте.", NameOfMod, MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes)
                Execute(true);
        });
        ButtonAt(new Button(), "Закрыть", 512, 340, 120, Ink, minor, delegate { Close(); });
        ShowState();
    }

    [STAThread]
    static int Main(string[] args) {
        try {
            string game = DefaultGame;
            var adjacent = Path.GetFullPath(AppDomain.CurrentDomain.BaseDirectory);
            if (File.Exists(Path.Combine(adjacent, "TheLongDrive.exe"))) {
                game = adjacent;
            } else {
                var up3 = Path.GetFullPath(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, @"..\..\.."));
                if (File.Exists(Path.Combine(up3, "TheLongDrive.exe"))) game = up3;
            }
            if (args.Length > 1) game = args[1];
            if (args.Length == 0) {
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new NightChaseSetup(game));
                return 0;
            }
            switch (args[0]) {
                case "--verify": CheckGame(game); return 0;
                case "--install": Console.WriteLine(Install(game)); return 0;
                case "--rollback":
                case "--uninstall": Console.WriteLine(Restore()); return 0;
                default: throw new ArgumentException("Ожидалось --install, --verify или --uninstall.");
            }
        } catch (Exception e) {
            if (args.Length == 0) MessageBox.Show(e.Message, NameOfMod, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            else Console.Error.WriteLine(e.Message);
            return 2;
        }
    }
}


