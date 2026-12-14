# GameTune - pages Santé, Applications et Stockage (100 % hors ligne)

# ================================================================ CHARGE EN DIRECT
# Mesurée par un fil d'arrière-plan, sans WMI : la page obtient la valeur aussitôt et ne bloque plus le reste.
function Start-GTLoad([int]$Port, [string]$Token) {
    if (-not ('GTLoad' -as [type])) { Add-Type -ReferencedAssemblies System -TypeDefinition @'
using System;
using System.Collections;
using System.Diagnostics;
using System.Globalization;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
public static class GTLoad {
    // répond seul sur /live/, même quand le serveur principal est occupé par une longue analyse
    public static void Serve(int port, string token) {
        HttpListener l = new HttpListener(); l.Prefixes.Add("http://localhost:" + port + "/live/"); l.Start();
        Thread t = new Thread(delegate () {
            while (true) {
                try {
                    HttpListenerContext c = l.GetContext(); HttpListenerResponse r = c.Response; string j = "{}";
                    bool ok = IPAddress.IsLoopback(c.Request.RemoteEndPoint.Address) && c.Request.Headers["Host"] == "localhost:" + port && c.Request.Headers["X-GT-Token"] == token;
                    if (!ok) r.StatusCode = 403;
                    else { Ask(); j = string.Format(CultureInfo.InvariantCulture, "{{\"Ready\":{0},\"Cpu\":{1},\"Gpu\":{2},\"Ram\":{3},\"RamUsed\":{4:0.0},\"RamTotal\":{5:0.0}}}", ready ? "true" : "false", Cpu, Gpu < 0 ? "null" : Gpu.ToString(), Ram, RamUsed, RamTotal); }
                    byte[] b = Encoding.UTF8.GetBytes(j); r.ContentType = "application/json"; r.Headers["Cache-Control"] = "no-store"; r.ContentLength64 = b.Length; r.OutputStream.Write(b, 0, b.Length); r.Close();
                } catch (HttpListenerException) { } catch (ObjectDisposedException) { return; } catch { }
            }
        });
        t.IsBackground = true; t.Start();
    }
    static volatile bool ready; static int rounds;
    [StructLayout(LayoutKind.Sequential)] class MEM { public uint Len = 64, Pct; public ulong Tot, Free, a, b, c, d, e; }
    [DllImport("kernel32.dll")] static extern bool GlobalMemoryStatusEx([In, Out] MEM m);
    [DllImport("kernel32.dll")] static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
    public static volatile int Cpu, Gpu = -1; public static double RamUsed, RamTotal; public static volatile int Ram;
    static long asked; static bool on;
    public static void Ask() { Interlocked.Exchange(ref asked, DateTime.UtcNow.Ticks); }
    public static void Start() {
        if (on) return; on = true; Ask(); Sample(null);
        Thread t = new Thread(Loop); t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Start();
    }
    static long i0, k0, u0; static Hashtable g0;
    static void Sample(PerformanceCounterCategory cat) {
        long i, k, u; GetSystemTimes(out i, out k, out u);
        long all = (k - k0) + (u - u0); if (k0 != 0 && all > 0) Cpu = (int)Math.Round(100.0 * (all - (i - i0)) / all); i0 = i; k0 = k; u0 = u;
        MEM m = new MEM(); GlobalMemoryStatusEx(m); Ram = (int)m.Pct; RamTotal = m.Tot / 1073741824.0; RamUsed = (m.Tot - m.Free) / 1073741824.0;
        if (cat == null) return;
        Hashtable now = new Hashtable();
        InstanceDataCollection d = cat.ReadCategory()["Utilization Percentage"]; float sum = 0;
        foreach (InstanceData x in d.Values) {
            if (!x.InstanceName.EndsWith("engtype_3D", StringComparison.OrdinalIgnoreCase)) continue;
            now[x.InstanceName] = x.Sample;
            if (g0 != null && g0.ContainsKey(x.InstanceName)) sum += CounterSample.Calculate((CounterSample)g0[x.InstanceName], x.Sample);
        }
        if (g0 != null) Gpu = Math.Min(100, (int)Math.Round(sum)); g0 = now;
    }
    static void Loop() {
        PerformanceCounterCategory cat = null;
        try { if (PerformanceCounterCategory.Exists("GPU Engine")) cat = new PerformanceCounterCategory("GPU Engine"); } catch { }
        while (true) {
            // fenêtre cachée : plus personne ne demande, on ne mesure plus rien
            if (DateTime.UtcNow.Ticks - Interlocked.Read(ref asked) < TimeSpan.TicksPerSecond * 10) { try { Sample(cat); } catch { cat = null; Gpu = -1; } if (++rounds >= 2) ready = true; } else { g0 = null; }
            Thread.Sleep(rounds < 2 ? 400 : 1000);
        }
    }
}
'@ }
    [GTLoad]::Start(); [GTLoad]::Serve($Port, $Token)
}

# ================================================================ SANTÉ (lecture seule)
function Get-GTEvents([hashtable]$Filter, [int]$Max = 300) { try { @(Get-WinEvent -FilterHashtable $Filter -MaxEvents $Max -ErrorAction Stop) } catch { @() } }
function New-Check([string]$Id, [string]$Title, [string]$Icon, [string]$State, [string]$Summary, [string]$Advice = '', $Rows = @(), [string]$Tool = '', [string]$ToolLabel = '') {
    [pscustomobject]@{ Id = $Id; Title = $Title; Icon = $Icon; State = $State; Summary = $Summary; Advice = $Advice; Rows = @($Rows); Tool = $Tool; ToolLabel = $ToolLabel }
}
function KV($k, $v) { [pscustomobject]@{ k = "$k"; v = "$v" } }
function Plural([int]$n, [string]$one, [string]$many) { if ($n -gt 1) { "$n $many" } else { "$n $one" } }

function Get-HealthDisks {
    $rows = @(); $state = 'ok'; $bits = @(); $advice = ''; $noCounter = $false
    foreach ($d in @(Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.BusType -notin 'USB', 'SD', 'File Backed Virtual', 'Virtual' })) {
        $name = "$($d.FriendlyName)".Trim(); $c = $null
        try { $c = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch {}
        $rows += KV $name ('{0}, {1:N0} Go, {2}' -f $d.MediaType, ($d.Size / 1GB), $(if ($d.HealthStatus -eq 'Healthy') { 'état sain' } else { "état : $($d.HealthStatus)" }))
        if ($d.HealthStatus -ne 'Healthy') { $state = 'bad'; $bits += "$name signale un problème"; $advice = 'Sauvegarde tes fichiers importants dès maintenant : un disque dans cet état peut lâcher sans prévenir.' }
        if (-not $c) { $noCounter = $true; continue }
        if ($null -ne $c.Wear -and $d.MediaType -ne 'HDD') {
            $rows += KV 'Usure' "$($c.Wear) %"
            if ($c.Wear -ge 80 -and $state -ne 'bad') { $state = 'warn'; $bits += "$name est usé à $($c.Wear) %"; $advice = 'Le SSD approche de la fin de sa durée de vie prévue. Prévois son remplacement et garde une sauvegarde.' }
            elseif ($state -eq 'ok') { $bits += "usure $($c.Wear) %" }
        }
        if ($c.Temperature -gt 0) { $rows += KV 'Température' "$($c.Temperature) °C"; if ($c.Temperature -ge 70 -and $state -eq 'ok') { $state = 'warn'; $bits += "$name chauffe ($($c.Temperature) °C)"; $advice = 'Un SSD trop chaud ralentit tout seul. Vérifie la ventilation du PC.' } }
        if ($c.PowerOnHours -gt 0) { $rows += KV 'Durée de fonctionnement' ('{0:N0} h' -f $c.PowerOnHours) }
        $err = [long]$c.ReadErrorsUncorrected + [long]$c.WriteErrorsUncorrected
        if ($err -gt 0) { $rows += KV 'Erreurs non corrigées' $err; if ($state -eq 'ok') { $state = 'warn'; $bits += (Plural $err 'erreur non corrigée' 'erreurs non corrigées'); $advice = 'Des données n''ont pas pu être lues ou écrites. Garde une sauvegarde et surveille ce chiffre.' } }
    }
    if (-not $rows) { return New-Check 'disk' 'Disques' 'disk' 'info' 'Aucune information disponible.' }
    if ($noCounter -and $state -eq 'ok') { $advice = 'L''usure et la température ne sont pas lisibles pour ce disque (ou sans les droits administrateur).' }
    $sum = if ($state -eq 'ok') { 'En bon état' + $(if ($bits) { ', ' + ($bits -join ', ') } else { '' }) } else { ($bits -join ', ') }
    New-Check 'disk' 'Disques' 'disk' $state $sum $advice $rows
}
function Get-HealthSpace {
    $rows = @(); $state = 'ok'; $low = @()
    foreach ($v in @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveType -eq 'Fixed' -and $_.DriveLetter -and $_.Size -gt 1GB })) {
        $p = $v.SizeRemaining / $v.Size * 100
        $rows += KV "Disque $($v.DriveLetter):" ('{0:N0} Go libres sur {1:N0} Go ({2:N0} %)' -f ($v.SizeRemaining / 1GB), ($v.Size / 1GB), $p)
        if ($p -lt 5) { $state = 'bad'; $low += "$($v.DriveLetter):" } elseif ($p -lt 12) { if ($state -ne 'bad') { $state = 'warn' }; $low += "$($v.DriveLetter):" }
    }
    $sum = if ($low) { "Presque plein : $($low -join ', ')" } else { 'Assez d''espace libre' }
    New-Check 'space' 'Espace libre' 'folder' $state $sum $(if ($low) { 'Un disque presque plein ralentit Windows et les mises à jour des jeux. Regarde ce qui prend de la place.' } else { '' }) $rows 'page:storage' 'Voir le stockage'
}
function Get-HealthBattery {
    if (-not (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)) { return $null }
    $f = Join-Path $env:TEMP "gt_batterie_$PID.xml"
    try {
        $null = powercfg /batteryreport /xml /output $f /duration 1
        $b = @(([xml](Get-Content -LiteralPath $f -Raw -Encoding UTF8)).BatteryReport.Batteries.Battery)[0]
        $design = [long]$b.DesignCapacity; $full = [long]$b.FullChargeCapacity
        if ($design -le 0 -or $full -le 0) { throw 'illisible' }
        $h = [math]::Min(100, [math]::Round($full / $design * 100))
        $rows = @((KV 'Capacité d''origine' ('{0:N1} Wh' -f ($design / 1000))), (KV 'Capacité actuelle' ('{0:N1} Wh' -f ($full / 1000))))
        if ([int]$b.CycleCount -gt 0) { $rows += KV 'Cycles de charge' $b.CycleCount }
        $state = if ($h -lt 50) { 'bad' } elseif ($h -lt 75) { 'warn' } else { 'ok' }
        New-Check 'battery' 'Batterie' 'battery' $state "Elle garde $h % de sa capacité d'origine" $(if ($state -ne 'ok') { 'L''autonomie a bien baissé. Sans effet sur les performances quand le PC est branché.' } else { '' }) $rows
    } catch { New-Check 'battery' 'Batterie' 'battery' 'info' 'Usure illisible sur ce PC.' }
    finally { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
}
function Get-HealthCrashes {
    $since = (Get-Date).AddDays(-30); $rows = @()
    $bsod = @(Get-GTEvents @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001; StartTime = $since })
    $cut = @(Get-GTEvents @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = $since })
    foreach ($e in ($bsod | Select-Object -First 5)) { $code = [regex]::Match($e.Message, '0x[0-9a-fA-F]{8}').Value; $rows += KV $e.TimeCreated.ToString('dd/MM/yyyy HH:mm') "Écran bleu $code" }
    foreach ($e in ($cut | Select-Object -First 5)) { $rows += KV $e.TimeCreated.ToString('dd/MM/yyyy HH:mm') 'Arrêt brutal (coupure, blocage ou bouton maintenu)' }
    $n = [math]::Max($cut.Count, $bsod.Count)
    $state = if ($n -eq 0) { 'ok' } elseif ($n -lt 3) { 'warn' } else { 'bad' }
    $sum = if ($n -eq 0) { 'Aucun en 30 jours' } else { @($(if ($bsod.Count) { Plural $bsod.Count 'écran bleu' 'écrans bleus' }), $(if ($cut.Count) { Plural $cut.Count 'arrêt brutal' 'arrêts brutaux' }) | Where-Object { $_ }) -join ' et ' ; }
    if ($n -gt 0) { $sum += ' en 30 jours' }
    New-Check 'crash' 'Plantages de Windows' 'alert' $state $sum $(if ($n -gt 0) { 'Si ça se répète, regarde d''abord les pilotes, la température et la mémoire. Le moniteur de fiabilité montre ce qui a changé juste avant.' } else { '' }) $rows 'reliability' 'Moniteur de fiabilité'
}
function Get-HealthHardware {
    $since = (Get-Date).AddDays(-30); $rows = @(); $bits = @(); $state = 'ok'; $advice = @()
    $whea = @(Get-GTEvents @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger'; Level = 1, 2, 3; StartTime = $since })
    $tdr = @(Get-GTEvents @{ LogName = 'System'; ProviderName = 'Display'; Id = 4101; StartTime = $since })
    if ($whea.Count) {
        $state = if (@($whea | Where-Object { $_.Level -le 2 }).Count) { 'bad' } else { 'warn' }
        $bits += (Plural $whea.Count 'erreur matérielle' 'erreurs matérielles'); $rows += KV 'Erreurs matérielles (WHEA)' "$($whea.Count), la dernière le $($whea[0].TimeCreated.ToString('dd/MM/yyyy'))"
        $advice += 'Le processeur, la mémoire ou une carte a signalé des erreurs : un overclocking instable en est souvent la cause.'
    }
    if ($tdr.Count) {
        if ($state -eq 'ok') { $state = 'warn' }
        $bits += "$(Plural $tdr.Count 'plantage' 'plantages') du pilote graphique"; $rows += KV 'Pilote graphique relancé' "$($tdr.Count) fois, la dernière le $($tdr[0].TimeCreated.ToString('dd/MM/yyyy'))"
        $advice += 'Le pilote graphique s''est bloqué puis relancé : mets-le à jour, et retire tout overclocking de la carte graphique.'
    }
    New-Check 'hardware' 'Erreurs matérielles' 'cpu' $state $(if ($bits) { ($bits -join ', ') + ' en 30 jours' } else { 'Aucune en 30 jours' }) ($advice -join ' ') $rows
}
function Get-HealthApps {
    $ev = @(Get-GTEvents @{ LogName = 'Application'; ProviderName = 'Application Error'; Id = 1000; StartTime = (Get-Date).AddDays(-30) } 500)
    $g = @($ev | Group-Object { "$($_.Properties[0].Value)" } | Sort-Object Count -Descending)
    $rows = @($g | Select-Object -First 6 | ForEach-Object { KV $_.Name "$(Plural $_.Count 'plantage' 'plantages'), le dernier le $($_.Group[0].TimeCreated.ToString('dd/MM/yyyy'))" })
    $top = if ($g) { $g[0] } else { $null }
    if (-not $top) { return New-Check 'apps' 'Plantages d''applications' 'games' 'ok' 'Aucun en 30 jours' }
    $state = if ($top.Count -ge 5) { 'warn' } else { 'ok' }
    New-Check 'apps' 'Plantages d''applications' 'games' $state $(if ($state -eq 'warn') { "$($top.Name) a planté $($top.Count) fois en 30 jours" } else { "$(Plural $ev.Count 'plantage isolé' 'plantages isolés') en 30 jours" }) $(if ($state -eq 'warn') { 'Mets-la à jour, réinstalle-la, ou désinstalle-la si tu ne t''en sers pas.' } else { '' }) $rows $(if ($state -eq 'warn') { 'page:apps' } else { 'reliability' }) $(if ($state -eq 'warn') { 'Voir les applications' } else { 'Moniteur de fiabilité' })
}
$script:PnpCodes = @{ 1 = 'mal configuré'; 10 = 'ne démarre pas'; 12 = 'conflit de ressources'; 14 = 'redémarrage nécessaire'; 18 = 'pilote à réinstaller'; 19 = 'registre endommagé'; 24 = 'absent ou défaillant'; 28 = 'aucun pilote installé'; 31 = 'pilote mal chargé'; 32 = 'pilote désactivé'; 37 = 'échec du pilote'; 39 = 'pilote endommagé'; 43 = 'arrêté après un problème'; 48 = 'pilote bloqué par Windows'; 52 = 'pilote non signé' }
function Get-HealthDrivers {
    $bad = @(Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0' -ErrorAction SilentlyContinue | Where-Object { $_.ConfigManagerErrorCode -notin 22, 45 })
    $rows = @($bad | Select-Object -First 10 | ForEach-Object { $c = [int]$_.ConfigManagerErrorCode; KV $(if ($_.Name) { $_.Name } else { 'Périphérique inconnu' }) "$(if ($script:PnpCodes[$c]) { $script:PnpCodes[$c] } else { 'en erreur' }) (code $c)" })
    New-Check 'drivers' 'Pilotes et périphériques' 'board' $(if ($bad) { 'warn' } else { 'ok' }) $(if ($bad) { "$(Plural $bad.Count 'périphérique' 'périphériques') en erreur" } else { 'Tous fonctionnent' }) $(if ($bad) { 'Installe le pilote depuis le site du fabricant du PC ou de la carte concernée.' } else { '' }) $rows 'devices' 'Gestionnaire de périphériques'
}
function Get-HealthMemory {
    $os = Get-CimInstance Win32_OperatingSystem; $mods = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
    $slots = (Get-CimInstance Win32_PhysicalMemoryArray -ErrorAction SilentlyContinue | Measure-Object MemoryDevices -Sum).Sum
    $used = [math]::Round(100 - $os.FreePhysicalMemory / $os.TotalVisibleMemorySize * 100); $gb = [math]::Round($os.TotalVisibleMemorySize / 1MB)
    $rows = @((KV 'Utilisation actuelle' "$used %"), (KV 'Barrettes' "$($mods.Count)$(if ($slots) { " sur $slots emplacements" })"))
    $state = 'ok'; $sum = "$gb Go, utilisée à $used %"; $advice = ''
    if ($used -ge 90) { $state = 'warn'; $sum = "Presque pleine : $used %"; $advice = 'Ferme des applications avant de jouer : quand la mémoire est pleine, les jeux saccadent.' }
    elseif ($gb -lt 8) { $state = 'warn'; $advice = 'Moins de 8 Go : c''est juste pour les jeux récents.' }
    elseif ($mods.Count -eq 1 -and $slots -gt 1) { $state = 'info'; $sum += ', une seule barrette'; $advice = "Une deuxième barrette identique activerait le double canal, ce qui aide nettement les cartes graphiques intégrées au processeur. Vérifie d'abord qu'un emplacement est bien accessible dans ton PC." }
    New-Check 'memory' 'Mémoire' 'ram' $state $sum $advice $rows
}
function Get-HealthUptime {
    $os = Get-CimInstance Win32_OperatingSystem; $up = (Get-Date) - $os.LastBootUpTime; $d = [math]::Floor($up.TotalDays)
    $pend = (Test-RegKey 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or (Test-RegKey 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
    $rows = @((KV 'Démarré le' $os.LastBootUpTime.ToString('dd/MM/yyyy HH:mm')), (KV 'Mise à jour en attente' $(if ($pend) { 'Oui' } else { 'Non' })))
    $sum = if ($d -ge 1) { "Allumé depuis $(Plural $d 'jour' 'jours')" } else { 'Redémarré il y a moins d''un jour' }
    if ($pend) { return New-Check 'uptime' 'Redémarrage' 'startup' 'warn' 'Une mise à jour attend un redémarrage' 'Enregistre ton travail puis redémarre le PC.' $rows }
    if ($d -ge 7) { return New-Check 'uptime' 'Redémarrage' 'startup' 'warn' $sum 'Utilise « Redémarrer » et pas « Arrêter » : avec le démarrage rapide, Windows ne repart pas vraiment de zéro après un arrêt.' $rows }
    New-Check 'uptime' 'Redémarrage' 'startup' 'ok' $sum '' $rows
}
function Get-HealthReport {
    $out = @()
    foreach ($f in 'Get-HealthDisks', 'Get-HealthSpace', 'Get-HealthMemory', 'Get-HealthBattery', 'Get-HealthCrashes', 'Get-HealthHardware', 'Get-HealthApps', 'Get-HealthDrivers', 'Get-HealthUptime') {
        try { $r = & $f; if ($r) { $out += $r } } catch { Write-GTLog "Santé : $f - $($_.Exception.Message)" }
    }
    return , $out
}

# ================================================================ APPLICATIONS
# Jamais proposés : composants de Windows, Store, pilotes, services Xbox utilisés par les jeux, bibliothèques communes
$script:AppxHidden = '^(Microsoft\.(WindowsStore|StorePurchaseApp|DesktopAppInstaller|SecHealthUI|Xbox\.|XboxIdentityProvider|XboxGameCallableUI|GamingApp|GamingOverlay|GamingServices|XboxGamingOverlay|XboxSpeechToTextOverlay|VCLibs|NET\.|UI\.|WindowsAppRuntime|WinAppRuntime|MicrosoftEdge|Edge|Services\.|HEIF|HEVC|AV1|VP9|WebMedia|WebpImage|RawImage|MPEG2|AVCEncoder|LanguageExperience|Winget|WindowsTerminal)|MicrosoftWindows\.|Windows\.|NVIDIACorp|AdvancedMicroDevices|AppUp\.Intel|RealtekSemiconductor|Dolby|DTSInc|SynapticsIncorporated|ELANMicro)'
$script:WinHidden = '(?i)Visual C\+\+|\.NET (Framework|Runtime|Desktop|Host|Core)|Windows Desktop Runtime|ASP\.NET|WebView2|Microsoft Edge|Update Helper|Windows SDK|Windows Software Development|DirectX|Vulkan Run|OpenAL|PhysX|NVIDIA|AMD (Software|Chipset|Ryzen|Settings|Install)|Radeon|Intel\(R\)|Intel® |Realtek|Synaptics|Chipset|Driver|Pilote|PawnIO|GameInput|^Xbox Service$|Application Compatibility|Maintenance Service|Meeting Add-in|Windows PC Health|Microsoft Update Health|^KB\d+'
# Souvent préinstallées et rarement utiles. Simple suggestion : rien n'est coché d'avance.
$script:AppSuggest = @(
    @{ M = '^Microsoft\.(BingNews|BingWeather|BingFinance|BingSports|BingTravel|News|GetHelp|Getstarted|MicrosoftSolitaireCollection|MixedReality|People|WindowsFeedbackHub|MicrosoftOfficeHub|Microsoft3DViewer|Print3D|3DBuilder|SkypeApp|Wallet|OneConnect|Messaging|ZuneVideo|WindowsMaps|PowerAutomateDesktop|Office\.OneNote|Advertising)|^Clipchamp|^Microsoft\.Windows\.DevHome|^MicrosoftCorporationII\.(QuickAssist|MicrosoftFamily)'; Why = 'Préinstallée par Windows' }
    @{ M = '(?i)king\.com|CandyCrush|BubbleWitch|MarchofEmpires|HiddenCity|Royal.?Revolt|Asphalt|Disney|TikTok|Facebook|Instagram|AmazonVideo|PrimeVideo|LinkedIn|Booking|ExpressVPN|McAfee|Norton|WildTangent|Dropbox.*(Promo|OEM)|Keeper|DuolingoPromo|Evernote.*Promo|App ?Explorer|GoTrust|Forge of Empires'; Why = 'Promotionnelle' }
    @{ M = '(?i)^AcerIncorporated\.(?!.*(Voice|Sense|QuickAccess|CareCenter|Nitro|Predator))|^Acer (Jumpstart|Collection|Portal|Product Registration|UEIP)|^User Experience Improvement Program|^HP (Audio Switch|JumpStart|Documentation|Connection Optimizer|Wolf|Sure|Smart)|HPJumpStart|AD2F1837\.(HPPrivacy|HPQuickDrop|HPSupportAssistant|HPSystemEvent|HPEasyClean|myHP)|^Dell (Digital Delivery|Mobile Connect|Customer Connect|Product Registration)|DellInc\.(Dell.*(Delivery|Connect)|PartnerPromo)|LenovoCompanion|^Lenovo (Welcome|Now|Utility)|E046963F\.|ASUS (GIFTBOX|Hello)|MSI (App Player|Help Desk)'; Why = 'Préinstallée par le fabricant' }
)
function Get-AppWhy([string]$Key, [string]$Name, [string]$Publisher) {
    if ($Name -match 'VPN|Antivirus|Security' -and $Publisher -match '^(Acer|HP|Dell|Lenovo|ASUS|MSI)') { return 'Promotionnelle' }     # version offerte par le fabricant
    foreach ($s in $script:AppSuggest) { if ($Key -match $s.M -or $Name -match $s.M) { return $s.Why } }
    return ''
}

function Get-GTApps {
    $ProgressPreference = 'SilentlyContinue'
    $list = New-Object System.Collections.Generic.List[object]; $hidden = 0
    # --- applis Windows (Store) : seulement celles visibles dans le menu Démarrer
    $start = @{}
    try { foreach ($a in (Get-StartApps)) { if ($a.AppID -match '^([^!\\]+)!') { if (-not $start.ContainsKey($Matches[1])) { $start[$Matches[1]] = $a.Name } } } } catch {}
    foreach ($p in @(Get-AppxPackage -ErrorAction SilentlyContinue)) {
        if ($p.IsFramework -or $p.IsResourcePackage -or $p.IsBundle) { continue }
        if ($p.NonRemovable -or "$($p.SignatureKind)" -eq 'System' -or $p.Name -match $script:AppxHidden -or -not $start.ContainsKey($p.PackageFamilyName)) { $hidden++; continue }
        if (@($list | Where-Object { $_.Id -eq "appx:$($p.PackageFamilyName)" }).Count) { continue }      # une autre version est déjà listée
        $pub = ''; $logo = ''
        try {
            $m = [xml](Get-Content -LiteralPath (Join-Path $p.InstallLocation 'AppxManifest.xml') -Raw -Encoding UTF8 -ErrorAction Stop)
            $pub = "$($m.Package.Properties.PublisherDisplayName)"; $logo = "$($m.Package.Properties.Logo)"
        } catch {}
        if (-not $pub -or $pub -like 'ms-resource*') { $pub = [regex]::Match("$($p.Publisher)", '(?:^|,\s*)O="?([^",]+)').Groups[1].Value }
        $n = $start[$p.PackageFamilyName]
        $list.Add([pscustomobject]@{ Id = "appx:$($p.PackageFamilyName)"; Kind = 'store'; Name = $n; Publisher = $pub; Size = 0; Date = ''; Why = (Get-AppWhy $p.Name $n)
                Full = $p.PackageFullName; IconSrc = $(if ($logo) { Join-Path $p.InstallLocation $logo } else { '' }); Cmd = ''; Reg = '' })
    }
    # --- programmes classiques
    $seen = @{}
    foreach ($root in 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall') {
        foreach ($k in (Get-RegSubKeys $root)) {
            $r = "$root\$k"; $n = "$((Get-RegValue $r 'DisplayName').Value)".Trim(); $cmd = "$((Get-RegValue $r 'UninstallString').Value)"
            if (-not $n -or -not $cmd -or (Get-RegValue $r 'SystemComponent').Value -eq 1 -or (Get-RegValue $r 'ParentKeyName').Value -or (Get-RegValue $r 'ReleaseType').Value -match 'Update|Hotfix') { continue }
            if ($n -match $script:WinHidden) { $hidden++; continue }
            if ($seen.ContainsKey($n)) { continue }; $seen[$n] = 1
            $dt = "$((Get-RegValue $r 'InstallDate').Value)"; $dt = if ($dt -match '^(\d{4})(\d\d)(\d\d)$') { "$($Matches[3])/$($Matches[2])/$($Matches[1])" } else { '' }
            $list.Add([pscustomobject]@{ Id = "win:$r"; Kind = 'program'; Name = $n; Publisher = "$((Get-RegValue $r 'Publisher').Value)"; Size = [long]((Get-RegValue $r 'EstimatedSize').Value) * 1KB; Date = $dt; Why = (Get-AppWhy $n $n "$((Get-RegValue $r 'Publisher').Value)")
                    Full = ''; IconSrc = [Environment]::ExpandEnvironmentVariables("$((Get-RegValue $r 'DisplayIcon').Value)"); Cmd = $cmd; Reg = $r })
        }
    }
    [pscustomobject]@{ Apps = @($list | Sort-Object Name); Hidden = $hidden }
}
# Découpe la commande de désinstallation enregistrée par le programme en (exécutable, arguments)
function Resolve-UninstallCommand([string]$Cmd) {
    $c = [Environment]::ExpandEnvironmentVariables($Cmd).Trim()
    if ($c -match '(?i)msiexec' -and $c -match '\{[0-9A-Fa-f-]{36}\}') { return [pscustomobject]@{ Exe = (Join-Path ([Environment]::SystemDirectory) 'msiexec.exe'); Args = "/X$($Matches[0])" } }
    if ($c -match '^"([^"]+)"\s*(.*)$') { return [pscustomobject]@{ Exe = $Matches[1]; Args = $Matches[2] } }
    if ($c -match '(?i)^(.+?\.(?:exe|cmd|bat))(?:\s+(.*))?$') { return [pscustomobject]@{ Exe = $Matches[1]; Args = "$($Matches[2])" } }
    return $null
}
function Remove-GTApp($App) {
    if ($App.Kind -eq 'store') {
        $ProgressPreference = 'SilentlyContinue'
        Remove-AppxPackage -Package $App.Full -ErrorAction Stop
        $fam = $App.Id.Substring(5)
        if (Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.PackageFamilyName -eq $fam }) { throw 'Windows n''a pas retiré cette application.' }
        Write-GTLog "Application désinstallée : $($App.Name)"
        return [pscustomobject]@{ Done = $true }
    }
    $u = Resolve-UninstallCommand $App.Cmd
    if (-not $u -or -not (Get-Command $u.Exe -ErrorAction SilentlyContinue)) { throw 'Désinstallateur introuvable. Passe par Paramètres > Applications.' }
    $a = @{ FilePath = $u.Exe }; if ($u.Args) { $a.ArgumentList = $u.Args }
    Start-Process @a -ErrorAction Stop
    Write-GTLog "Désinstallateur ouvert : $($App.Name)"
    [pscustomobject]@{ Done = $false }
}
function Test-GTAppPresent($App) {
    if ($App.Kind -eq 'store') { $fam = $App.Id.Substring(5); return [bool](Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.PackageFamilyName -eq $fam }) }
    return [bool](Get-RegValue $App.Reg 'DisplayName').Value
}
function Get-GTAppIcon($App) {
    $src = $App.IconSrc; if (-not $src) { return $null }
    try {
        if ($App.Kind -eq 'store') {
            $dir = Split-Path $src; $base = [IO.Path]::GetFileNameWithoutExtension($src)
            $f = @(Get-ChildItem -LiteralPath $dir -Filter "$base*.png" -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch 'contrast|altform' })
            $pick = $f | Where-Object { $_.Name -match 'scale-200' } | Select-Object -First 1
            if (-not $pick) { $pick = $f | Sort-Object Length | Select-Object -Last 1 }
            if ($pick -and $pick.Length -lt 400KB) { return [IO.File]::ReadAllBytes($pick.FullName) }
            return $null
        }
        $path = ($src -replace ',\s*-?\d+$', '').Trim('"', ' ')
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
        $ic = if ($path -match '\.ico$') { New-Object Drawing.Icon($path, 48, 48) } else { [Drawing.Icon]::ExtractAssociatedIcon($path) }
        $ms = New-Object IO.MemoryStream; $ic.ToBitmap().Save($ms, [Drawing.Imaging.ImageFormat]::Png); return $ms.ToArray()
    } catch { return $null }
}

# ================================================================ STOCKAGE (lecture seule)
function Initialize-GTScan {
    if ('GTScan' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;

// Mesure la taille des dossiers en arrière-plan. Ne lit que les noms et les tailles, ne modifie rien.
public class GTScan {
    public class Node { public string Name; public long Size; public int Files; public bool IsFile; public List<Node> Kids; }
    public class Big { public string Path; public long Size; public DateTime Date; }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct FIND { public uint Attr; public uint cL, cH, aL, aH, wL, wH; public uint SizeH, SizeL, Tag, R1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string Alt; }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr FindFirstFileExW(string p, int level, out FIND f, int op, IntPtr filter, int flags);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool FindNextFileW(IntPtr h, out FIND f);
    [DllImport("kernel32.dll")] static extern bool FindClose(IntPtr h);

    const long KeepFile = 10L << 20, KeepBig = 100L << 20, KeepKids = 1L << 20;
    long bytes; int files, denied; volatile bool cancel, done; volatile string now = "";
    readonly List<Big> big = new List<Big>();
    public string RootPath; public Node Root;
    public long Bytes { get { return Interlocked.Read(ref bytes); } }
    public int Files { get { return files; } }
    public int Denied { get { return denied; } }
    public bool Done { get { return done; } }
    public string Now { get { return now; } }
    public void Cancel() { cancel = true; }

    public void Start(string root) {
        RootPath = root.TrimEnd('\\') + "\\";
        Thread t = new Thread(delegate () {
            try {
                Node r = new Node { Name = RootPath }; List<Node> dirs = new List<Node>();
                r.Kids = List(RootPath, r, dirs);
                foreach (Node d in dirs) r.Kids.Add(d);
                Parallel.ForEach(dirs, new ParallelOptions { MaxDegreeOfParallelism = 4 }, delegate (Node d) { if (!cancel) { now = RootPath + d.Name; Walk(RootPath + d.Name + "\\", d); } });
                foreach (Node d in dirs) { r.Size += d.Size; r.Files += d.Files; }
                Trim(r); Root = r;
                lock (big) { big.Sort(delegate (Big a, Big b) { return b.Size.CompareTo(a.Size); }); if (big.Count > Max) big.RemoveRange(Max, big.Count - Max); }
            } catch { }
            done = true; GC.Collect();
        });
        t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Start();
    }
    static int BySize(Node a, Node b) { return b.Size.CompareTo(a.Size); }
    // la page montre 60 éléments par dossier : le reste est compté dans « Le reste », inutile de le garder en mémoire
    static void Trim(Node n) {
        n.Kids.Sort(BySize);
        if (n.Kids.Count > Max) n.Kids.RemoveRange(Max, n.Kids.Count - Max);
        n.Kids.TrimExcess();
    }
    public const int Max = 60;

    void Walk(string path, Node n) {
        List<Node> dirs = new List<Node>(); n.Kids = List(path, n, dirs);
        foreach (Node d in dirs) { if (cancel) return; Walk(path + d.Name + "\\", d); n.Size += d.Size; n.Files += d.Files; if (d.Size > 0) n.Kids.Add(d); }
        if (n.Size < KeepKids) n.Kids = null; else Trim(n);
    }
    // ajoute la taille des fichiers à n, renvoie les gros fichiers, et les sous-dossiers dans dirs
    List<Node> List(string path, Node n, List<Node> dirs) {
        List<Node> kids = new List<Node>(); FIND f;
        IntPtr h = FindFirstFileExW(@"\\?\" + path + "*", 1, out f, 0, IntPtr.Zero, 2);
        if (h == (IntPtr)(-1)) { if (Marshal.GetLastWin32Error() == 5) Interlocked.Increment(ref denied); return kids; }
        try {
            do {
                if (cancel) break;
                if ((f.Attr & 0x10) != 0) {
                    if (f.Name == "." || f.Name == "..") continue;
                    if ((f.Attr & 0x400) != 0 && (f.Tag == 0xA0000003 || f.Tag == 0xA000000C)) continue;      // jonctions et liens : déjà comptés ailleurs
                    dirs.Add(new Node { Name = f.Name });
                } else {
                    long s = (f.Attr & 0x401000) != 0 ? 0 : ((long)f.SizeH << 32) | f.SizeL;                     // fichiers restés dans le cloud : 0 sur le disque
                    n.Size += s; n.Files++; Interlocked.Increment(ref files); Interlocked.Add(ref bytes, s);
                    if (s >= KeepFile) kids.Add(new Node { Name = f.Name, Size = s, Files = 1, IsFile = true });
                    if (s >= KeepBig) lock (big) big.Add(new Big { Path = path + f.Name, Size = s, Date = DateTime.FromFileTime(((long)f.wH << 32) | f.wL) });
                }
            } while (FindNextFileW(h, out f));
        } finally { FindClose(h); }
        return kids;
    }
    public Node Find(string[] parts) {
        Node n = Root;
        foreach (string p in parts) { if (n == null || n.Kids == null) return null; n = n.Kids.Find(delegate (Node k) { return k.Name == p; }); }
        return n;
    }
    public Big[] Biggest(int max) { lock (big) return big.GetRange(0, Math.Min(max, big.Count)).ToArray(); }
}
'@
}
function Get-GTDrives {
    @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveType -eq 'Fixed' -and $_.DriveLetter -and $_.Size -gt 1GB } | Sort-Object DriveLetter | ForEach-Object {
            [pscustomobject]@{ Letter = "$($_.DriveLetter)"; Label = "$($_.FileSystemLabel)"; Size = [long]$_.Size; Free = [long]$_.SizeRemaining } })
}
$script:FolderHints = @{ 'windows' = 'Windows. À ne pas toucher : utilise le Check-up.'; 'program files' = 'Programmes installés'; 'program files (x86)' = 'Programmes installés (32 bits)'; 'programdata' = 'Données communes des programmes'
    'users' = 'Tes fichiers et les données de tes applications'; 'hiberfil.sys' = 'Mise en veille prolongée. Se désactive dans Optimisations.'; 'pagefile.sys' = 'Mémoire virtuelle de Windows. À garder.'; 'swapfile.sys' = 'Mémoire virtuelle de Windows. À garder.'
    'system volume information' = 'Points de restauration'; '$recycle.bin' = 'Corbeille. Se vide dans le Check-up.'; 'appdata' = 'Données et caches de tes applications'; 'windows.old' = 'Ancienne version de Windows. Se retire avec le nettoyage de disque.'; 'winsxs' = 'Composants de Windows. Taille réelle plus petite qu''affichée.' }
