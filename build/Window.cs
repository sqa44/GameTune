// GameTune - fenêtre sans bordure (frameless) avec barre de titre personnalisée (by @eyxes)
// L'interface web s'affiche dans WebView2 ; les boutons réduire / agrandir / fermer sont dessinés par la page.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

sealed class GameTuneWindow : Form
{
    // ---------------------------------------------------------------- Windows
    const int WM_WINDOWPOSCHANGED = 0x47, WM_NCCALCSIZE = 0x83, WM_NCLBUTTONDOWN = 0xA1, WM_DPICHANGED = 0x2E0, HTTOP = 12;
    const int SM_CYSIZEFRAME = 33, SM_CXPADDEDBORDER = 92;
    [StructLayout(LayoutKind.Sequential)] struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] static extern bool ReleaseCapture();
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] struct WINDOWPOS { public IntPtr Hwnd, After; public int X, Y, Cx, Cy; public uint Flags; }
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr h);
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int i);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint flags);
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int val, int size);

    static readonly Color Dark = Color.FromArgb(11, 16, 22);

    readonly string appDir, dataDir, baseUrl, token;
    readonly Process server;
    readonly WebView2 web = new WebView2();
    FormWindowState lastState = FormWindowState.Normal;
    float scale = 1f;
    bool wasPlain = true;

    public GameTuneWindow(string appDir, string dataDir, int port, string token, Process server)
    {
        this.appDir = appDir; this.dataDir = dataDir; this.token = token; this.server = server;
        baseUrl = "http://localhost:" + port + "/";

        Text = "GameTune";
        BackColor = Dark;
        AutoScaleMode = AutoScaleMode.None;
        StartPosition = FormStartPosition.Manual;
        using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("icon"))
            if (s != null) Icon = new Icon(s, SystemInformation.IconSize);

        using (Graphics g = Graphics.FromHwnd(IntPtr.Zero)) scale = g.DpiX / 96f;
        MinimumSize = new Size((int)(900 * scale), (int)(600 * scale));
        PlaceWindow();

        web.Dock = DockStyle.Fill;
        web.DefaultBackgroundColor = Dark;
        Controls.Add(web);
        Shown += delegate { Start(); };
    }

    // ---------------------------------------------------------------- barre de titre de Windows retirée
    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        int on = 1, border = 0x3E342A;                                    // bordure fine assortie au fond (BGR)
        DwmSetWindowAttribute(Handle, 20, ref on, 4);                      // mode sombre
        DwmSetWindowAttribute(Handle, 34, ref border, 4);                  // couleur de bordure (Windows 11)
        SetWindowPos(Handle, IntPtr.Zero, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0004 | 0x0010 | 0x0020);
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == WM_NCCALCSIZE && m.WParam != IntPtr.Zero)
        {
            // on garde les bords de Windows (ombre, coins, redimensionnement) et on supprime seulement le haut
            RECT r = (RECT)Marshal.PtrToStructure(m.LParam, typeof(RECT));
            int top = r.Top;
            base.WndProc(ref m);
            r = (RECT)Marshal.PtrToStructure(m.LParam, typeof(RECT));
            r.Top = top + (IsZoomed(Handle) ? GetSystemMetrics(SM_CYSIZEFRAME) + GetSystemMetrics(SM_CXPADDEDBORDER) : 0);
            Marshal.StructureToPtr(r, m.LParam, false);
            m.Result = IntPtr.Zero;
            return;
        }
        if (m.Msg == WM_WINDOWPOSCHANGED)
        {
            // au retour d'une fenêtre réduite ou agrandie, Windows Forms rajoute la hauteur de la barre de titre
            // (retirée ici) : on remet la taille exacte choisie par Windows
            bool plain = !IsZoomed(Handle) && !IsIconic(Handle), restored = plain && !wasPlain;
            wasPlain = plain;
            WINDOWPOS w = (WINDOWPOS)Marshal.PtrToStructure(m.LParam, typeof(WINDOWPOS));
            base.WndProc(ref m);
            if (restored && (w.Flags & 0x0001) == 0 && (Width != w.Cx || Height != w.Cy))
                SetWindowPos(Handle, IntPtr.Zero, w.X, w.Y, w.Cx, w.Cy, 0x0004 | 0x0010);
            return;
        }
        if (m.Msg == WM_DPICHANGED)
        {
            RECT r = (RECT)Marshal.PtrToStructure(m.LParam, typeof(RECT));
            scale = (m.WParam.ToInt64() & 0xFFFF) / 96f;
            MinimumSize = new Size((int)(900 * scale), (int)(600 * scale));
            SetWindowPos(Handle, IntPtr.Zero, r.Left, r.Top, r.Right - r.Left, r.Bottom - r.Top, 0x0004 | 0x0010);
            return;
        }
        base.WndProc(ref m);
    }

    // ---------------------------------------------------------------- taille et position mémorisées
    string BoundsFile { get { return Path.Combine(dataDir, "fenetre.txt"); } }
    void PlaceWindow()
    {
        Rectangle area = Screen.PrimaryScreen.WorkingArea;
        Size want = new Size(Math.Min((int)(1400 * scale), area.Width - 60), Math.Min((int)(900 * scale), area.Height - 60));
        Rectangle b = new Rectangle(area.X + (area.Width - want.Width) / 2, area.Y + (area.Height - want.Height) / 2, want.Width, want.Height);
        bool max = false;
        try
        {
            string[] p = File.ReadAllText(BoundsFile).Split(';');
            Rectangle s = new Rectangle(int.Parse(p[0]), int.Parse(p[1]), int.Parse(p[2]), int.Parse(p[3]));
            Rectangle grab = new Rectangle(s.X + 40, s.Y, Math.Max(1, s.Width - 80), 40);     // le haut doit rester atteignable
            foreach (Screen sc in Screen.AllScreens)
                if (Rectangle.Intersect(sc.WorkingArea, grab).Width > 100 && grab.Y >= sc.WorkingArea.Y - 10) { b = s; max = p[4] == "1"; break; }
        }
        catch { }
        Bounds = b;
        if (max) WindowState = FormWindowState.Maximized;
    }
    void SaveBounds()
    {
        try
        {
            Rectangle b = WindowState == FormWindowState.Normal ? Bounds : RestoreBounds;
            Directory.CreateDirectory(dataDir);
            File.WriteAllText(BoundsFile, b.X + ";" + b.Y + ";" + b.Width + ";" + b.Height + ";" + (WindowState == FormWindowState.Maximized ? "1" : "0"));
        }
        catch { }
    }

    // ---------------------------------------------------------------- démarrage
    async void Start()
    {
        try
        {
            Task<bool> ready = Task.Run(() => WaitServer());
            CoreWebView2Environment env = await CoreWebView2Environment.CreateAsync(null, Path.Combine(dataDir, "webview"), new CoreWebView2EnvironmentOptions());
            await web.EnsureCoreWebView2Async(env);

            CoreWebView2Settings s = web.CoreWebView2.Settings;
            s.IsNonClientRegionSupportEnabled = true;      // la page indique les zones qui déplacent la fenêtre
            s.AreBrowserAcceleratorKeysEnabled = false;    // pas de F5, impression, recherche...
            s.AreDefaultContextMenusEnabled = false;
            s.AreDevToolsEnabled = false;
            s.IsStatusBarEnabled = false;
            s.IsGeneralAutofillEnabled = false;
            s.IsPasswordAutosaveEnabled = false;
            web.CoreWebView2.WebMessageReceived += OnPageMessage;
            web.CoreWebView2.NewWindowRequested += delegate (object o, CoreWebView2NewWindowRequestedEventArgs e) { e.Handled = true; };
            web.CoreWebView2.NavigationStarting += delegate (object o, CoreWebView2NavigationStartingEventArgs e)
            {
                // la fenêtre n'affiche que GameTune (et l'écran de chargement)
                if (!e.Uri.StartsWith(baseUrl, StringComparison.OrdinalIgnoreCase) && !e.Uri.StartsWith("data:") && e.Uri != "about:blank") e.Cancel = true;
            };
            web.CoreWebView2.NavigateToString(Splash);
            Stopwatch splash = Stopwatch.StartNew();

            if (!await ready) throw new Exception("Le moteur de GameTune n'a pas démarré.");
            if (IsDisposed) return;
            // on laisse le logo finir de se dessiner
            int left = 1150 - (int)splash.ElapsedMilliseconds;
            if (left > 0) await Task.Delay(left);

            // le logo s'efface et est retiré AVANT de changer de page : sinon le moteur d'affichage
            // peint un carré blanc à sa place pendant la transition
            await web.CoreWebView2.ExecuteScriptAsync("document.body.classList.add('out')");
            await Task.Delay(240);
            await web.CoreWebView2.ExecuteScriptAsync("var s=document.querySelector('svg');if(s)s.remove()");
            await Task.Delay(60);
            if (IsDisposed) return;
            web.CoreWebView2.Navigate(baseUrl + "?t=" + token);
            web.Focus();
        }
        catch (Exception ex)
        {
            if (IsDisposed) return;
            MessageBox.Show(this, "GameTune n'a pas pu s'afficher :\n\n" + ex.Message, "GameTune", MessageBoxButtons.OK, MessageBoxIcon.Error);
            Close();
        }
    }
    bool WaitServer()
    {
        Stopwatch t = Stopwatch.StartNew();
        while (t.Elapsed.TotalSeconds < 90 && !server.HasExited)
        {
            if (Request("GET", "", 2000)) return true;
            Thread.Sleep(150);
        }
        return false;
    }
    bool Request(string method, string path, int timeout)
    {
        try
        {
            HttpWebRequest q = (HttpWebRequest)WebRequest.Create(baseUrl + path);
            q.Proxy = null; q.Timeout = timeout; q.Method = method; q.Headers["X-GT-Token"] = token;
            if (method == "POST") q.ContentLength = 0;
            using (WebResponse r = q.GetResponse()) return true;
        }
        catch { return false; }
    }

    const string Splash = @"<!doctype html><html><head><meta charset='utf-8'><style>
