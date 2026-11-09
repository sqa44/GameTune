# GameTune - moteur (100 % hors ligne)
# Toutes les modifications sont sauvegardées avant application et sont réversibles.

$ErrorActionPreference = 'Continue'
$script:GTDataDir   = Join-Path $env:LOCALAPPDATA 'GameTuneLocal'
$script:GTStateFile = Join-Path $script:GTDataDir 'state.json'
$script:GTLogFile   = Join-Path $script:GTDataDir 'journal.log'
$script:GTLogHook   = $null
if (-not (Test-Path $script:GTDataDir)) { New-Item -ItemType Directory -Path $script:GTDataDir -Force | Out-Null }

function Write-GTLog([string]$Message) {
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    try { Add-Content -LiteralPath $script:GTLogFile -Value $line -Encoding UTF8 } catch {}
    if ($script:GTLogHook) { & $script:GTLogHook $line } else { Write-Host $line }
}

# Lecture fiable de la fin du journal (Get-Content -Tail -Encoding UTF8 peut boucler sous PowerShell 5.1)
function Get-GTLogTail([int]$Count = 250) {
    if (-not (Test-Path -LiteralPath $script:GTLogFile)) { return , @() }
    $fs = [IO.File]::Open($script:GTLogFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try { $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8, $true); $text = $sr.ReadToEnd() } finally { $fs.Close() }
    $lines = @($text -split "`r?`n" | Where-Object { $_ })
    return , @($lines | Select-Object -Last $Count)
}
# Rotation : au-delà de 512 Ko, l'ancien journal est conservé dans journal.old.log
try {
    if ((Test-Path -LiteralPath $script:GTLogFile) -and (Get-Item -LiteralPath $script:GTLogFile).Length -gt 512KB) {
        Move-Item -LiteralPath $script:GTLogFile -Destination (Join-Path $script:GTDataDir 'journal.old.log') -Force
    }
} catch {}

function Test-GTAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ---------------------------------------------------------------- natif
if (-not ('GTNative' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class GTNative {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion; public short dmDriverVersion; public short dmSize; public short dmDriverExtra;
        public int dmFields; public int dmPositionX; public int dmPositionY; public int dmDisplayOrientation; public int dmDisplayFixedOutput;
        public short dmColor; public short dmDuplex; public short dmYResolution; public short dmTTOption; public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels; public int dmBitsPerPel; public int dmPelsWidth; public int dmPelsHeight;
        public int dmDisplayFlags; public int dmDisplayFrequency; public int dmICMMethod; public int dmICMIntent;
        public int dmMediaType; public int dmDitherType; public int dmReserved1; public int dmReserved2;
        public int dmPanningWidth; public int dmPanningHeight;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string dev, int mode, ref DEVMODE dm);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettings(ref DEVMODE dm, int flags);
    [DllImport("user32.dll")] static extern bool SystemParametersInfo(int action, int param, int[] pv, int winIni);
    static DEVMODE NewMode() { DEVMODE d = new DEVMODE(); d.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE)); return d; }
    public static string CurrentMode() { DEVMODE d = NewMode(); EnumDisplaySettings(null, -1, ref d); return d.dmPelsWidth + "x" + d.dmPelsHeight + " @ " + d.dmDisplayFrequency + " Hz"; }
    public static int CurrentFrequency() { DEVMODE d = NewMode(); EnumDisplaySettings(null, -1, ref d); return d.dmDisplayFrequency; }
    public static int MaxFrequency() {
        DEVMODE cur = NewMode(); EnumDisplaySettings(null, -1, ref cur);
        int max = cur.dmDisplayFrequency;
        DEVMODE d = NewMode();
        for (int i = 0; EnumDisplaySettings(null, i, ref d); i++) {
            if (d.dmPelsWidth == cur.dmPelsWidth && d.dmPelsHeight == cur.dmPelsHeight && d.dmDisplayFrequency > max) max = d.dmDisplayFrequency;
            d = NewMode();
        }
        return max;
    }
    public static int SetFrequency(int hz) {
        DEVMODE d = NewMode(); EnumDisplaySettings(null, -1, ref d);
        d.dmDisplayFrequency = hz; d.dmFields = 0x400000;
        return ChangeDisplaySettings(ref d, 1);
    }
    public static bool SetMouse(int t1, int t2, int accel) { return SystemParametersInfo(4, 0, new int[] { t1, t2, accel }, 3); }
}
'@
}

# ---------------------------------------------------------------- registre (.NET, vue 64 bits)
function Get-RegBase([string]$Path) {
    if ($Path -match '^(HKLM|HKCU)\\(.+)$') {
        $hive = if ($Matches[1] -eq 'HKLM') { [Microsoft.Win32.RegistryHive]::LocalMachine } else { [Microsoft.Win32.RegistryHive]::CurrentUser }
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, [Microsoft.Win32.RegistryView]::Registry64)
        return @($base, $Matches[2])
    }
    throw "Chemin registre invalide : $Path"
}
function Get-RegName([string]$Name) { if ($Name -eq '(default)') { '' } else { $Name } }

