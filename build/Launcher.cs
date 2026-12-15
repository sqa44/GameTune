// GameTune - lanceur autonome (by @eyxes)
// Contient tous les fichiers de l'application en ressources, les extrait dans
// %LOCALAPPDATA%\GameTune\app\<empreinte>, démarre le moteur PowerShell puis ouvre la fenêtre (Window.cs).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("GameTune")]
[assembly: AssemblyProduct("GameTune")]
[assembly: AssemblyDescription("GameTune by @eyxes")]
[assembly: AssemblyCompany("@eyxes")]
[assembly: AssemblyCopyright("© 2026 @eyxes - licence MIT")]
[assembly: AssemblyVersion("1.2.0.0")]
[assembly: AssemblyFileVersion("1.2.0.0")]

static class Program
{
    const string Prefix = "gt/";
#if TEST
    const string Name = "GameTune-test";       // la variante d'essai ne touche pas aux fichiers de la vraie application
#else
    const string Name = "GameTune";
#endif
    static string libDir;

    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);

    [STAThread]
    static int Main(string[] args)
    {
        Application.EnableVisualStyles();                        // à faire avant la toute première fenêtre
        Application.SetCompatibleTextRenderingDefault(false);
        try
        {
            bool classic = false, passthrough = false;
            List<string> extra = new List<string>();
            foreach (string a in args)
            {
                if (passthrough) { extra.Add(a); continue; }
                if (a == "--") { passthrough = true; continue; }
                if (string.Equals(a, "/classique", StringComparison.OrdinalIgnoreCase)) classic = true;
            }

            // une seule fenêtre à la fois : un second lancement ramène la première au premier plan
            bool first = true;
            using (Mutex single = (classic || passthrough) ? null : new Mutex(true, Name + ".Fenetre", out first))
            {
                if (!first) { ShowExisting(); return 0; }

                string dataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), Name);
                string dir = Extract(Path.Combine(dataDir, "app"));
                libDir = Path.Combine(dir, "lib");
                AppDomain.CurrentDomain.AssemblyResolve += delegate (object o, ResolveEventArgs e)
                {
                    string f = Path.Combine(libDir, new AssemblyName(e.Name).Name + ".dll");
                    return File.Exists(f) ? Assembly.LoadFrom(f) : null;
                };

                if (classic) { StartScript(dir, "interface-classique.ps1", "-STA ", "", null); return 0; }
                if (passthrough) { StartScript(dir, "server.ps1", "", string.Join(" ", extra.ToArray()), null); return 0; }
                OpenWindow(dir, dataDir);
            }
            return 0;
        }
        catch (Exception ex)
        {
            MessageBox.Show("GameTune n'a pas pu démarrer :\n\n" + ex.Message, "GameTune", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    static void OpenWindow(string dir, string dataDir)
    {
        // WebView2 absent : installé automatiquement (une seule fois par PC)
        bool ok = WindowHost.RuntimeAvailable(dir);
#if TEST
        string sim = Environment.GetEnvironmentVariable("GT_TEST");      // "ok" ou "echec" : simule un PC sans WebView2
        if (sim != null) ok = false;
#endif
        if (!ok && SetupWindow.Install(libDir)) ok = WindowHost.RuntimeAvailable(dir);
#if TEST
        if (sim == "echec") ok = false;
#endif
        // pas d'internet ou installation refusée : GameTune s'ouvre quand même, via le navigateur installé
        if (!ok)
        {
            bool adm = new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator);
            StartScript(dir, "server.ps1", "", adm ? "" : "-NoElevate", null); return;
        }

        int port = PickPort();
        byte[] rnd = new byte[16];
        using (RandomNumberGenerator g = RandomNumberGenerator.Create()) g.GetBytes(rnd);
        string token = BitConverter.ToString(rnd).Replace("-", "").ToLowerInvariant();

        bool admin = new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator);
        Process server = StartScript(dir, "server.ps1", "", "-NoBrowser -Port " + port + (admin ? "" : " -NoElevate"), token);
        WindowHost.Run(dir, dataDir, port, token, server);
    }

    // toujours le même port si possible : les préférences de la page y sont rattachées
    static int PickPort()
    {
        foreach (int want in new int[] { 47650, 47651, 47652, 0 })
        {
            try
            {
                TcpListener l = new TcpListener(IPAddress.Loopback, want); l.ExclusiveAddressUse = true; l.Start();
                int port = ((IPEndPoint)l.LocalEndpoint).Port; l.Stop();
                return port;
            }
            catch (SocketException) { }
        }
        throw new Exception("Aucun port local disponible.");
    }

    static Process StartScript(string dir, string script, string psFlags, string scriptArgs, string token)
    {
        string ps = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        ProcessStartInfo psi = new ProcessStartInfo(ps, "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden " + psFlags +
            "-File \"" + Path.Combine(dir, script) + "\"" + (scriptArgs.Length > 0 ? " " + scriptArgs : ""));
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.WorkingDirectory = dir;
        if (token != null)
        {
            psi.EnvironmentVariables["GT_TOKEN"] = token;                                       // jamais visible dans la ligne de commande
            psi.EnvironmentVariables["GT_HOST_PID"] = Process.GetCurrentProcess().Id.ToString();  // le moteur s'arrête avec la fenêtre
        }
        return Process.Start(psi);
    }

    static void ShowExisting()
    {
        Process me = Process.GetCurrentProcess();
        foreach (Process p in Process.GetProcessesByName(me.ProcessName))
        {
            if (p.Id == me.Id || p.MainWindowHandle == IntPtr.Zero) continue;
            if (IsIconic(p.MainWindowHandle)) ShowWindow(p.MainWindowHandle, 9);
            SetForegroundWindow(p.MainWindowHandle);
            return;
        }
    }

    // extrait les fichiers ; ceux déjà présents sont comparés et réécrits s'ils ont été modifiés
    static string Extract(string appRoot)
    {
        Assembly asm = Assembly.GetExecutingAssembly();
        List<string> names = new List<string>();
        foreach (string n in asm.GetManifestResourceNames()) if (n.StartsWith(Prefix)) names.Add(n);
        names.Sort(StringComparer.Ordinal);

        Dictionary<string, byte[]> files = new Dictionary<string, byte[]>();
        string hash;
        using (MemoryStream all = new MemoryStream())
        {
            foreach (string n in names)
            {
                using (Stream s = asm.GetManifestResourceStream(n))
                using (MemoryStream ms = new MemoryStream())
                {
                    s.CopyTo(ms);
                    byte[] b = ms.ToArray(), nb = System.Text.Encoding.UTF8.GetBytes(n);
                    files[n] = b;
                    all.Write(nb, 0, nb.Length); all.Write(b, 0, b.Length);
                }
            }
            using (SHA256 sha = SHA256.Create())
                hash = BitConverter.ToString(sha.ComputeHash(all.ToArray())).Replace("-", "").Substring(0, 12).ToLowerInvariant();
        }

        string dir = Path.Combine(appRoot, hash);
        foreach (KeyValuePair<string, byte[]> f in files)
        {
            string target = Path.Combine(dir, f.Key.Substring(Prefix.Length).Replace('/', Path.DirectorySeparatorChar));
            if (File.Exists(target) && Same(File.ReadAllBytes(target), f.Value)) continue;
            Directory.CreateDirectory(Path.GetDirectoryName(target));
            File.WriteAllBytes(target, f.Value);
        }
        foreach (string d in Directory.GetDirectories(appRoot))
            if (!string.Equals(Path.GetFileName(d), hash, StringComparison.OrdinalIgnoreCase)) try { Directory.Delete(d, true); } catch { }
        return dir;
    }
    static bool Same(byte[] a, byte[] b)
    {
        if (a.Length != b.Length) return false;
        for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
        return true;
    }
}