html,body{height:100%;margin:0;background:#0b1016;overflow:hidden;app-region:drag;-webkit-app-region:drag}
body{display:grid;place-items:center}
body:before{content:'';position:fixed;width:1100px;height:1100px;left:-420px;top:-480px;border-radius:50%;background:radial-gradient(closest-side,rgba(43,168,122,.34),transparent)}
svg{position:relative;width:92px;height:92px;fill:none;stroke:#45dfa4;stroke-width:11;stroke-linecap:round;stroke-linejoin:round}
.out svg{opacity:0;transition:opacity .2s ease-out}
path{stroke-dasharray:1;animation:d .85s cubic-bezier(.5,0,.2,1) both,b 1.3s ease-in-out 1.1s infinite alternate}
@keyframes d{from{stroke-dashoffset:.97}to{stroke-dashoffset:0}}
@keyframes b{from{stroke:#45dfa4}to{stroke:#1f7a5b}}
@media (prefers-reduced-motion:reduce){path{animation:none}}
</style></head><body><svg viewBox='0 0 96 96'><path pathLength='1' d='M46 13.2 16.8 30V66L48 84 79.2 66V48H46L67 14'/></svg></body></html>";

    // ---------------------------------------------------------------- boutons de la page
    void OnPageMessage(object o, CoreWebView2WebMessageReceivedEventArgs e)
    {
        if (!e.Source.StartsWith(baseUrl, StringComparison.OrdinalIgnoreCase)) return;
        string m; try { m = e.TryGetWebMessageAsString(); } catch { return; }
        if (m == "min") WindowState = FormWindowState.Minimized;
        else if (m == "max") WindowState = WindowState == FormWindowState.Maximized ? FormWindowState.Normal : FormWindowState.Maximized;
        else if (m == "close") BeginInvoke(new Action(Close));
        else if (m == "state") SendState();
        else if (m == "top" && WindowState == FormWindowState.Normal) { ReleaseCapture(); SendMessage(Handle, WM_NCLBUTTONDOWN, (IntPtr)HTTOP, IntPtr.Zero); }
    }
    void SendState()
    {
        if (web.CoreWebView2 != null) web.CoreWebView2.PostWebMessageAsString(WindowState == FormWindowState.Maximized ? "max" : "normal");
    }
    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e);
        if (WindowState != lastState && WindowState != FormWindowState.Minimized) { lastState = WindowState; SendState(); }
    }
    protected override void OnActivated(EventArgs e) { base.OnActivated(e); if (web.CoreWebView2 != null) web.Focus(); }

    // ---------------------------------------------------------------- fermeture : le moteur s'arrête proprement
    protected override void OnFormClosing(FormClosingEventArgs e) { SaveBounds(); base.OnFormClosing(e); }
    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        Hide();
        base.OnFormClosed(e);
        // si le moteur termine une opération, il s'arrêtera juste après en voyant que la fenêtre n'existe plus
        Request("POST", "api/quit", 3000);
    }
}

static class WindowHost
{
    static bool loaderSet;
    public static bool RuntimeAvailable(string appDir)
    {
        try
        {
            string arch = Environment.GetEnvironmentVariable("PROCESSOR_ARCHITECTURE") ?? "";
            string sub = arch.Equals("ARM64", StringComparison.OrdinalIgnoreCase) ? "arm64" : IntPtr.Size == 8 ? "x64" : "x86";
            // ce chemin ne peut être donné qu'une fois, avant le premier appel (erreur sinon)
            if (!loaderSet) { CoreWebView2Environment.SetLoaderDllFolderPath(Path.Combine(appDir, "lib", sub)); loaderSet = true; }
            return !string.IsNullOrEmpty(CoreWebView2Environment.GetAvailableBrowserVersionString());
        }
        catch { return false; }
    }
    public static void Run(string appDir, string dataDir, int port, string token, Process server)
    {
        Application.Run(new GameTuneWindow(appDir, dataDir, port, token, server));
    }
}