function Test-RegKey([string]$Path) {
    $base, $sub = Get-RegBase $Path
    $k = $base.OpenSubKey($sub)
    if ($k) { $k.Close(); return $true }
    return $false
}
function Get-RegSubKeys([string]$Path) {
    $base, $sub = Get-RegBase $Path
    $k = $base.OpenSubKey($sub)
    if (-not $k) { return @() }
    try { return @($k.GetSubKeyNames()) } finally { $k.Close() }
}
function Get-RegValue([string]$Path, [string]$Name) {
    $none = [pscustomobject]@{ Exists = $false; Value = $null; Kind = $null }
    $base, $sub = Get-RegBase $Path
    $k = $base.OpenSubKey($sub)
    if (-not $k) { return $none }
    try {
        $n = Get-RegName $Name
        if (@($k.GetValueNames()) -notcontains $n) { return $none }
        return [pscustomobject]@{
            Exists = $true
            Value  = $k.GetValue($n, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            Kind   = $k.GetValueKind($n).ToString()
        }
    } finally { $k.Close() }
}
function Convert-RegData($Value, [string]$Kind) {
    switch ($Kind) {
        'DWord'       { $l = [long]$Value; if ($l -gt [int]::MaxValue) { $l -= 4294967296 }; return [int]$l }
        'QWord'       { return [long]$Value }
        'Binary'      { return , ([byte[]]@($Value)) }
        'MultiString' { return , ([string[]]@($Value)) }
        default       { return [string]$Value }
    }
}
function Set-RegValue([string]$Path, [string]$Name, $Value, [string]$Kind) {
    $base, $sub = Get-RegBase $Path
    $k = $base.CreateSubKey($sub)
    try { $k.SetValue((Get-RegName $Name), (Convert-RegData $Value $Kind), [Microsoft.Win32.RegistryValueKind]$Kind) } finally { $k.Close() }
}
function Remove-RegValue([string]$Path, [string]$Name) {
    $base, $sub = Get-RegBase $Path
    $k = $base.OpenSubKey($sub, $true)
    if ($k) { try { $k.DeleteValue((Get-RegName $Name), $false) } finally { $k.Close() } }
}
# Renvoie la clé la plus haute qui n'existe pas encore (celle que l'on va créer), ou $null.
function Get-MissingRoot([string]$Path) {
    $base, $sub = Get-RegBase $Path
    $prefix = ''
    foreach ($p in ($sub -split '\\')) {
        $prefix = if ($prefix) { "$prefix\$p" } else { $p }
        $k = $base.OpenSubKey($prefix)
        if (-not $k) { return ($Path.Substring(0, 4) + '\' + $prefix) }
        $k.Close()
    }
    return $null
}
function Test-RegEqual($Cur, $Want, [string]$Kind) {
    if (-not $Cur.Exists) { return $false }
    if ($Kind -eq 'Binary') { return ((@($Cur.Value) -join ',') -eq (@($Want) -join ',')) }
    if ($Kind -eq 'DWord')  { return ((Convert-RegData $Cur.Value 'DWord') -eq (Convert-RegData $Want 'DWord')) }
    return ("$($Cur.Value)" -eq "$Want")
}

# Applique une liste d'entrées {P,N,V,T,IfKeyExists,Service} et renvoie la sauvegarde.
function Invoke-RegEntries($Entries) {
    $backup = @()
    foreach ($e in @($Entries)) {
        if (-not $e) { continue }
        if ($e.IfKeyExists -and -not (Test-RegKey $e.P)) { continue }
        try {
            $cur = Get-RegValue $e.P $e.N
            $item = [pscustomobject]@{
                P = $e.P; N = $e.N; Existed = $cur.Exists; Old = $cur.Value; OldKind = $cur.Kind
                CreatedRoot = (Get-MissingRoot $e.P)
            }
            Set-RegValue $e.P $e.N $e.V $e.T
            $backup += $item
        } catch {
            Restore-RegBackup $backup   # annule ce qui a déjà été écrit
            throw "$($e.P)\$($e.N) : $($_.Exception.Message)"
        }
        if ($e.Service -and $e.V -eq 4) { Stop-Service -Name $e.Service -Force -ErrorAction SilentlyContinue }
    }
    return , $backup
}
$script:RestoreErrors = 0      # valeurs qui n'ont pas pu être remises pendant l'annulation en cours
function Restore-RegBackup($Backup) {
    $list = @($Backup)
    [array]::Reverse($list)
    foreach ($b in $list) {
        if (-not $b) { continue }
        try {
            if ($b.Existed) { Set-RegValue $b.P $b.N $b.Old $b.OldKind }
            else { Remove-RegValue $b.P $b.N }
            if ($b.CreatedRoot) { $script:CreatedRoots[$b.CreatedRoot] = 1 }
        } catch {
            Write-GTLog "  ! restauration $($b.P)\$($b.N) : $($_.Exception.Message)"
            if (Test-RegKey $b.P) { $script:RestoreErrors++ }      # clé disparue (matériel retiré...) : plus rien à remettre
        }
    }
    Clear-CreatedRoots
}
# Supprime les clés créées par GameTune, mais seulement si elles sont vides : un autre réglage encore actif
# peut y avoir ses propres valeurs. Celles qui servent encore sont retenues et retirées plus tard.
$script:CreatedRoots = @{}
function Remove-EmptyKey($Base, [string]$Sub) {
    $k = $Base.OpenSubKey($Sub); if (-not $k) { return $true }
    $names = $k.GetSubKeyNames(); $vals = $k.ValueCount; $k.Close(); $left = 0
    foreach ($n in $names) { if (-not (Remove-EmptyKey $Base "$Sub\$n")) { $left++ } }
    if ($vals -gt 0 -or $left -gt 0) { return $false }
    try { $Base.DeleteSubKey($Sub, $false); return $true } catch { return $false }
}
function Clear-CreatedRoots {
    foreach ($r in @($script:CreatedRoots.Keys)) { $base, $sub = Get-RegBase $r; if (Remove-EmptyKey $base $sub) { $script:CreatedRoots.Remove($r) } }
}

# ---------------------------------------------------------------- état persistant
function Read-GTStateFile([string]$Path) {
    $s = @{ applied = @{}; profiles = @{}; roots = @{} }
    $txt = [IO.File]::ReadAllText($Path)
    if (-not $txt.Trim([char]0, [char]0xFEFF, " ", "`r", "`n")) { throw 'fichier vide' }
    $j = $txt | ConvertFrom-Json
    foreach ($sec in 'applied', 'profiles', 'roots') {
        if ($j.$sec) { foreach ($p in $j.$sec.PSObject.Properties) { $s[$sec][$p.Name] = $p.Value } }
    }
    return $s
}
# Ce fichier contient les valeurs d'origine : en cas de problème on reprend la copie précédente, sans jamais l'effacer
function Get-GTState {
    $bak = "$script:GTStateFile.bak"
    if (Test-Path -LiteralPath $script:GTStateFile) {
        try { return (Read-GTStateFile $script:GTStateFile) }
        catch {
            Write-GTLog "Fichier de sauvegarde illisible : $($_.Exception.Message)"
            Copy-Item -LiteralPath $script:GTStateFile -Destination "$script:GTStateFile.illisible" -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $bak) { try { $r = Read-GTStateFile $bak; Write-GTLog 'Copie précédente reprise.'; return $r } catch {} }
    }
    return @{ applied = @{}; profiles = @{}; roots = @{} }
}
# Écrit à côté puis échange les fichiers : une coupure de courant ne peut pas laisser un fichier à moitié écrit
function Save-GTState($State) {
    $tmp = "$script:GTStateFile.tmp"
    $bytes = [Text.Encoding]::UTF8.GetBytes(($State | ConvertTo-Json -Depth 8))
    $fs = New-Object IO.FileStream($tmp, [IO.FileMode]::Create, [IO.FileAccess]::Write)
    try { $fs.Write($bytes, 0, $bytes.Length); $fs.Flush($true) } finally { $fs.Close() }
    if (Test-Path -LiteralPath $script:GTStateFile) { [IO.File]::Replace($tmp, $script:GTStateFile, "$script:GTStateFile.bak") } else { [IO.File]::Move($tmp, $script:GTStateFile) }
}

# ---------------------------------------------------------------- helpers de définition
function RegE([string]$P, [string]$N, $V, [string]$T = 'DWord') { [pscustomobject]@{ P = $P; N = $N; V = $V; T = $T; IfKeyExists = $false; Service = $null } }
function Svc([string]$Name, [int]$Start) { [pscustomobject]@{ P = "HKLM\SYSTEM\CurrentControlSet\Services\$Name"; N = 'Start'; V = $Start; T = 'DWord'; IfKeyExists = $true; Service = $Name } }

function Get-ActivePowerGuid {
    $o = (powercfg /getactivescheme) -join ' '
    return [regex]::Match($o, '[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}').Value
}
function Restart-Explorer { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue; for ($i = 0; $i -lt 20 -and -not (Get-Process explorer -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 200 }; if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe } }
function Update-MouseFromRegistry {
    $t1 = [int](Get-RegValue 'HKCU\Control Panel\Mouse' 'MouseThreshold1').Value
    $t2 = [int](Get-RegValue 'HKCU\Control Panel\Mouse' 'MouseThreshold2').Value
    $sp = [int](Get-RegValue 'HKCU\Control Panel\Mouse' 'MouseSpeed').Value
    [void][GTNative]::SetMouse($t1, $t2, $sp)
}

function RegX([string]$P, [string]$N, $V, [string]$T = 'DWord') { $e = RegE $P $N $V $T; $e.IfKeyExists = $true; $e }
function Test-RegList($Entries) {
    foreach ($e in @($Entries)) {
        if ($e.IfKeyExists -and -not (Test-RegKey $e.P)) { continue }
        if (-not (Test-RegEqual (Get-RegValue $e.P $e.N) $e.V $e.T)) { return $false }
    }
    return $true
}

# Réglages du plan d'alimentation actif (secteur uniquement). Lus/restaurés via le registre,
# ce qui fonctionne aussi pour les réglages masqués (parking des cœurs).
$script:PwrUser = 'HKLM\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes'
function Set-PowerAc($Settings) {
    $g = Get-ActivePowerGuid; $bk = @()
    foreach ($s in $Settings) {
        $cur = Get-RegValue "$script:PwrUser\$g\$($s[0])\$($s[1])" 'ACSettingIndex'
        $bk += [pscustomobject]@{ Scheme = $g; Sub = $s[0]; Set = $s[1]; Existed = $cur.Exists; Old = $cur.Value }
        powercfg /setacvalueindex $g $s[0] $s[1] $s[2] | Out-Null
    }
    powercfg /setactive $g | Out-Null
    return , $bk
}
function Restore-PowerAc($Backup) {
    foreach ($b in @($Backup)) {
        if (-not $b) { continue }
        if ($b.Existed) { powercfg /setacvalueindex $b.Scheme $b.Sub $b.Set $b.Old | Out-Null }
        else { Remove-RegValue "$script:PwrUser\$($b.Scheme)\$($b.Sub)\$($b.Set)" 'ACSettingIndex' }
    }
    powercfg /setactive (Get-ActivePowerGuid) | Out-Null
}
function Test-PowerAc($Settings) {
    $g = Get-ActivePowerGuid
    foreach ($s in $Settings) {
        $v = Get-RegValue "$script:PwrUser\$g\$($s[0])\$($s[1])" 'ACSettingIndex'
        if (-not $v.Exists -or [int]$v.Value -ne $s[2]) { return $false }
    }
    return $true
}
$script:HwPower = @(
    @('2a737441-1930-4402-8d77-b2bebba308a3', '48e6b7a6-50f5-4782-a5d4-53bb8f07e226', 0),   # USB : suspension sélective
    @('501a4d13-42af-4429-9fd1-a8218c268e20', 'ee12f906-d277-404b-b6da-e5fa1a576df5', 0),   # PCI Express : gestion d'état de liaison
    @('54533251-82be-4824-96c1-47b60b740d00', '0cc5b647-c1df-4637-891a-dec35c318583', 100), # CPU : cœurs minimum non parqués 100 %
    @('0012ee47-9041-4b5d-9b77-535fba8b1442', '6738e2c4-e8a5-4a42-b16a-e040e769756e', 0)    # Disque : jamais d'arrêt
)

function Test-BitLockerOn {
    try {
        $v = Get-CimInstance -Namespace 'root/cimv2/Security/MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume -Filter "DriveLetter='$env:SystemDrive'" -ErrorAction Stop
        return ($v.ProtectionStatus -ne 0)
    } catch { return $true }   # inconnu = prudence
}

$script:ObsoleteFeatures = 'MicrosoftWindowsPowerShellV2Root', 'MicrosoftWindowsPowerShellV2', 'Printing-XPSServices-Features', 'WorkFolders-Client', 'FaxServicesClientPackage', 'Internet-Explorer-Optional-amd64', 'SMB1Protocol'
function Get-EnabledObsolete { @(Get-CimInstance Win32_OptionalFeature -Filter 'InstallState = 1' | Where-Object { $_.Name -in $script:ObsoleteFeatures } | ForEach-Object Name) }

$script:NicKeywords = '*EEE', 'AdvancedEEE', 'EEELinkAdvertisement', 'EnableGreenEthernet', 'GigaLite', 'PowerSavingMode', '*InterruptModeration', '*FlowControl'
function Get-NicProps {
    foreach ($a in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue)) {
        Get-NetAdapterAdvancedProperty -Name $a.Name -AllProperties -ErrorAction SilentlyContinue | Where-Object { $_.RegistryKeyword -in $script:NicKeywords }
    }
}

$TCP = 'HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters'
$script:TcpReg = @( (RegE $TCP 'DefaultTTL' 64), (RegE $TCP 'MaxUserPort' 65534), (RegE $TCP 'TcpTimedWaitDelay' 30),
                    (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Psched' 'NonBestEffortLimit' 0) )

$script:GTPlanName = 'GameTune Performance'
$MM = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
$CDM = 'HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
$ADV = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'

# ---------------------------------------------------------------- catalogue des optimisations
$script:GTTweaks = @(
    # --- Performance
    [pscustomobject]@{ Id = 'power_plan'; Cat = 'Performance'; Rec = $true; Reboot = ''
        Name = "Plan d'alimentation performances maximales"
        Desc = "Crée et active un plan 'Performances optimales' dédié. L'ancien plan est réactivé à l'annulation."
        Test = { (powercfg /getactivescheme) -join ' ' -match [regex]::Escape($script:GTPlanName) }
        Apply = {
            $prev = Get-ActivePowerGuid
            $out = (powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61) -join ' '
            $g = [regex]::Match($out, '[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}').Value
            if (-not $g) {
                $out = (powercfg -duplicatescheme 8c5e7fda-e84f-4f27-bd26-c4d6c3a1e5b7) -join ' '
                $g = [regex]::Match($out, '[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}').Value
            }
            if (-not $g) { throw 'Impossible de dupliquer un plan haute performance.' }
            powercfg -changename $g $script:GTPlanName 'Plan cree par GameTune' | Out-Null
            powercfg -setactive $g | Out-Null
            @{ Prev = $prev; Created = $g }
        }
        Revert = { param($b) if ($b.Prev) { powercfg -setactive $b.Prev | Out-Null }; if ($b.Created) { powercfg -delete $b.Created | Out-Null } }
    }
    [pscustomobject]@{ Id = 'mmcss_games'; Cat = 'Performance'; Rec = $true; Reboot = 'Redémarrage'
        Name = 'Priorité multimédia aux jeux (MMCSS)'
        Desc = "Réserve moins de CPU aux tâches de fond, supprime la limitation réseau multimédia et donne la priorité GPU/CPU 'Games'."
        Reg = @( (RegE $MM 'SystemResponsiveness' 10), (RegE $MM 'NetworkThrottlingIndex' -1),
                 (RegE "$MM\Tasks\Games" 'GPU Priority' 8), (RegE "$MM\Tasks\Games" 'Priority' 6),
                 (RegE "$MM\Tasks\Games" 'Scheduling Category' 'High' 'String'), (RegE "$MM\Tasks\Games" 'SFIO Priority' 'High' 'String') )
    }
    [pscustomobject]@{ Id = 'power_throttling'; Cat = 'Performance'; Rec = $false; Reboot = 'Redémarrage'
        Name = 'Désactiver le Power Throttling'
        Desc = "Empêche Windows de brider les processus en arrière-plan (utile sur PC portable branché, augmente la consommation)."
        Reg = @( (RegE 'HKLM\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' 'PowerThrottlingOff' 1) )
    }
    [pscustomobject]@{ Id = 'hags'; Cat = 'Performance'; Rec = $false; Reboot = 'Redémarrage'
        Name = 'Planification GPU accélérée (HAGS)'
        Desc = "Active la planification matérielle du GPU (nécessite un GPU/pilote compatible : GTX 10xx+, RX 5000+)."
        Reg = @( (RegE 'HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2) )
    }
    [pscustomobject]@{ Id = 'visual_effects'; Cat = 'Performance'; Rec = $false; Reboot = 'Déconnexion'
        Name = 'Effets visuels : performances'
        Desc = 'Désactive animations, transparence et effets de Windows.'
        Reg = @( (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 2),
                 (RegE 'HKCU\Control Panel\Desktop' 'UserPreferencesMask' ([byte[]](0x90, 0x12, 0x03, 0x80, 0x10, 0x00, 0x00, 0x00)) 'Binary'),
                 (RegE 'HKCU\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String'),
                 (RegE $ADV 'TaskbarAnimations' 0),
                 (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0) )
    }
    [pscustomobject]@{ Id = 'background_apps'; Cat = 'Performance'; Rec = $true; Reboot = ''
        Name = 'Bloquer les applications en arrière-plan'
        Desc = 'Empêche les applis du Store de tourner en arrière-plan.'
        Reg = @( (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1),
                 (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\Search' 'BackgroundAppGlobalToggle' 0) )
    }
    [pscustomobject]@{ Id = 'hibernation'; Cat = 'Performance'; Rec = $false; Reboot = ''
        Name = 'Désactiver la mise en veille prolongée'
        Desc = "Supprime hiberfil.sys (libère plusieurs Go) et désactive le démarrage rapide."
        Test = { (Get-RegValue 'HKLM\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled').Value -eq 0 }
        Apply = { $old = (Get-RegValue 'HKLM\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled').Value; powercfg /h off | Out-Null; @{ Old = $old } }
        Revert = { param($b) if ($b.Old -ne 0) { powercfg /h on | Out-Null } }
    }
    [pscustomobject]@{ Id = 'fast_startup'; Cat = 'Performance'; Rec = $false; Reboot = ''
        Name = 'Désactiver le démarrage rapide'
        Desc = "Un vrai redémarrage à chaque arrêt : pilotes rechargés proprement (démarrage un peu plus lent)."
        Reg = @( (RegE 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 0) )
    }
    [pscustomobject]@{ Id = 'useless_services'; Cat = 'Performance'; Rec = $false; Reboot = 'Redémarrage'
        Name = 'Services peu utiles en manuel'
        Desc = 'Fax, Démo magasin, Cartes, Registre à distance, Partage WMP, Insider : passés en démarrage manuel/désactivé.'
        Reg = @( (Svc 'Fax' 3), (Svc 'RetailDemo' 4), (Svc 'MapsBroker' 3), (Svc 'RemoteRegistry' 4), (Svc 'WMPNetworkSvc' 3), (Svc 'wisvc' 3) )
    }
    # --- Jeu
    [pscustomobject]@{ Id = 'game_mode'; Cat = 'Jeu'; Rec = $true; Reboot = ''
        Name = 'Activer le Mode Jeu Windows'
        Desc = 'Priorise le jeu au premier plan et bloque les mises à jour de pilotes pendant la partie.'
        Reg = @( (RegE 'HKCU\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1), (RegE 'HKCU\Software\Microsoft\GameBar' 'AllowAutoGameMode' 1) )
    }
    [pscustomobject]@{ Id = 'game_dvr'; Cat = 'Jeu'; Rec = $true; Reboot = ''
        Name = "Désactiver l'enregistrement Xbox Game Bar (DVR)"
        Desc = "Coupe la capture vidéo en arrière-plan qui coûte des FPS."
        Reg = @( (RegE 'HKCU\System\GameConfigStore' 'GameDVR_Enabled' 0),
                 (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0),
                 (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 0) )
    }
    [pscustomobject]@{ Id = 'fso'; Cat = 'Jeu'; Rec = $false; Reboot = ''
        Name = 'Désactiver les optimisations plein écran'
        Desc = "Force le vrai plein écran exclusif (peut réduire la latence sur certains jeux DX9/DX11)."
        Reg = @( (RegE 'HKCU\System\GameConfigStore' 'GameDVR_FSEBehaviorMode' 2), (RegE 'HKCU\System\GameConfigStore' 'GameDVR_FSEBehavior' 2),
                 (RegE 'HKCU\System\GameConfigStore' 'GameDVR_HonorUserFSEBehaviorMode' 1), (RegE 'HKCU\System\GameConfigStore' 'GameDVR_DXGIHonorFSEWindowsCompatible' 1) )
    }
    [pscustomobject]@{ Id = 'mouse'; Cat = 'Jeu'; Rec = $true; Reboot = ''
        Name = 'Souris : désactiver la précision du pointeur'
        Desc = "Supprime l'accélération de la souris (visée 1:1). Appliqué immédiatement."
        Reg = @( (RegE 'HKCU\Control Panel\Mouse' 'MouseSpeed' '0' 'String'), (RegE 'HKCU\Control Panel\Mouse' 'MouseThreshold1' '0' 'String'),
                 (RegE 'HKCU\Control Panel\Mouse' 'MouseThreshold2' '0' 'String') )
        Post = { Update-MouseFromRegistry }
    }
    [pscustomobject]@{ Id = 'max_refresh'; Cat = 'Jeu'; Rec = $true; Reboot = ''
        Name = "Taux de rafraîchissement maximal de l'écran"
        Desc = "Règle l'écran principal sur la fréquence la plus élevée disponible (ex. 60 -> 144 Hz)."
        Test = { [GTNative]::CurrentFrequency() -ge [GTNative]::MaxFrequency() }
        Apply = { $old = [GTNative]::CurrentFrequency(); $max = [GTNative]::MaxFrequency(); $r = [GTNative]::SetFrequency($max); if ($r -ne 0) { throw "ChangeDisplaySettings a renvoyé $r" }; Write-GTLog "  $old Hz -> $max Hz"; @{ Old = $old } }
        Revert = { param($b) if ($b.Old) { [void][GTNative]::SetFrequency([int]$b.Old) } }
    }
    # --- Réseau
    [pscustomobject]@{ Id = 'nagle'; Cat = 'Réseau'; Rec = $false; Reboot = 'Redémarrage'
        Name = "Réduire la latence TCP (Nagle)"
        Desc = "Désactive l'algorithme de Nagle et l'ACK différé sur les cartes réseau actives (jeux TCP)."
        RegGen = {
            $root = 'HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'
            foreach ($g in (Get-RegSubKeys $root)) {
                $p = "$root\$g"
                $dh = "$((Get-RegValue $p 'DhcpIPAddress').Value)"; $ip = "$(@((Get-RegValue $p 'IPAddress').Value) -join '')"
                if (($dh -and $dh -ne '0.0.0.0') -or ($ip -and $ip -ne '0.0.0.0')) {
                    RegE $p 'TcpAckFrequency' 1
                    RegE $p 'TCPNoDelay' 1
                }
            }
        }
    }
    [pscustomobject]@{ Id = 'p2p_updates'; Cat = 'Réseau'; Rec = $true; Reboot = ''
        Name = 'Désactiver le partage P2P des mises à jour'
        Desc = "Windows n'utilise plus votre connexion pour envoyer des mises à jour à d'autres PC."
        Reg = @( (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode' 0) )
    }
    # --- Confidentialité
    [pscustomobject]@{ Id = 'telemetry'; Cat = 'Confidentialité'; Rec = $true; Reboot = ''
        Name = 'Réduire la télémétrie Windows'
        Desc = 'Stratégie de télémétrie minimale, services DiagTrack/dmwappushservice et tâches de collecte désactivés.'
        Reg = @( (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 0), (Svc 'DiagTrack' 4), (Svc 'dmwappushservice' 4) )
        Tasks = @( '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser', '\Microsoft\Windows\Application Experience\ProgramDataUpdater',
                   '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator', '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip',
                   '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector' )
    }
    [pscustomobject]@{ Id = 'activity_history'; Cat = 'Confidentialité'; Rec = $true; Reboot = ''
        Name = "Désactiver l'historique des activités"
        Desc = "Windows n'enregistre plus vos activités (Timeline)."
        Reg = @( (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableActivityFeed' 0), (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' 'PublishUserActivities' 0),
                 (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Windows\System' 'UploadUserActivities' 0) )
    }
    [pscustomobject]@{ Id = 'location'; Cat = 'Confidentialité'; Rec = $false; Reboot = ''
        Name = 'Désactiver la localisation'
        Desc = "Refuse l'accès à la position pour toutes les applications."
        Reg = @( (RegE 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location' 'Value' 'Deny' 'String') )
    }
    [pscustomobject]@{ Id = 'online_speech'; Cat = 'Confidentialité'; Rec = $true; Reboot = ''
        Name = 'Désactiver la reconnaissance vocale en ligne'
        Desc = "La voix n'est plus envoyée aux serveurs Microsoft."
        Reg = @( (RegE 'HKCU\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy' 'HasAccepted' 0) )
    }
    [pscustomobject]@{ Id = 'ads'; Cat = 'Confidentialité'; Rec = $true; Reboot = ''
        Name = 'Supprimer publicités et suggestions Windows'
        Desc = "Désactive l'ID publicitaire, les suggestions du menu Démarrer/Paramètres et l'installation silencieuse d'applis."
        Reg = @( (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0),
                 (RegE $CDM 'SubscribedContent-338388Enabled' 0), (RegE $CDM 'SubscribedContent-338389Enabled' 0), (RegE $CDM 'SubscribedContent-353694Enabled' 0),
                 (RegE $CDM 'SubscribedContent-353696Enabled' 0), (RegE $CDM 'SystemPaneSuggestionsEnabled' 0), (RegE $CDM 'SoftLandingEnabled' 0) )
    }
    [pscustomobject]@{ Id = 'bing_search'; Cat = 'Confidentialité'; Rec = $true; Reboot = 'Déconnexion'
        Name = 'Retirer Bing de la recherche Windows'
        Desc = 'La recherche du menu Démarrer reste locale.'
        Reg = @( (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 0), (RegE 'HKCU\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1) )
    }
    [pscustomobject]@{ Id = 'copilot'; Cat = 'Confidentialité'; Rec = $false; Reboot = 'Déconnexion'
        Name = 'Désactiver Copilot'
        Desc = 'Masque et désactive Windows Copilot.'
        Reg = @( (RegE 'HKCU\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1), (RegE $ADV 'ShowCopilotButton' 0) )
    }
    # --- Windows
    [pscustomobject]@{ Id = 'widgets'; Cat = 'Windows'; Rec = $false; Reboot = 'Déconnexion'
        Name = 'Désactiver les widgets'
        Desc = 'Supprime le panneau Widgets/Actualités (processus en moins en arrière-plan).'
        Reg = @( (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0) )
    }
    [pscustomobject]@{ Id = 'start_reco'; Cat = 'Windows'; Rec = $false; Reboot = ''
        Name = 'Menu Démarrer sans recommandations'
        Desc = 'Masque les recommandations/astuces du menu Démarrer.'
        Reg = @( (RegE $ADV 'Start_IrisRecommendations' 0) )
    }
    [pscustomobject]@{ Id = 'classic_menu'; Cat = 'Windows'; Rec = $false; Reboot = ''
        Name = 'Menu contextuel classique (Windows 11)'
        Desc = "Clic droit complet sans 'Afficher plus d'options'. Redémarre l'Explorateur."
        Reg = @( (RegE 'HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32' '(default)' '' 'String') )
        Post = { Restart-Explorer }
    }
    [pscustomobject]@{ Id = 'edge_bg'; Cat = 'Windows'; Rec = $true; Reboot = ''
        Name = "Optimiser Microsoft Edge"
        Desc = "Edge ne tourne plus en arrière-plan ni au démarrage ; barre latérale, assistant d'achat et recommandations désactivés."
        Reg = @( (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled' 0), (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled' 0),
                 (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Edge' 'HubsSidebarEnabled' 0), (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Edge' 'EdgeShoppingAssistantEnabled' 0),
                 (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Edge' 'ShowRecommendationsEnabled' 0) )
    }
    [pscustomobject]@{ Id = 'onedrive'; Cat = 'Windows'; Rec = $false; Reboot = 'Redémarrage'
        Name = 'Désactiver la synchronisation OneDrive'
        Desc = "Stratégie empêchant OneDrive de fonctionner (vos fichiers ne sont pas supprimés)."
        Reg = @( (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSyncNGSC' 1) )
    }

    # ================= ajouts : couverture complète du catalogue =================
    # --- Performance
    [pscustomobject]@{ Id = 'cpu_priority'; Cat = 'Performance'; Rec = $true; Reboot = ''
        Name = 'Priorité CPU au programme au premier plan'
        Desc = "Win32PrioritySeparation = 0x26 : tranches de temps plus courtes et boost du jeu actif par rapport aux applis de fond."
        Reg = @( (RegE 'HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 38) )
    }
    [pscustomobject]@{ Id = 'timer'; Cat = 'Performance'; Rec = $false; Reboot = 'Redémarrage'
        Name = 'Optimisation du minuteur système'
        Desc = "Applique la résolution de minuteur demandée par les jeux à tout le système et désactive le tick dynamique (ignoré si BitLocker/chiffrement est actif)."
        Test = { (Get-RegValue 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel' 'GlobalTimerResolutionRequests').Value -eq 1 }
        Apply = {
            $bk = @{ Reg = (Invoke-RegEntries @(RegE 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel' 'GlobalTimerResolutionRequests' 1)); Bcd = $false }
            if (Test-BitLockerOn) { Write-GTLog '  chiffrement du disque actif : réglage BCD (disabledynamictick) ignoré par sécurité' }
            elseif (-not ((bcdedit /enum '{current}') -match '^disabledynamictick')) {
                bcdedit /set '{current}' disabledynamictick yes | Out-Null
                if ($LASTEXITCODE -eq 0) { $bk.Bcd = $true }
            }
            $bk
        }
        Revert = { param($b) Restore-RegBackup $b.Reg; if ($b.Bcd) { bcdedit /deletevalue '{current}' disabledynamictick | Out-Null } }
    }
    [pscustomobject]@{ Id = 'msi_mode'; Cat = 'Performance'; Rec = $false; Reboot = 'Redémarrage'
        Name = 'Interruptions matérielles en mode MSI'
        Desc = "Active les interruptions MSI pour la carte graphique et les cartes réseau PCI (moins de latence DPC). Réservé aux utilisateurs avertis."
        RegGen = {
            foreach ($d in @(Get-CimInstance Win32_PnPEntity -Filter "(PNPClass='Display' OR PNPClass='Net') AND Present=TRUE" -ErrorAction SilentlyContinue | Where-Object { $_.PNPDeviceID -like 'PCI\*' })) {
                RegE "HKLM\SYSTEM\CurrentControlSet\Enum\$($d.PNPDeviceID)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties" 'MSISupported' 1
            }
        }
    }
    [pscustomobject]@{ Id = 'memory'; Cat = 'Performance'; Rec = $true; Reboot = 'Redémarrage'
        Name = 'Optimisation de la gestion mémoire'
        Desc = "Garde le noyau en RAM (pas de pagination) et regroupe les services svchost selon la RAM installée."
        RegGen = {
            RegE 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' 'DisablePagingExecutive' 1
            $kb = [long]((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1KB)
            RegE 'HKLM\SYSTEM\CurrentControlSet\Control' 'SvcHostSplitThresholdInKB' ([int][math]::Min($kb, [int]::MaxValue))
        }
    }
    [pscustomobject]@{ Id = 'disk_ntfs'; Cat = 'Performance'; Rec = $true; Reboot = 'Redémarrage'
        Name = 'Optimisation du système de fichiers'
        Desc = "NTFS : n'écrit plus la date de dernier accès ni les noms courts 8.3 (moins d'écritures disque)."
        Reg = @( (RegE 'HKLM\SYSTEM\CurrentControlSet\Control\FileSystem' 'NtfsDisableLastAccessUpdate' 2147483649), (RegE 'HKLM\SYSTEM\CurrentControlSet\Control\FileSystem' 'NtfsDisable8dot3NameCreation' 1) )
    }
    [pscustomobject]@{ Id = 'hw_power'; Cat = 'Performance'; Rec = $true; Reboot = ''
        Name = "Désactiver l'économie d'énergie matérielle"
        Desc = "Sur secteur : pas de suspension USB, pas d'économie PCI Express, pas de parking des cœurs CPU, disque jamais arrêté (plan actif)."
        Test = { Test-PowerAc $script:HwPower }
        Apply = { @{ Bk = (Set-PowerAc $script:HwPower) } }
        Revert = { param($b) Restore-PowerAc $b.Bk }
    }
    [pscustomobject]@{ Id = 'gpu_driver'; Cat = 'Performance'; Rec = $false; Reboot = 'Redémarrage'
        Name = 'Pilote graphique : performances'
        Desc = "NVIDIA : PowerMizer en performances maximales. AMD : désactive l'ULPS (veille ultra-basse). Sans effet sur Intel."
        RegGen = {
            $cls = 'HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
            foreach ($k in (Get-RegSubKeys $cls | Where-Object { $_ -match '^\d{4}$' })) {
                $p = "$cls\$k"; $prov = "$((Get-RegValue $p 'ProviderName').Value)"
                if ($prov -match 'NVIDIA') { RegE $p 'PowerMizerEnable' 1; RegE $p 'PowerMizerLevel' 1; RegE $p 'PowerMizerLevelAC' 1; RegE $p 'PerfLevelSrc' 8738 }
                elseif ($prov -match 'Advanced Micro Devices|AMD|ATI') { RegE $p 'EnableUlps' 0 }
            }
        }
    }
    [pscustomobject]@{ Id = 'obsolete_features'; Cat = 'Windows'; Rec = $false; Reboot = 'Redémarrage'
        Name = 'Désactiver les fonctionnalités obsolètes'
        Desc = "PowerShell 2.0, SMBv1, Internet Explorer, impression XPS, Dossiers de travail, Fax (seulement celles qui sont installées). Peut prendre une minute."
        Test = { (Get-EnabledObsolete).Count -eq 0 }
        Apply = {
            $done = @(); $todo = @(Get-EnabledObsolete)
            foreach ($f in $todo) {
                try { Disable-WindowsOptionalFeature -Online -FeatureName $f -NoRestart -ErrorAction Stop | Out-Null; $done += $f; Write-GTLog "  fonctionnalité désactivée : $f" }
                catch { Write-GTLog "  ! $f : $($_.Exception.Message)" }
            }
            if ($todo.Count -and -not $done.Count) { throw 'Windows a refusé de désactiver ces fonctionnalités (détails dans le journal).' }
            @{ Disabled = $done }
        }
        Revert = { param($b) foreach ($f in @($b.Disabled)) { if ($f) { Enable-WindowsOptionalFeature -Online -FeatureName $f -NoRestart -All -ErrorAction SilentlyContinue | Out-Null } } }
    }
    [pscustomobject]@{ Id = 'sched_tasks'; Cat = 'Performance'; Rec = $true; Reboot = ''
        Name = 'Optimiser les tâches planifiées'
        Desc = "Désactive les tâches de fond inutiles : cartes hors ligne, enquêtes de satisfaction, diagnostics d'empreinte disque, Autochk proxy."
        Tasks = @( '\Microsoft\Windows\Maps\MapsToastTask', '\Microsoft\Windows\Maps\MapsUpdateTask', '\Microsoft\Windows\Feedback\Siuf\DmClient',
                   '\Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload', '\Microsoft\Windows\Autochk\Proxy', '\Microsoft\Windows\DiskFootprint\Diagnostics',
                   '\Microsoft\Windows\CloudExperienceHost\CreateObjectTask' )
    }
    # --- Jeu
    [pscustomobject]@{ Id = 'sound'; Cat = 'Jeu'; Rec = $true; Reboot = ''
        Name = 'Optimisation du son'
        Desc = "Windows ne baisse plus le volume du jeu pendant les appels (Discord, Teams...)."
        Reg = @( (RegE 'HKCU\Software\Microsoft\Multimedia\Audio' 'UserDuckingPreference' 3) )
    }
    # --- Réseau
    [pscustomobject]@{ Id = 'tcp_ip'; Cat = 'Réseau'; Rec = $true; Reboot = 'Redémarrage'
        Name = 'Optimisation TCP/IP'
        Desc = "TTL 64, plus de ports disponibles, libération rapide des connexions, pas de bande passante réservée QoS, coalescence RSC désactivée (latence)."
        Test = { (Test-RegList $script:TcpReg) -and ("$((Get-NetOffloadGlobalSetting -ErrorAction SilentlyContinue).ReceiveSegmentCoalescing)" -eq 'Disabled') }
        Apply = {
            $bk = @{ Reg = (Invoke-RegEntries $script:TcpReg); Rsc = "$((Get-NetOffloadGlobalSetting).ReceiveSegmentCoalescing)" }
            if ($bk.Rsc -eq 'Enabled') { Set-NetOffloadGlobalSetting -ReceiveSegmentCoalescing Disabled | Out-Null }
            $bk
        }
        Revert = { param($b) Restore-RegBackup $b.Reg; if ($b.Rsc -eq 'Enabled') { Set-NetOffloadGlobalSetting -ReceiveSegmentCoalescing Enabled | Out-Null } }
    }
    [pscustomobject]@{ Id = 'congestion'; Cat = 'Réseau'; Rec = $false; Reboot = ''
        Name = 'Contrôle de congestion BBR2'
        Desc = "Remplace CUBIC par BBR2 (Windows 11 22H2+) : meilleure latence sous charge. À annuler en cas de souci réseau."
        Test = { [int]@(Get-CimInstance -Namespace root/StandardCimv2 MSFT_NetTCPSetting -Filter "SettingName='Internet'" -ErrorAction SilentlyContinue)[0].CongestionProvider -eq 6 }      # 6 = BBR2
        Apply = {
            $old = "$((Get-NetTCPSetting -SettingName Internet).CongestionProvider)"
            foreach ($t in 'internet', 'internetcustom') { netsh int tcp set supplemental template=$t congestionprovider=bbr2 | Out-Null }
            if ($LASTEXITCODE -ne 0) { throw 'BBR2 non pris en charge par cette version de Windows.' }
            @{ Old = $old }
        }
        Revert = { param($b) $o = if ($b.Old) { $b.Old.ToLower() } else { 'cubic' }; foreach ($t in 'internet', 'internetcustom') { netsh int tcp set supplemental template=$t congestionprovider=$o | Out-Null } }
    }
    [pscustomobject]@{ Id = 'nic'; Cat = 'Réseau'; Rec = $true; Reboot = ''
        Name = 'Optimisation de la carte réseau'
        Desc = "Désactive Ethernet économe (EEE/Green), modération d'interruptions, contrôle de flux et la mise en veille de la carte. Coupure réseau de quelques secondes."
        Test = {
            $props = @(Get-NicProps)
            if ($props | Where-Object { "$($_.RegistryValue)" -ne '0' }) { return $false }
            foreach ($a in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue)) { if ("$((Get-NetAdapterPowerManagement -Name $a.Name -ErrorAction SilentlyContinue).AllowComputerToTurnOffDevice)" -eq 'Enabled') { return $false } }
            return $true
        }
        Apply = {
            $props = @(); $pm = @(); $changed = @{}
            foreach ($p in @(Get-NicProps)) {
                $old = "$($p.RegistryValue)"
                if ($old -ne '0') {
                    try { Set-NetAdapterAdvancedProperty -Name $p.Name -RegistryKeyword $p.RegistryKeyword -RegistryValue '0' -NoRestart -ErrorAction Stop
                          $props += [pscustomobject]@{ Name = $p.Name; Kw = $p.RegistryKeyword; Old = $old }; $changed[$p.Name] = 1 }
                    catch { Write-GTLog "  ! $($p.Name) $($p.RegistryKeyword) : $($_.Exception.Message)" }
                }
            }
            foreach ($a in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue)) {
                $m = Get-NetAdapterPowerManagement -Name $a.Name -ErrorAction SilentlyContinue
                if ($m -and "$($m.AllowComputerToTurnOffDevice)" -eq 'Enabled') {
                    $m.AllowComputerToTurnOffDevice = 'Disabled'
                    try { $m | Set-NetAdapterPowerManagement -NoRestart -ErrorAction Stop; $pm += $a.Name; $changed[$a.Name] = 1 } catch {}
                }
            }
            foreach ($n in $changed.Keys) { Restart-NetAdapter -Name $n -ErrorAction SilentlyContinue }
            @{ Props = $props; Pm = $pm }
        }
        Revert = {
            param($b) $changed = @{}
            foreach ($p in @($b.Props)) { if ($p) { Set-NetAdapterAdvancedProperty -Name $p.Name -RegistryKeyword $p.Kw -RegistryValue $p.Old -NoRestart -ErrorAction SilentlyContinue; $changed[$p.Name] = 1 } }
            foreach ($n in @($b.Pm)) { if ($n) { $m = Get-NetAdapterPowerManagement -Name $n -ErrorAction SilentlyContinue; if ($m) { $m.AllowComputerToTurnOffDevice = 'Enabled'; $m | Set-NetAdapterPowerManagement -NoRestart -ErrorAction SilentlyContinue; $changed[$n] = 1 } } }
            foreach ($n in $changed.Keys) { Restart-NetAdapter -Name $n -ErrorAction SilentlyContinue }
        }
    }
    [pscustomobject]@{ Id = 'dscp'; Cat = 'Réseau'; Rec = $false; Reboot = 'Redémarrage'
        Name = 'Priorisation réseau DSCP'
        Desc = "Autorise le marquage QoS DSCP hors domaine. Le marquage (DSCP 46) se règle par jeu dans l'onglet Jeux > Profil de jeu."
        Reg = @( (RegE 'HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\QoS' 'Do not use NLA' '1' 'String') )
    }
    # --- Confidentialité
    [pscustomobject]@{ Id = 'browser_telemetry'; Cat = 'Confidentialité'; Rec = $true; Reboot = ''
        Name = 'Télémétrie des navigateurs'
        Desc = "Désactive la collecte de données d'Edge, Chrome et Firefox (Chrome/Edge afficheront 'géré par votre organisation')."
        Reg = @( (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Edge' 'DiagnosticData' 0), (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Edge' 'PersonalizationReportingEnabled' 0),
                 (RegE 'HKLM\SOFTWARE\Policies\Google\Chrome' 'MetricsReportingEnabled' 0), (RegE 'HKLM\SOFTWARE\Policies\Google\Chrome' 'ChromeCleanupReportingEnabled' 0),
                 (RegE 'HKLM\SOFTWARE\Policies\Google\Chrome' 'UserFeedbackAllowed' 0),
                 (RegE 'HKLM\SOFTWARE\Policies\Mozilla\Firefox' 'DisableTelemetry' 1), (RegE 'HKLM\SOFTWARE\Policies\Mozilla\Firefox' 'DisableDefaultBrowserAgent' 1) )
    }
    [pscustomobject]@{ Id = 'software_telemetry'; Cat = 'Confidentialité'; Rec = $true; Reboot = 'Redémarrage'
        Name = 'Télémétrie des logiciels et pilotes'
        Desc = "NVIDIA (si installé), Microsoft Office, Visual Studio, PowerShell et .NET n'envoient plus de statistiques."
        Reg = @( (RegX 'HKLM\SOFTWARE\NVIDIA Corporation\NvControlPanel2\Client' 'OptInOrOutPreference' 0),
                 (RegX 'HKLM\SOFTWARE\NVIDIA Corporation\Global\FTS' 'EnableRID44231' 0), (RegX 'HKLM\SOFTWARE\NVIDIA Corporation\Global\FTS' 'EnableRID64640' 0),
                 (RegX 'HKLM\SOFTWARE\NVIDIA Corporation\Global\FTS' 'EnableRID66610' 0),
                 (RegE 'HKCU\Software\Policies\Microsoft\office\16.0\common\clienttelemetry' 'DisableTelemetry' 1),
                 (RegE 'HKLM\SOFTWARE\Policies\Microsoft\VisualStudio\SQM' 'OptIn' 0),
                 (RegE 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' 'POWERSHELL_TELEMETRY_OPTOUT' '1' 'String'),
                 (RegE 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' 'DOTNET_CLI_TELEMETRY_OPTOUT' '1' 'String') )
    }
    [pscustomobject]@{ Id = 'insider_wer'; Cat = 'Confidentialité'; Rec = $true; Reboot = ''
        Name = "Windows Insider et rapports d'erreurs"
        Desc = "Bloque les builds Insider, l'envoi des rapports d'erreurs et les demandes de commentaires."
        Reg = @( (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Windows\PreviewBuilds' 'AllowBuildPreview' 0),
                 (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting' 'Disabled' 1),
                 (RegE 'HKLM\SOFTWARE\Microsoft\Windows\Windows Error Reporting' 'Disabled' 1),
                 (RegE 'HKCU\Software\Microsoft\Siuf\Rules' 'NumberOfSIUFInPeriod' 0) )
        Tasks = @( '\Microsoft\Windows\Windows Error Reporting\QueueReporting' )
    }
    [pscustomobject]@{ Id = 'suggestions'; Cat = 'Confidentialité'; Rec = $true; Reboot = ''
        Name = 'Désactiver les suggestions Windows'
        Desc = "Plus d'écran 'Terminez la configuration', d'astuces dans les notifications, Paramètres ou l'Explorateur."
        Reg = @( (RegE $CDM 'SubscribedContent-310093Enabled' 0), (RegE $CDM 'SubscribedContent-338393Enabled' 0), (RegE $CDM 'SubscribedContent-353698Enabled' 0),
                 (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' 'ScoobeSystemSettingEnabled' 0),
                 (RegE $ADV 'ShowSyncProviderNotifications' 0),
                 (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.Suggested' 'Enabled' 0) )
    }
    [pscustomobject]@{ Id = 'block_apps'; Cat = 'Confidentialité'; Rec = $true; Reboot = 'Déconnexion'
        Name = 'Bloquer les applications indésirables'
        Desc = "Empêche Windows d'installer automatiquement des jeux et applis sponsorisés (Candy Crush, etc.)."
        Reg = @( (RegE $CDM 'SilentInstalledAppsEnabled' 0), (RegE $CDM 'ContentDeliveryAllowed' 0), (RegE $CDM 'OemPreInstalledAppsEnabled' 0),
                 (RegE $CDM 'PreInstalledAppsEnabled' 0), (RegE $CDM 'PreInstalledAppsEverEnabled' 0),
                 (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableWindowsConsumerFeatures' 1) )
    }
    # --- Windows
    [pscustomobject]@{ Id = 'explorer'; Cat = 'Windows'; Rec = $true; Reboot = ''
        Name = "Optimiser l'Explorateur Windows"
        Desc = "Ouvre sur 'Ce PC', affiche les extensions, masque fichiers récents/dossiers fréquents, supprime le délai des applis au démarrage. Redémarre l'Explorateur."
        Reg = @( (RegE $ADV 'LaunchTo' 1), (RegE $ADV 'HideFileExt' 0),
                 (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer' 'ShowRecent' 0), (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer' 'ShowFrequent' 0),
                 (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' 'StartupDelayInMSec' 0) )
        Post = { Restart-Explorer }
    }
    [pscustomobject]@{ Id = 'smb'; Cat = 'Windows'; Rec = $false; Reboot = 'Redémarrage'
        Name = 'Sécuriser le partage SMB'
        Desc = "Désactive le protocole SMBv1 côté serveur et les connexions invité non sécurisées. Peut bloquer l'accès à certains vieux NAS ou box en mode invité."
        Reg = @( (RegE 'HKLM\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' 'SMB1' 0),
                 (RegE 'HKLM\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters' 'AllowInsecureGuestAuth' 0) )
    }
    [pscustomobject]@{ Id = 'storage_sense'; Cat = 'Windows'; Rec = $false; Reboot = ''
        Name = "Désactiver l'Assistant de stockage"
        Desc = "Empêche Windows de lancer des nettoyages automatiques en arrière-plan (le nettoyage reste disponible dans l'onglet Nettoyage)."
        Reg = @( (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy' '01' 0) )
    }
    [pscustomobject]@{ Id = 'store_search'; Cat = 'Windows'; Rec = $true; Reboot = 'Déconnexion'
        Name = 'Retirer le Microsoft Store et le contenu en ligne de la recherche'
        Desc = "Plus de 'Rechercher une application dans le Store', ni de points forts de recherche, ni de recherche cloud."
        Reg = @( (RegE 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Explorer' 'NoUseStoreOpenWith' 1),
                 (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsDynamicSearchBoxEnabled' 0),
                 (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsMSACloudSearchEnabled' 0),
                 (RegE 'HKCU\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsAADCloudSearchEnabled' 0) )
    }
)

function Get-GTTweak([string]$Id) { $script:GTTweaks | Where-Object { $_.Id -eq $Id } | Select-Object -First 1 }
function Get-TweakEntries($T) {
    $list = @()
    if ($T.Reg) { $list += @($T.Reg) }
    if ($T.RegGen) { $list += @(& $T.RegGen) }
    return , $list
}
function Get-TaskObj([string]$Full) {
    $i = $Full.LastIndexOf('\')
    Get-ScheduledTask -TaskPath ($Full.Substring(0, $i + 1)) -TaskName ($Full.Substring($i + 1)) -ErrorAction SilentlyContinue
}

# Lecture rapide (COM) : renvoie $null si la tâche n'existe pas, sinon $true / $false
function Test-TaskEnabled([string]$Full) {
    try {
        if (-not $script:TaskSvc) { $script:TaskSvc = New-Object -ComObject Schedule.Service; $script:TaskSvc.Connect() }
        $i = $Full.LastIndexOf('\')
        return [bool]$script:TaskSvc.GetFolder($Full.Substring(0, $i)).GetTask($Full.Substring($i + 1)).Enabled
    } catch { return $null }
}

function Test-GTTweak($T) {
    try {
        if ($T.Test) { return [bool](& $T.Test) }
        $all = Get-TweakEntries $T
        $entries = @($all | Where-Object { $_ -and -not ($_.IfKeyExists -and -not (Test-RegKey $_.P)) })
        if ($entries.Count -eq 0 -and -not $T.Tasks) { return $false }
        foreach ($e in $entries) { if (-not (Test-RegEqual (Get-RegValue $e.P $e.N) $e.V $e.T)) { return $false } }
        $found = 0
        foreach ($tk in @($T.Tasks)) { if (-not $tk) { continue }; $en = Test-TaskEnabled $tk; if ($null -ne $en) { $found++; if ($en) { return $false } } }
        if ($entries.Count -eq 0 -and $found -eq 0) { return $false }
        return $true
    } catch { return $false }
}

function Enable-GTTweak([string]$Id) {
    $T = Get-GTTweak $Id
    $state = Get-GTState
    if ($state.applied.ContainsKey($Id)) { Write-GTLog "= $($T.Name) : déjà appliquée par GameTune"; return }
    Write-GTLog "+ $($T.Name)"
    $bk = [ordered]@{ reg = @(); tasks = @(); custom = $null }
    try {
        $bk.reg = Invoke-RegEntries (Get-TweakEntries $T)
        $taskFail = @()
        foreach ($tk in @($T.Tasks)) {
            if (-not $tk) { continue }
            $o = Get-TaskObj $tk
            if ($o -and $o.State -ne 'Disabled') {
                $o | Disable-ScheduledTask -ErrorAction SilentlyContinue | Out-Null
                $after = Get-TaskObj $tk
                if ($after -and $after.State -eq 'Disabled') { $bk.tasks += [pscustomobject]@{ Path = $tk; WasEnabled = $true } }
                else { $taskFail += ($tk -split '\\')[-1] }
            }
        }
        if ($taskFail) { Write-GTLog "  ! tâches protégées par Windows, non désactivées : $($taskFail -join ', ')" }
        if ($T.Apply) { $bk.custom = & $T.Apply }
        # rien n'a été modifié et rien n'est déjà actif : réglage sans objet sur ce PC
        if (-not $T.Apply -and @($bk.reg).Count -eq 0 -and @($bk.tasks).Count -eq 0 -and -not (Test-GTTweak $T)) {
            throw 'Non applicable sur ce PC (matériel ou composant absent).'
        }
        $state.applied[$Id] = $bk
        Save-GTState $state
        if ($T.Post) { try { & $T.Post } catch { Write-GTLog "  ! $($_.Exception.Message)" } }      # le réglage est déjà en place et sauvegardé
        if ($T.Reboot) { Write-GTLog "  (effet complet après : $($T.Reboot))" }
    } catch {
        Write-GTLog "  ! échec : $($_.Exception.Message) - retour arrière"
        if ($T.Revert -and $bk.custom) { try { & $T.Revert $bk.custom } catch {} }
        Restore-RegBackup $bk.reg
        foreach ($bt in @($bk.tasks)) { if ($bt) { $o = Get-TaskObj $bt.Path; if ($o) { $o | Enable-ScheduledTask -ErrorAction SilentlyContinue | Out-Null } } }
        throw
    }
}

function Disable-GTTweak([string]$Id) {
    $T = Get-GTTweak $Id
    $state = Get-GTState
    if (-not $state.applied.ContainsKey($Id)) { Write-GTLog "= $($T.Name) : pas appliquée par GameTune, rien à annuler"; return }
    Write-GTLog "- $($T.Name)"
    $bk = $state.applied[$Id]
    $script:RestoreErrors = 0; $script:CreatedRoots = $state.roots
    if ($T.Revert -and $bk.custom) { try { & $T.Revert $bk.custom } catch { $script:RestoreErrors++; Write-GTLog "  ! $($_.Exception.Message)" } }
    foreach ($bt in @($bk.tasks)) {
        if ($bt -and $bt.WasEnabled) {
            $o = Get-TaskObj $bt.Path
            if ($o) { $o | Enable-ScheduledTask -ErrorAction SilentlyContinue | Out-Null; if ((Test-TaskEnabled $bt.Path) -eq $false) { $script:RestoreErrors++; Write-GTLog "  ! tâche non réactivée : $($bt.Path)" } }
        }
    }
    Restore-RegBackup $bk.reg
    # tant que tout n'est pas remis, on garde les valeurs d'origine pour pouvoir réessayer
    if ($script:RestoreErrors -gt 0) { throw "Annulation incomplète : Windows a refusé $($script:RestoreErrors) changement(s). Les valeurs d'origine sont conservées, réessaie en administrateur." }
    $state.applied.Remove($Id)
    Save-GTState $state
    if ($T.Post) { & $T.Post }
}

# Faux si le réglage ne concerne pas ce PC (matériel, composant ou tâches absents) : il ne compte pas dans le niveau
function Test-GTApplicable($T) {
    if ($T.Apply) { return $true }
    $all = Get-TweakEntries $T
    foreach ($e in @($all)) { if ($e -and -not ($e.IfKeyExists -and -not (Test-RegKey $e.P))) { return $true } }
    foreach ($tk in @($T.Tasks)) { if ($tk -and $null -ne (Test-TaskEnabled $tk)) { return $true } }
    return $false
}
# -Fast : remet à plus tard la lecture des fonctionnalités Windows, qui réveille un service système et peut prendre plus de 10 s
function Get-GTTweakStatus([switch]$Fast) {
    $state = Get-GTState
    foreach ($T in $script:GTTweaks) {
        $wait = $Fast -and $T.Id -eq 'obsolete_features'
        $active = if ($wait) { $false } else { Test-GTTweak $T }
        $mine = $state.applied.ContainsKey($T.Id)
        $label = if ($mine) { 'Appliquée' } elseif ($active) { 'Déjà active' } else { 'Inactive' }
        [pscustomobject]@{ Id = $T.Id; Name = $T.Name; Cat = $T.Cat; Desc = $T.Desc; Reboot = $T.Reboot; Rec = $T.Rec; Active = $active; Mine = $mine; Status = $label; Wait = $wait
            Na = (-not $active -and -not $mine -and -not (Test-GTApplicable $T)) }
    }
}

# ---------------------------------------------------------------- check-up (nettoyage + entretien)
if (-not ('GTMem' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class GTMem {
    [DllImport("ntdll.dll")] static extern int RtlAdjustPrivilege(int p, bool enable, bool thread, out bool was);
    [DllImport("ntdll.dll")] static extern int NtSetSystemInformation(int cls, ref int info, int len);
    // Vide la liste "standby" (mémoire en cache) : SystemMemoryListInformation(80), MemoryPurgeStandbyList(4)
    public static int PurgeStandby() { bool w; RtlAdjustPrivilege(13, true, false, out w); int cmd = 4; return NtSetSystemInformation(80, ref cmd, 4); }
}
'@
}
$LA = $env:LOCALAPPDATA; $RA = $env:APPDATA; $LL = Join-Path $env:USERPROFILE 'AppData\LocalLow'
function Get-FreeRamMB { [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1KB) }

$script:GTCleanTargets = @(
    [pscustomobject]@{ Id = 'temp'; Kind = 'clean'; Default = $true; Name = 'Nettoyage des fichiers temporaires'
        Desc = "Fichiers temporaires de Windows et des applications devenus inutiles. Libère de l'espace disque."
        Paths = @($env:TEMP, "$env:windir\Temp") }
    [pscustomobject]@{ Id = 'memory'; Kind = 'action'; Default = $true; Name = 'Purge de la mémoire en cache'
        Desc = "Vide la mémoire que Windows garde en réserve après usage. Réduit les saccades quand la RAM est saturée."
        Run = { $b = Get-FreeRamMB; $r = [GTMem]::PurgeStandby(); Start-Sleep -Milliseconds 400; $a = Get-FreeRamMB
                if ($r -ne 0) { throw ('Purge refusée (code 0x{0:X}) : lancez GameTune en administrateur.' -f $r) }
                "{0} Mo de RAM libérés" -f [math]::Max(0, $a - $b) } }
    [pscustomobject]@{ Id = 'browsers'; Kind = 'clean'; Default = $false; Name = 'Caches des navigateurs'
        Desc = "Cache de Chrome, Edge, Brave, Opera, Vivaldi et Firefox. Connexions, mots de passe et historique conservés. Fermez les navigateurs avant."
        Paths = @("$LA\Google\Chrome\User Data\*\Cache", "$LA\Google\Chrome\User Data\*\Code Cache", "$LA\Google\Chrome\User Data\*\GPUCache",
                  "$LA\Microsoft\Edge\User Data\*\Cache", "$LA\Microsoft\Edge\User Data\*\Code Cache", "$LA\Microsoft\Edge\User Data\*\GPUCache",
                  "$LA\BraveSoftware\Brave-Browser\User Data\*\Cache", "$LA\BraveSoftware\Brave-Browser\User Data\*\Code Cache",
                  "$LA\Vivaldi\User Data\*\Cache", "$LA\Opera Software\Opera Stable\Cache", "$LA\Opera Software\Opera GX Stable\Cache",
                  "$LA\Mozilla\Firefox\Profiles\*\cache2") }
    [pscustomobject]@{ Id = 'apps'; Kind = 'clean'; Default = $false; Name = 'Caches des applications'
        Desc = "Caches de Discord, Steam, Epic Games, Spotify et Teams. Connexions et réglages conservés."
        Paths = @("$RA\discord\Cache", "$RA\discord\Code Cache", "$RA\discord\GPUCache", "$RA\discordptb\Cache", "$RA\discordcanary\Cache",
                  "$LA\Steam\htmlcache\Cache", "$LA\Steam\htmlcache\Code Cache", "$LA\Steam\htmlcache\GPUCache",
                  "$LA\EpicGamesLauncher\Saved\webcache*", "$LA\Spotify\Data", "$RA\Microsoft\Teams\Cache", "$RA\Microsoft\Teams\GPUCache") }
    [pscustomobject]@{ Id = 'gpu'; Kind = 'clean'; Default = $false; Name = 'Réinitialisation des caches GPU'
        Desc = "Caches de shaders DirectX, NVIDIA, AMD, Vulkan et Intel. Corrige les saccades dues à des shaders corrompus (recompilation au prochain lancement). Fermez les jeux avant."
        Paths = @("$LA\D3DSCache",
                  # NVIDIA : pilotes récents (LocalLow\PerDriverVersion) et anciens emplacements
                  "$LL\NVIDIA\PerDriverVersion\DXCache", "$LL\NVIDIA\PerDriverVersion\GLCache", "$LL\NVIDIA\PerDriverVersion\VkCache",
                  "$LA\NVIDIA\DXCache", "$LA\NVIDIA\GLCache", "$LA\NVIDIA\VkCache", "$env:ProgramData\NVIDIA Corporation\NV_Cache",
                  # AMD : Local et LocalLow
                  "$LA\AMD\DxCache", "$LA\AMD\DxcCache", "$LA\AMD\VkCache", "$LA\AMD\GLCache",
                  "$LL\AMD\DxCache", "$LL\AMD\DxcCache", "$LL\AMD\VkCache", "$LL\AMD\GLCache",
                  # Intel
                  "$LA\Intel\ShaderCache", "$LL\Intel\ShaderCache") }
    [pscustomobject]@{ Id = 'network'; Kind = 'action'; Default = $true; Name = 'Rafraîchissement réseau'
        Desc = "Vide les caches DNS, ARP et NetBIOS. Corrige des micro-coupures et échecs de connexion."
        Run = { ipconfig /flushdns | Out-Null; netsh interface ip delete arpcache | Out-Null; nbtstat -R | Out-Null; 'Caches DNS, ARP et NetBIOS vidés' } }
    [pscustomobject]@{ Id = 'wu'; Kind = 'clean'; Default = $true; Name = 'Cache de Windows Update'
        Desc = "Mises à jour déjà installées et cache d'optimisation de la distribution."
        Paths = @("$env:windir\SoftwareDistribution\Download", "$env:windir\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache")
        Services = @('wuauserv', 'bits', 'DoSvc') }
    [pscustomobject]@{ Id = 'wer'; Kind = 'clean'; Default = $true; Name = "Rapports d'erreurs et dumps"
        Desc = "Rapports de plantage et fichiers de vidage mémoire accumulés par Windows et les applications."
        Paths = @("$env:ProgramData\Microsoft\Windows\WER\ReportArchive", "$env:ProgramData\Microsoft\Windows\WER\ReportQueue", "$LA\CrashDumps") }
    [pscustomobject]@{ Id = 'history'; Kind = 'clean'; Default = $false; Name = "Suppression de l'historique Windows"
        Desc = "Fichiers récents, listes de raccourcis (Jump Lists) et cache de miniatures. Plus de confidentialité et d'espace."
        Paths = @("$RA\Microsoft\Windows\Recent", "$LA\Microsoft\Windows\Explorer\thumbcache_*.db") }
    [pscustomobject]@{ Id = 'recycle'; Kind = 'clean'; Default = $false; Name = 'Vider la corbeille'
        Desc = "Supprime définitivement le contenu de la corbeille."; Paths = @(); Recycle = $true }
    [pscustomobject]@{ Id = 'disk'; Kind = 'long'; Default = $false; Name = 'Optimisation des disques'
        Desc = "TRIM sur les SSD et défragmentation sur les disques durs, pour tous les disques fixes. Peut prendre plusieurs minutes."
        Exe = "$env:windir\System32\defrag.exe"; Args = '/C /O /U' }
    [pscustomobject]@{ Id = 'sfc'; Kind = 'long'; Default = $false; Name = 'Réparation des fichiers système'
        Desc = "Lance SFC pour détecter et réparer les fichiers système corrompus (hors ligne). Compte 10 à 20 minutes."
        Exe = "$env:windir\System32\sfc.exe"; Args = '/scannow' }
)
function Get-GTCleanTarget([string]$Id) { $script:GTCleanTargets | Where-Object { $_.Id -eq $Id } | Select-Object -First 1 }
function Expand-CleanPaths($Paths) {
    foreach ($p in @($Paths)) {
        if (-not $p) { continue }
        if ($p -match '[\*\?]') { Get-Item -Path $p -Force -ErrorAction SilentlyContinue }
        elseif (Test-Path -LiteralPath $p -ErrorAction SilentlyContinue) { Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }
    }
}
function Get-CleanSize($Target) {
    if ($Target.Kind -and $Target.Kind -ne 'clean') { return 0 }
    if ($Target.Recycle) {
        try { $sh = New-Object -ComObject Shell.Application; $sum = 0; foreach ($i in $sh.Namespace(10).Items()) { $sum += [long]$i.Size }; return $sum } catch { return 0 }
    }
    $sum = 0
    foreach ($it in (Expand-CleanPaths $Target.Paths)) {
        if ($it.PSIsContainer) { $m = Get-ChildItem -LiteralPath $it.FullName -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum; if ($m.Sum) { $sum += $m.Sum } }
        else { $sum += $it.Length }
    }
    return [long]$sum
}
# Exécute un élément du check-up. Renvoie un message, ou le processus lancé pour les tâches longues.
function Invoke-Clean($Target) {
    switch ($Target.Kind) {
        'action' { return (& $Target.Run) }
        'long' {
            $out = Join-Path $script:GTDataDir "$($Target.Id).log"
            return (Start-Process -FilePath $Target.Exe -ArgumentList $Target.Args -WindowStyle Hidden -PassThru -RedirectStandardOutput $out)
        }
    }
    if ($Target.Recycle) { Clear-RecycleBin -Force -ErrorAction SilentlyContinue; return 'Corbeille vidée' }
    $script:LastCleanLocked = 0
    $stopped = @()
    foreach ($s in @($Target.Services)) { if (-not $s) { continue }; $sv = Get-Service $s -ErrorAction SilentlyContinue; if ($sv -and $sv.Status -eq 'Running') { Stop-Service $s -Force -ErrorAction SilentlyContinue; $stopped += $s } }
    foreach ($it in (Expand-CleanPaths $Target.Paths)) {
        $errs = $null
        if ($it.PSIsContainer) { Get-ChildItem -LiteralPath $it.FullName -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue -ErrorVariable errs }
        else { Remove-Item -LiteralPath $it.FullName -Force -ErrorAction SilentlyContinue -ErrorVariable errs }
        if ($errs) { $script:LastCleanLocked += $errs.Count }
    }
    foreach ($s in $stopped) { Start-Service $s -ErrorAction SilentlyContinue }
}
$script:LastCleanLocked = 0
function Get-LongTaskLog([string]$Id) {
    $f = Join-Path $script:GTDataDir "$Id.log"
    if (-not (Test-Path -LiteralPath $f)) { return '' }
    $t = [IO.File]::ReadAllText($f) -replace "`0", ''
    $lines = @($t -split "`r?`n" | Where-Object { $_.Trim() })
    return ($lines | Select-Object -Last 3) -join ' '
}
function Format-Size([long]$b) {
    if ($b -ge 1GB) { return '{0:N2} Go' -f ($b / 1GB) }
    if ($b -ge 1MB) { return '{0:N1} Mo' -f ($b / 1MB) }
    if ($b -ge 1KB) { return '{0:N0} Ko' -f ($b / 1KB) }
    return "$b o"
}

# ---------------------------------------------------------------- jeux installés
function Find-SteamArt([string]$Steam, [string]$Id) {
    $lc = Join-Path $Steam 'appcache\librarycache'
    foreach ($n in "${Id}_library_600x900.jpg", "${Id}_header.jpg") { $p = Join-Path $lc $n; if (Test-Path -LiteralPath $p) { return $p } }
    $d = Join-Path $lc $Id
    if (Test-Path -LiteralPath $d) {
        foreach ($pat in 'library_600x900*.jpg', 'header*.jpg', 'library_hero*.jpg') {
            $f = Get-ChildItem -LiteralPath $d -Recurse -File -Filter $pat -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($f) { return $f.FullName }
        }
    }
    return $null
}
function Find-GameExe([string]$Dir) {
    if (-not $Dir -or -not (Test-Path -LiteralPath $Dir)) { return $null }
    Get-ChildItem -LiteralPath $Dir -Filter *.exe -Recurse -Depth 2 -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notmatch '(?i)unins|crash|setup|redist|helper|update|vc_|dxsetup|report|easyanticheat|battleye|vanguard|cefprocess|webhelper' } |
        Sort-Object Length -Descending | Select-Object -First 1 -ExpandProperty FullName
}
function Get-InstalledGames {
    $out = New-Object System.Collections.Generic.List[object]
    function Add-Game($n, $l, $p, $u, $art = $null) { if ($p) { $p = "$p" -replace '/', '\' }; if ($n) { $out.Add([pscustomobject]@{ Name = $n; Launcher = $l; Path = $p; Launch = $u; Art = $art }) } }

    # Steam
    $steam = (Get-RegValue 'HKCU\Software\Valve\Steam' 'SteamPath').Value
    if (-not $steam) { $steam = (Get-RegValue 'HKLM\SOFTWARE\WOW6432Node\Valve\Steam' 'InstallPath').Value }
    if ($steam) {
        $steam = $steam -replace '/', '\'
        $libs = @($steam)
        $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) { foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw), '"path"\s+"([^"]+)"')) { $libs += ($m.Groups[1].Value -replace '\\\\', '\') } }
        foreach ($lib in ($libs | Select-Object -Unique)) {
            foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $lib 'steamapps') -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue)) {
                $c = Get-Content -LiteralPath $f.FullName -Raw
                $id = [regex]::Match($c, '"appid"\s+"(\d+)"').Groups[1].Value
                $nm = [regex]::Match($c, '"name"\s+"([^"]+)"').Groups[1].Value
                $dir = [regex]::Match($c, '"installdir"\s+"([^"]+)"').Groups[1].Value
                if ($id -eq '228980' -or $nm -match '^(Proton|Steam Linux Runtime|Steamworks Common)') { continue }
                Add-Game $nm 'Steam' (Join-Path $lib "steamapps\common\$dir") "steam://rungameid/$id" (Find-SteamArt $steam $id)
            }
        }
    }
    # Epic
    foreach ($f in (Get-ChildItem "$env:ProgramData\Epic\EpicGamesLauncher\Data\Manifests\*.item" -ErrorAction SilentlyContinue)) {
        try {
            $j = Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json
            if ($j.bIsApplication -eq $false) { continue }
            Add-Game $j.DisplayName 'Epic' $j.InstallLocation "com.epicgames.launcher://apps/$($j.CatalogNamespace)%3A$($j.CatalogItemId)%3A$($j.AppName)?action=launch&silent=true"
        } catch {}
    }
    # GOG
    foreach ($k in (Get-RegSubKeys 'HKLM\SOFTWARE\WOW6432Node\GOG.com\Games')) {
        $p = "HKLM\SOFTWARE\WOW6432Node\GOG.com\Games\$k"
        $exe = (Get-RegValue $p 'exe').Value
        Add-Game (Get-RegValue $p 'gameName').Value 'GOG' (Get-RegValue $p 'path').Value $exe
    }
    # Ubisoft
    foreach ($k in (Get-RegSubKeys 'HKLM\SOFTWARE\WOW6432Node\Ubisoft\Launcher\Installs')) {
        $d = (Get-RegValue "HKLM\SOFTWARE\WOW6432Node\Ubisoft\Launcher\Installs\$k" 'InstallDir').Value
        if ($d) { Add-Game (Split-Path ($d.TrimEnd('/', '\')) -Leaf) 'Ubisoft' ($d -replace '/', '\') "uplay://launch/$k/0" }
    }
    # Autres éditeurs via la liste des programmes installés
    $pubs = 'Blizzard Entertainment|Riot Games|Electronic Arts|Rockstar Games|Activision|Bethesda|Mojang'
    foreach ($root in 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall') {
        foreach ($k in (Get-RegSubKeys $root)) {
            $p = "$root\$k"
            $pub = "$((Get-RegValue $p 'Publisher').Value)"
            if ($pub -match $pubs) {
                $n = (Get-RegValue $p 'DisplayName').Value
                if ($n -match 'Launcher|App$|Battle\.net|Redistributable|Updater|Vanguard' -or ($out | Where-Object { $_.Name -eq $n })) { continue }
                Add-Game $n $pub (Get-RegValue $p 'InstallLocation').Value $null
            }
        }
    }
    return $out | Sort-Object Name
}

# ---------------------------------------------------------------- profils de jeu (priorité CPU + GPU haute performance)
$script:IFEO = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options'
function Set-GameProfile([string]$ExePath, [bool]$HighCpu, [bool]$HighGpu, [bool]$Dscp = $false) {
    Remove-GameProfile $ExePath -Quiet
    $exe = Split-Path $ExePath -Leaf
    $entries = @()
    if ($HighCpu) { $entries += RegE "$script:IFEO\$exe\PerfOptions" 'CpuPriorityClass' 3 }
    if ($HighGpu) { $entries += RegE 'HKCU\Software\Microsoft\DirectX\UserGpuPreferences' $ExePath 'GpuPreference=2;' 'String' }
    if (-not $entries -and -not $Dscp) { return }
    $dscpOk = $false
    if ($Dscp) {
        try {
            New-NetQosPolicy -Name "GameTune $exe" -AppPathNameMatchCondition $exe -IPProtocolMatchCondition Both -DSCPAction 46 -NetworkProfile All -ErrorAction Stop | Out-Null
            $dscpOk = $true
            if (-not (Get-GTState).applied.ContainsKey('dscp') -and -not (Test-GTTweak (Get-GTTweak 'dscp'))) { Enable-GTTweak 'dscp' }
        } catch { Write-GTLog "  ! QoS DSCP : $($_.Exception.Message)" }
    }
    $state = Get-GTState
    $state.profiles[$ExePath] = [ordered]@{ Exe = $exe; Cpu = $HighCpu; Gpu = $HighGpu; Dscp = $dscpOk; reg = (Invoke-RegEntries $entries) }
    Save-GTState $state
    Write-GTLog "+ Profil de jeu $exe (CPU haute : $HighCpu, GPU performance : $HighGpu, DSCP 46 : $dscpOk)"
}
function Remove-GameProfile([string]$ExePath, [switch]$Quiet) {
    $state = Get-GTState
    if (-not $state.profiles.ContainsKey($ExePath)) { return }
    if ($state.profiles[$ExePath].Dscp) { Remove-NetQosPolicy -Name "GameTune $($state.profiles[$ExePath].Exe)" -Confirm:$false -ErrorAction SilentlyContinue }
    $script:RestoreErrors = 0; $script:CreatedRoots = $state.roots
    Restore-RegBackup $state.profiles[$ExePath].reg
    if ($script:RestoreErrors -gt 0) { throw 'Windows a refusé de retirer ce profil. Réessaie en administrateur.' }
    $state.profiles.Remove($ExePath)
    Save-GTState $state
    if (-not $Quiet) { Write-GTLog "- Profil de jeu $(Split-Path $ExePath -Leaf) retiré" }
}
function Get-GameProfiles {
    $state = Get-GTState
    foreach ($k in $state.profiles.Keys) { $p = $state.profiles[$k]; [pscustomobject]@{ Path = $k; Exe = $p.Exe; Cpu = $p.Cpu; Gpu = $p.Gpu; Dscp = [bool]$p.Dscp } }
}

# ---------------------------------------------------------------- boost en jeu (priorité des applis de fond)
$script:GTBoostTargets = 'chrome', 'msedge', 'firefox', 'opera', 'opera_gx', 'brave', 'vivaldi', 'spotify', 'OneDrive', 'Teams', 'ms-teams',
    'steamwebhelper', 'EpicWebHelper', 'EpicGamesLauncher', 'EADesktop', 'GalaxyClient', 'upc', 'Battle.net', 'Widgets', 'WidgetService',
    'PhoneExperienceHost', 'SearchHost', 'Code', 'Docker Desktop', 'vmware-tray', 'Overwolf', 'RobloxPlayerBeta'
$script:GTBoosted = @{}
function Start-GameBoost {
    $script:GTBoosted = @{}
    foreach ($p in @(Get-Process -Name $script:GTBoostTargets -ErrorAction SilentlyContinue)) {
        try { $old = "$($p.PriorityClass)"; if ($old -eq 'Normal' -or $old -eq 'AboveNormal') { $p.PriorityClass = 'BelowNormal'; $script:GTBoosted[$p.Id] = $old } } catch {}
    }
    Write-GTLog "Boost en jeu : $($script:GTBoosted.Count) processus de fond passés en priorité basse"
    return $script:GTBoosted.Count
}
function Stop-GameBoost {
    foreach ($id in @($script:GTBoosted.Keys)) { try { (Get-Process -Id $id -ErrorAction Stop).PriorityClass = $script:GTBoosted[$id] } catch {} }
    Write-GTLog "Boost en jeu arrêté : priorités restaurées"
    $script:GTBoosted = @{}
}

# ---------------------------------------------------------------- applications au démarrage
$script:SA = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
function Get-StartupApps {
    $sources = @(
        @{ Run = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Run'; Appr = "HKCU\$script:SA\Run"; Scope = 'Utilisateur' }
        @{ Run = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Appr = "HKLM\$script:SA\Run"; Scope = 'Tous' }
        @{ Run = 'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Appr = "HKLM\$script:SA\Run32"; Scope = 'Tous (32 bits)' }
    )
    foreach ($s in $sources) {
        $base, $sub = Get-RegBase $s.Run
        $k = $base.OpenSubKey($sub)
        if (-not $k) { continue }
        foreach ($n in $k.GetValueNames()) {
            if (-not $n) { continue }
            $a = Get-RegValue $s.Appr $n
            $en = (-not $a.Exists) -or ((@($a.Value)[0] % 2) -eq 0)
            [pscustomobject]@{ Name = $n; Command = "$($k.GetValue($n))"; Scope = $s.Scope; Enabled = $en; Approved = $s.Appr }
        }
        $k.Close()
    }
    $folders = @(
        @{ Dir = [Environment]::GetFolderPath('Startup'); Appr = "HKCU\$script:SA\StartupFolder"; Scope = 'Dossier utilisateur' }
        @{ Dir = [Environment]::GetFolderPath('CommonStartup'); Appr = "HKLM\$script:SA\StartupFolder"; Scope = 'Dossier commun' }
    )
    foreach ($f in $folders) {
        foreach ($i in (Get-ChildItem -LiteralPath $f.Dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' })) {
            $a = Get-RegValue $f.Appr $i.Name
            $en = (-not $a.Exists) -or ((@($a.Value)[0] % 2) -eq 0)
            [pscustomobject]@{ Name = $i.Name; Command = $i.FullName; Scope = $f.Scope; Enabled = $en; Approved = $f.Appr }
        }
    }
}
function Set-StartupAppEnabled($App, [bool]$Enabled) {
    $bytes = New-Object byte[] 12
    if ($Enabled) { $bytes[0] = 2 } else {
        $bytes[0] = 3
        [BitConverter]::GetBytes((Get-Date).ToFileTime()).CopyTo($bytes, 4)
    }
    Set-RegValue $App.Approved $App.Name $bytes 'Binary'
    Write-GTLog ("{0} au démarrage : {1}" -f $App.Name, $(if ($Enabled) { 'activé' } else { 'désactivé' }))
}

# ---------------------------------------------------------------- points de restauration
function New-GTRestorePoint([string]$Description = 'GameTune') {
    $k = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $old = Get-RegValue $k 'SystemRestorePointCreationFrequency'
    Set-RegValue $k 'SystemRestorePointCreationFrequency' 0 'DWord'
    try {
        Checkpoint-Computer -Description $Description -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Write-GTLog "Point de restauration créé : $Description"
    } finally {
        if ($old.Exists) { Set-RegValue $k 'SystemRestorePointCreationFrequency' $old.Value 'DWord' } else { Remove-RegValue $k 'SystemRestorePointCreationFrequency' }
    }
}
function Get-GTRestorePoints {
    Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Sort-Object SequenceNumber -Descending | ForEach-Object {
        [pscustomobject]@{ Seq = $_.SequenceNumber; Description = $_.Description; Date = ([Management.ManagementDateTimeConverter]::ToDateTime($_.CreationTime)).ToString('yyyy-MM-dd HH:mm') }
    }
}

# ---------------------------------------------------------------- informations système
# Disques physiques, sans charger le module Storage (2 s de gagnées au démarrage)
function Get-GTDisks {
    foreach ($d in @(Get-CimInstance -Namespace root/Microsoft/Windows/Storage MSFT_PhysicalDisk -ErrorAction SilentlyContinue)) {
        $type = switch ([int]$d.CimInstanceProperties['MediaType'].Value) { 3 { 'HDD' } 4 { 'SSD' } 5 { 'SCM' } default { 'Type inconnu' } }
        $ok = switch ([int]$d.CimInstanceProperties['HealthStatus'].Value) { 0 { 'Sain' } 1 { 'À surveiller' } 2 { 'Défaillant' } default { 'État inconnu' } }
        [pscustomobject]@{ Name = "$($d.FriendlyName)".Trim(); Type = $type; Size = $d.Size; Health = $ok }
    }
}
function Get-SystemSummary {
    $os = Get-CimInstance Win32_OperatingSystem
    $cpu = Get-CimInstance Win32_Processor -Property Name, NumberOfCores, NumberOfLogicalProcessors | Select-Object -First 1
    $cs = Get-CimInstance Win32_ComputerSystem
    $gpus = @(Get-CimInstance Win32_VideoController | ForEach-Object { $_.Name }) -join ' / '
    $plan = ((powercfg /getactivescheme) -join ' ') -replace '^.*\(([^)]*)\).*$', '$1'
    $hags = (Get-RegValue 'HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode').Value
    $gm = (Get-RegValue 'HKCU\Software\Microsoft\GameBar' 'AutoGameModeEnabled').Value
    $disks = @(Get-GTDisks | ForEach-Object { '{0} ({1}, {2:N0} Go, {3})' -f $_.Name, $_.Type, ($_.Size / 1GB), $_.Health.ToLower() }) -join "`n"
    [ordered]@{
        'Système'        = "$($os.Caption) - build $($os.BuildNumber)"
        'Processeur'     = "$("$($cpu.Name)".Trim()) ($($cpu.NumberOfCores) cœurs / $($cpu.NumberOfLogicalProcessors) threads)"
        'Mémoire'        = '{0:N1} Go' -f ($cs.TotalPhysicalMemory / 1GB)
        'Carte(s) graphique(s)' = $gpus
        'Affichage'      = "$([GTNative]::CurrentMode()) (max $([GTNative]::MaxFrequency()) Hz)"
        "Plan d'alimentation" = $plan
        'Mode Jeu'       = $(if ($gm -eq 0) { 'Désactivé' } else { 'Activé' })
        'HAGS'           = $(if ($hags -eq 2) { 'Activé' } else { 'Désactivé' })
        'Disques'        = $disks
        'Démarré depuis' = '{0:N1} h' -f ((Get-Date) - $os.LastBootUpTime).TotalHours
    }
}
function Get-LiveLoad {
    $cpu = (Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'").PercentProcessorTime
    $os = Get-CimInstance Win32_OperatingSystem
    $ram = [math]::Round(100 - ($os.FreePhysicalMemory / $os.TotalVisibleMemorySize * 100))
    $gpu = $null
    try {
        $e = Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction Stop | Where-Object { $_.Name -like '*engtype_3D' }
        $gpu = [math]::Min(100, [int](($e | Measure-Object UtilizationPercentage -Sum).Sum))
    } catch {}
    [pscustomobject]@{ Cpu = [int]$cpu; Ram = $ram; Gpu = $gpu }
}

function Get-HardwareDetails {
    function Row($k, $v) { [pscustomobject]@{ k = "$k"; v = "$v" } }
    function Day($d) { if ($d) { $d.ToString('dd/MM/yyyy') } else { 'date inconnue' } }
    $cpu = Get-CimInstance Win32_Processor -Property Name, NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed, L2CacheSize, L3CacheSize, VirtualizationFirmwareEnabled | Select-Object -First 1
    $cs = Get-CimInstance Win32_ComputerSystem
    $os = Get-CimInstance Win32_OperatingSystem
    $sections = @()

    $sections += [pscustomobject]@{ Title = 'Processeur'; Icon = 'cpu'; Rows = @(
        (Row 'Modèle' "$($cpu.Name)".Trim()), (Row 'Cœurs / threads' "$($cpu.NumberOfCores) / $($cpu.NumberOfLogicalProcessors)"),
        (Row 'Fréquence de base' ('{0:N2} GHz' -f ($cpu.MaxClockSpeed / 1000))), (Row 'Cache L2 / L3' ('{0} Ko / {1} Mo' -f $cpu.L2CacheSize, [math]::Round($cpu.L3CacheSize / 1024))),
        (Row 'Virtualisation' $(if ($cpu.VirtualizationFirmwareEnabled -or $cs.HypervisorPresent) { 'Activée' } else { 'Désactivée' }))) }

    $cls = 'HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    foreach ($g in @(Get-CimInstance Win32_VideoController)) {
        $vram = $null
        foreach ($k in (Get-RegSubKeys $cls | Where-Object { $_ -match '^\d{4}$' })) {
            if ("$((Get-RegValue "$cls\$k" 'DriverDesc').Value)" -eq $g.Name) {
                $q = (Get-RegValue "$cls\$k" 'HardwareInformation.qwMemorySize').Value
                if (-not $q) { $q = (Get-RegValue "$cls\$k" 'HardwareInformation.MemorySize').Value; if ($q -is [byte[]]) { $q = [BitConverter]::ToUInt32($q, 0) } }
                if ($q) { $vram = '{0:N1} Go' -f ([double]$q / 1GB) }
            }
        }
        $drvDate = Day $g.DriverDate
        $sections += [pscustomobject]@{ Title = 'Carte graphique'; Icon = 'gpu'; Rows = @(
            (Row 'Modèle' $g.Name), (Row 'Mémoire vidéo' $(if ($vram) { $vram } else { 'Partagée' })),
            (Row 'Pilote' "$($g.DriverVersion) ($drvDate)"), (Row 'Résolution' "$($g.CurrentHorizontalResolution) x $($g.CurrentVerticalResolution)")) }
    }

    $mods = @(Get-CimInstance Win32_PhysicalMemory)
    $memRows = @((Row 'Total' ('{0:N1} Go' -f ($cs.TotalPhysicalMemory / 1GB))), (Row 'Barrettes' $mods.Count))
    foreach ($m in $mods) { $memRows += Row $m.DeviceLocator ('{0} Go - {1} MT/s - {2}' -f [math]::Round($m.Capacity / 1GB), $m.ConfiguredClockSpeed, "$($m.Manufacturer)".Trim()) }
    $sections += [pscustomobject]@{ Title = 'Mémoire'; Icon = 'ram'; Rows = $memRows }

    $diskRows = @()
    foreach ($d in @(Get-GTDisks)) { $diskRows += Row $d.Name ('{0} - {1:N0} Go - {2}' -f $d.Type, ($d.Size / 1GB), $d.Health) }
    foreach ($v in @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveType -eq 'Fixed' -and $_.DriveLetter })) {
        $diskRows += Row "Volume $($v.DriveLetter):" ('{0:N0} Go libres sur {1:N0} Go' -f ($v.SizeRemaining / 1GB), ($v.Size / 1GB))
    }
    $sections += [pscustomobject]@{ Title = 'Stockage'; Icon = 'disk'; Rows = $diskRows }

    $bb = Get-CimInstance Win32_BaseBoard; $bios = Get-CimInstance Win32_BIOS
    $sections += [pscustomobject]@{ Title = 'Carte mère'; Icon = 'board'; Rows = @(
        (Row 'Fabricant' $cs.Manufacturer), (Row 'Modèle' $cs.Model), (Row 'Carte mère' "$($bb.Manufacturer) $($bb.Product)"),
        (Row 'BIOS' "$($bios.SMBIOSBIOSVersion) ($(Day $bios.ReleaseDate))")) }

    $sections += [pscustomobject]@{ Title = 'Écran'; Icon = 'monitor'; Rows = @(
        (Row 'Mode actuel' ([GTNative]::CurrentMode())), (Row 'Fréquence max' "$([GTNative]::MaxFrequency()) Hz")) }

    $netRows = @()
    foreach ($a in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue)) { $netRows += Row $a.Name ('{0} - {1} - {2}' -f $a.InterfaceDescription, $a.Status, $a.LinkSpeed) }
    if ($netRows) { $sections += [pscustomobject]@{ Title = 'Réseau'; Icon = 'net'; Rows = $netRows } }

    $bat = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($bat) { $sections += [pscustomobject]@{ Title = 'Batterie'; Icon = 'battery'; Rows = @((Row 'Charge' "$($bat.EstimatedChargeRemaining) %"), (Row 'État' $(if ($bat.BatteryStatus -eq 2) { 'Sur secteur' } else { 'Sur batterie' }))) } }

    $sections += [pscustomobject]@{ Title = 'Windows'; Icon = 'windows'; Rows = @(
        (Row 'Édition' $os.Caption), (Row 'Version' "$((Get-RegValue 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'DisplayVersion').Value) (build $($os.BuildNumber))"),
        (Row 'Installé le' (Day $os.InstallDate)), (Row 'Démarré depuis' ('{0:N1} h' -f ((Get-Date) - $os.LastBootUpTime).TotalHours))) }
    return , $sections
}
