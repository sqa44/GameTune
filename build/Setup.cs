// GameTune - première ouverture sur un PC sans WebView2 (by @eyxes)
// Lance l'installateur officiel de Microsoft (embarqué, signé) et affiche l'avancement, une seule fois par PC.
using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;
using System.Windows.Forms;

sealed class SetupWindow : Form
{
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int val, int size);
    [DllImport("user32.dll")] static extern bool ReleaseCapture();
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);

    static readonly Color Accent = Color.FromArgb(69, 223, 164);
    readonly Process installer;
    readonly Timer clock = new Timer();
    readonly Stopwatch since = Stopwatch.StartNew();
    readonly Button skip = new Button();
    readonly float scale;

    /// true : l'installateur s'est terminé ; false : l'utilisateur n'a pas voulu attendre
    public bool Finished;

    SetupWindow(Process installer)
    {
        this.installer = installer;
        using (Graphics g = Graphics.FromHwnd(IntPtr.Zero)) scale = g.DpiX / 96f;
        Text = "GameTune";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        AutoScaleMode = AutoScaleMode.None;
        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(S(480), S(330));
        BackColor = Color.FromArgb(11, 16, 22);
        DoubleBuffered = true;

        skip.Text = "Ouvrir sans attendre";
        skip.FlatStyle = FlatStyle.Flat;
        skip.FlatAppearance.BorderColor = Color.FromArgb(52, 63, 74);
        skip.FlatAppearance.MouseOverBackColor = Color.FromArgb(40, 50, 60);
        skip.BackColor = Color.FromArgb(27, 35, 44);
        skip.ForeColor = Color.FromArgb(238, 242, 246);
        skip.Font = new Font("Segoe UI", 9.5f);
        skip.Size = new Size(S(172), S(36));
        skip.Location = new Point((ClientSize.Width - skip.Width) / 2, S(268));
        skip.Click += delegate { clock.Stop(); Close(); };
        Controls.Add(skip);

        clock.Interval = 16;
        clock.Tick += delegate
        {
            if (this.installer.HasExited) { clock.Stop(); Finished = true; Close(); return; }
            Invalidate(new Rectangle(0, S(228), Width, S(16)));
        };
        Shown += delegate { clock.Start(); Activate(); };
    }
    int S(float v) { return (int)Math.Round(v * scale); }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        int round = 2, border = 0x3E342A;
        DwmSetWindowAttribute(Handle, 33, ref round, 4);      // coins arrondis (Windows 11)
        DwmSetWindowAttribute(Handle, 34, ref border, 4);
    }
    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        if (e.Button == MouseButtons.Left) { ReleaseCapture(); SendMessage(Handle, 0xA1, (IntPtr)2, IntPtr.Zero); }
    }

    protected override void OnFormClosed(FormClosedEventArgs e) { clock.Dispose(); base.OnFormClosed(e); }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;

        // lumière d'ambiance, comme dans l'application
        using (GraphicsPath p = new GraphicsPath())
        {
            p.AddEllipse(S(-260), S(-330), S(720), S(640));
            using (PathGradientBrush b = new PathGradientBrush(p)) { b.CenterColor = Color.FromArgb(95, 43, 168, 122); b.SurroundColors = new Color[] { Color.Transparent }; g.FillPath(b, p); }
        }

        // symbole (mêmes coordonnées que logo\symbole-vert.svg, dessiné dans un carré de 96)
        float k = S(60) / 96f, ox = (ClientSize.Width - S(60)) / 2f, oy = S(40);
        float[] xy = { 46, 13.2f, 16.8f, 30, 16.8f, 66, 48, 84, 79.2f, 66, 79.2f, 48, 46, 48, 67, 14 };
        PointF[] pts = new PointF[xy.Length / 2];
        for (int i = 0; i < pts.Length; i++) pts[i] = new PointF(ox + xy[i * 2] * k, oy + xy[i * 2 + 1] * k);
        using (Pen pen = new Pen(Accent, 11 * k)) { pen.LineJoin = LineJoin.Round; pen.StartCap = pen.EndCap = LineCap.Round; g.DrawLines(pen, pts); }

        Center("Préparation de GameTune", 15f, FontStyle.Bold, Color.FromArgb(238, 242, 246), g, 118, 34);
        Center("Installation de WebView2, un composant gratuit de Microsoft.\nUne seule fois sur ce PC, environ 1 à 3 minutes.", 9.75f, FontStyle.Regular, Color.FromArgb(177, 188, 199), g, 158, 50);

        // barre d'activité
        Rectangle bar = new Rectangle(S(90), S(234), ClientSize.Width - S(180), Math.Max(3, S(4)));
        using (SolidBrush b = new SolidBrush(Color.FromArgb(36, 45, 54))) g.FillRectangle(b, bar);
        double t = since.Elapsed.TotalSeconds / 1.5 % 1, ease = t < .5 ? 2 * t * t : 1 - Math.Pow(-2 * t + 2, 2) / 2;
        int w = bar.Width * 2 / 5, x = bar.X - w + (int)((bar.Width + w) * ease);
        Rectangle run = Rectangle.Intersect(bar, new Rectangle(x, bar.Y, w, bar.Height));
        if (run.Width > 0) using (SolidBrush b = new SolidBrush(Accent)) g.FillRectangle(b, run);
    }
    void Center(string s, float size, FontStyle st, Color c, Graphics g, int y, int h)
    {
        using (Font f = new Font("Segoe UI", size, st))
            TextRenderer.DrawText(g, s, f, new Rectangle(0, S(y), ClientSize.Width, S(h)), c, TextFormatFlags.HorizontalCenter | TextFormatFlags.Top | TextFormatFlags.NoPrefix);
    }

    /// Installe WebView2. Renvoie false si ce n'est pas possible maintenant (GameTune s'ouvre alors via le navigateur).
    public static bool Install(string libDir)
    {
        string exe = Path.Combine(libDir, "MicrosoftEdgeWebview2Setup.exe"), args = "/silent /install";
#if TEST
        exe = Path.Combine(Environment.SystemDirectory, "ping.exe"); args = "-n 9 127.0.0.1";     // essai : rien n'est installé
#else
        if (!NetworkInterface.GetIsNetworkAvailable()) return false;                              // le composant vient des serveurs de Microsoft
#endif
        if (!File.Exists(exe)) return false;
        ProcessStartInfo psi = new ProcessStartInfo(exe, args);
        psi.UseShellExecute = false; psi.CreateNoWindow = true;
        using (Process p = Process.Start(psi))
        using (SetupWindow w = new SetupWindow(p)) { Application.Run(w); return w.Finished; }
    }
}
