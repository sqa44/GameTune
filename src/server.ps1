# GameTune - serveur local de l'interface web (127.0.0.1 uniquement, protégé par jeton)
param([switch]$NoElevate, [switch]$NoBrowser, [int]$Port = 0)

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $here 'core.ps1')
. (Join-Path $here 'extras.ps1')

if (-not $NoElevate -and -not (Test-GTAdmin)) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$($MyInvocation.MyCommand.Path)`""
    exit
}
Add-Type -AssemblyName System.Drawing

$script:UiDir = Join-Path $here 'ui'
# Lancé par GameTune.exe : jeton fourni par la fenêtre, et arrêt du moteur quand elle se ferme
$script:Token = if ($env:GT_TOKEN -match '^[0-9a-f]{32}$') { $env:GT_TOKEN } else { [guid]::NewGuid().ToString('N') }
$script:HostProc = if ($env:GT_HOST_PID) { Get-Process -Id ([int]$env:GT_HOST_PID) -ErrorAction SilentlyContinue } else { $null }
$env:GT_TOKEN = $null; $env:GT_HOST_PID = $null
if (-not $Port) { $tl = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $tl.Start(); $Port = $tl.LocalEndpoint.Port; $tl.Stop() }
$script:Port = $Port

$script:GTLogHook = { param($l) }      # le journal est écrit dans le fichier, rien à afficher ici

$script:StatusCache = $null
$script:Games = @()
$script:Startup = @()
$script:Health = $null
$script:Apps = @()
$script:Scan = $null
$script:GameScans = @()
$script:LongTasks = @{}
$script:IconCache = @{}
$script:RpDone = $false
$script:LastBeat = Get-Date
$script:Started = $false
$script:Running = $true

# ---------------------------------------------------------------- utilitaires HTTP
function Send-Bytes($Ctx, [byte[]]$Bytes, [string]$Type, [int]$Code = 200) {
    $r = $Ctx.Response
    $r.StatusCode = $Code; $r.ContentType = $Type
    $r.Headers['Cache-Control'] = 'no-store'
    $r.Headers['X-Content-Type-Options'] = 'nosniff'
    $r.ContentLength64 = $Bytes.Length
    $r.OutputStream.Write($Bytes, 0, $Bytes.Length)
    $r.OutputStream.Close()
}
function Send-Json($Ctx, $Obj, [int]$Code = 200) {
    $j = ConvertTo-Json -InputObject $Obj -Depth 8 -Compress
    if (-not $j) { $j = 'null' }
    Send-Bytes $Ctx ([Text.Encoding]::UTF8.GetBytes($j)) 'application/json; charset=utf-8' $Code
}
function Get-Mime([string]$Ext) {
    switch ($Ext.ToLower()) { '.html' { 'text/html; charset=utf-8' } '.css' { 'text/css; charset=utf-8' } '.js' { 'application/javascript; charset=utf-8' }
        '.svg' { 'image/svg+xml' } '.png' { 'image/png' } '.jpg' { 'image/jpeg' } '.ico' { 'image/x-icon' } default { 'application/octet-stream' } }
}

# ---------------------------------------------------------------- lectures longues en arrière-plan
# Chacune tourne dans son propre fil : le serveur reste disponible, la page redemande jusqu'à ce que ce soit prêt.
$script:BgCmd = @{
    tweaks   = 'Get-GTTweakStatus -Fast'
    features = 'Test-GTTweak (Get-GTTweak "obsolete_features")'
    sysinfo  = '$d = Get-SystemSummary; $d.Keys | ForEach-Object { [pscustomobject]@{ k = $_; v = "$($d[$_])" } }'
    hardware = 'Get-HardwareDetails | ForEach-Object { $_ }'
    health   = 'Get-HealthReport | ForEach-Object { $_ }'
    apps     = 'Get-GTApps'
    sizes    = '$h = @{}; foreach ($t in $script:GTCleanTargets) { if ($t.Kind -eq "clean") { $h[$t.Id] = Get-CleanSize $t } }; $h'
}
$script:BgInit = "if (-not `$global:GTReady) { . '$($here -replace "'", "''")\core.ps1'; . '$($here -replace "'", "''")\extras.ps1'; `$script:GTLogHook = { param(`$l) }; `$global:GTReady = `$true }`n"
$script:Bg = @{}
$script:Pool = [RunspaceFactory]::CreateRunspacePool(1, 3); $script:Pool.ApartmentState = 'STA'; $script:Pool.ThreadOptions = 'ReuseThread'; $script:Pool.Open()
function Start-Bg([string]$Name) {
    if ($script:Bg[$Name]) { return }
    $ps = [PowerShell]::Create(); $ps.RunspacePool = $script:Pool
    $null = $ps.AddScript($script:BgInit + $script:BgCmd[$Name], $false)
    $script:Bg[$Name] = [pscustomobject]@{ Ps = $ps; Wait = $ps.BeginInvoke() }
}
function Receive-Bg([string]$Name) {
    $j = $script:Bg[$Name]; $script:Bg.Remove($Name)
    try { $out = @($j.Ps.EndInvoke($j.Wait)) } finally { $j.Ps.Dispose() }
    switch ($Name) {
        'tweaks' { $script:StatusCache = $out; return , $out }
        'health' { $script:Health = [pscustomobject]@{ At = (Get-Date).ToString('HH:mm'); Checks = $out }; return $script:Health }
        'sizes'  { return $out[0] }
        'features' {
            $s = @($script:StatusCache | Where-Object { $_ -and $_.Id -eq 'obsolete_features' })[0]
            if ($s -and $s.Wait) { $s.Active = [bool]$out[0]; $s.Wait = $false }      # sinon : déjà relu après une modification
            return $s
        }
        'apps'   {
            $script:Apps = @($out[0].Apps); $i = 0
            return [pscustomobject]@{ Hidden = $out[0].Hidden; Apps = @($script:Apps | ForEach-Object { [pscustomobject]@{ Id = $_.Id; N = $i; Kind = $_.Kind; Name = $_.Name; Publisher = $_.Publisher; Size = $_.Size; Date = $_.Date; Why = $_.Why; HasIcon = [bool]$_.IconSrc }; $i++ }) }
        }
        default    { return , $out }
    }
}
function Invoke-Bg([string]$Name, [bool]$Refresh) {
    if (-not $script:BgCmd.ContainsKey($Name)) { throw 'Lecture inconnue' }
    if (-not $Refresh -and -not $script:Bg[$Name]) {
        if ($Name -eq 'tweaks' -and $script:StatusCache) { return [pscustomobject]@{ Done = $true; Data = $script:StatusCache } }
        if ($Name -eq 'health' -and $script:Health) { return [pscustomobject]@{ Done = $true; Data = $script:Health } }
    }
    Start-Bg $Name
    if (-not $script:Bg[$Name].Wait.AsyncWaitHandle.WaitOne(40)) { return [pscustomobject]@{ Done = $false } }
    [pscustomobject]@{ Done = $true; Data = (Receive-Bg $Name) }
}

# ---------------------------------------------------------------- état des optimisations
function Get-StatusList {
    if ($script:Bg['tweaks']) { $null = Receive-Bg 'tweaks' }      # analyse en cours : on attend son résultat
    if (-not $script:StatusCache) { $script:StatusCache = @(Get-GTTweakStatus -Fast) }
    return , $script:StatusCache
}
function Update-StatusFor($Ids) {
    $state = Get-GTState
    foreach ($s in @($script:StatusCache)) {
        if ($Ids -contains $s.Id) {
            $s.Active = Test-GTTweak (Get-GTTweak $s.Id); $s.Wait = $false
            $s.Mine = $state.applied.ContainsKey($s.Id)
            $s.Status = if ($s.Mine) { 'Appliquée' } elseif ($s.Active) { 'Déjà active' } else { 'Inactive' }
        }
    }
}
function Invoke-TweakBatch([string[]]$Ids, [bool]$Enable, [bool]$RestorePoint) {
    $null = Get-StatusList
    $res = @(); $rpError = $null; $reboot = @()
    if ($Enable -and $RestorePoint -and -not $script:RpDone) {
        try { New-GTRestorePoint 'GameTune - avant optimisation' } catch { $rpError = $_.Exception.Message; Write-GTLog "Point de restauration impossible : $rpError" }
        $script:RpDone = $true
    }
    foreach ($id in $Ids) {
        $t = Get-GTTweak $id
        if (-not $t) { continue }
        try {
            if ($Enable) { Enable-GTTweak $id; if ($t.Reboot) { $reboot += $t.Reboot } } else { Disable-GTTweak $id }
            $res += [pscustomobject]@{ Id = $id; Ok = $true; Error = $null }
        } catch { $res += [pscustomobject]@{ Id = $id; Ok = $false; Error = $_.Exception.Message } }
    }
    Update-StatusFor $Ids
    $rb = if ($reboot -contains 'Redémarrage') { 'Redémarrage' } elseif ($reboot -contains 'Déconnexion') { 'Déconnexion' } else { $null }
    return [pscustomobject]@{ Results = $res; Status = $script:StatusCache; RestorePointError = $rpError; Reboot = $rb }
}

function Get-GameIconPng([int]$Id) {
    if ($script:IconCache.ContainsKey($Id)) { return $script:IconCache[$Id] }
    $g = $script:Games[$Id]; $bytes = $null
    try {
        $bmp = $null
        if ($g.Launcher -match 'Riot') {
            $slug = ($g.Name.ToLower() -replace '[^a-z0-9]+', '_').Trim('_')
            $ico = Get-ChildItem "$env:ProgramData\Riot Games\Metadata" -Recurse -Filter *.ico -ErrorAction SilentlyContinue |
                Where-Object { $_.Directory.Name -like "$slug*" } | Select-Object -First 1
            if ($ico) { $bmp = (New-Object Drawing.Icon($ico.FullName, 256, 256)).ToBitmap() }
        }
        if (-not $bmp) {
            $exe = if ($g.Launcher -eq 'GOG' -and $g.Launch -and (Test-Path -LiteralPath $g.Launch)) { $g.Launch } else { Find-GameExe $g.Path }
            if ($exe) { $bmp = ([Drawing.Icon]::ExtractAssociatedIcon($exe)).ToBitmap() }
        }
        if ($bmp) { $ms = New-Object IO.MemoryStream; $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png); $bytes = $ms.ToArray() }
    } catch {}
    $script:IconCache[$Id] = $bytes
    return $bytes
}

# Élément d'une liste d'après le numéro envoyé par la page
function Get-ListItem($List, $Id, [string]$What) {
    $n = -1
    if (-not [int]::TryParse("$Id", [ref]$n) -or $n -lt 0 -or $n -ge @($List).Count) { throw "$What introuvable : recharge la page." }
    return @($List)[$n]
}
# Rend à Windows la mémoire d'une analyse terminée ou annulée
function Clear-Memory { [GC]::Collect(); [GC]::WaitForPendingFinalizers(); [GC]::Collect() }

function Get-ScanState {
    $s = $script:Scan; if (-not $s) { return [pscustomobject]@{ Running = $false; Ready = $false } }
    [pscustomobject]@{ Running = -not $s.Done; Ready = ($s.Done -and $null -ne $s.Root); Drive = $s.RootPath.Substring(0, 1); Bytes = $s.Bytes; Files = $s.Files; Now = $s.Now; Denied = $s.Denied }
}

# ---------------------------------------------------------------- API
$script:Api = @{
    'init'        = { [pscustomobject]@{ Admin = (Test-GTAdmin); Computer = $env:COMPUTERNAME; User = $env:USERNAME } }
    'heartbeat'   = { $script:LastBeat = Get-Date; $script:Started = $true; @{ ok = 1 } }
    'quit'        = { $script:Running = $false; @{ ok = 1 } }
    'bg'          = { param($b) Invoke-Bg "$($b.job)" ([bool]$b.refresh) }
    'tweaks/apply'    = { param($b) Invoke-TweakBatch @($b.ids) $true ([bool]$b.restorePoint) }
    'tweaks/revert'   = { param($b) Invoke-TweakBatch @($b.ids) $false $false }
    'tweaks/revertAll' = {
        $state = Get-GTState
        $ids = @($state.applied.Keys); $profiles = @($state.profiles.Keys); $bad = 0
        $null = Get-StatusList
        foreach ($id in $ids) { try { Disable-GTTweak $id } catch { $bad++; Write-GTLog "  ! $($_.Exception.Message)" } }
        foreach ($p in $profiles) { try { Remove-GameProfile $p } catch { $bad++; Write-GTLog "  ! $($_.Exception.Message)" } }
        Update-StatusFor $ids
        [pscustomobject]@{ Tweaks = $ids.Count; Profiles = $profiles.Count; Failed = $bad }
    }
    'checkup'         = { @($script:GTCleanTargets | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Name = $_.Name; Desc = $_.Desc; Kind = $_.Kind; Default = [bool]$_.Default } }) }
    'checkup/run'     = { param($b)
        $t = Get-GTCleanTarget $b.id
        if (-not $t) { throw 'Élément inconnu' }
        if ($t.Kind -eq 'long') {
            $p = Invoke-Clean $t; $script:LongTasks[$t.Id] = $p
            Write-GTLog "Check-up : $($t.Name) lancé"
            return [pscustomobject]@{ Started = $true }
        }
        if ($t.Kind -eq 'action') { $msg = Invoke-Clean $t; Write-GTLog "Check-up : $($t.Name) - $msg"; return [pscustomobject]@{ Message = "$msg"; Freed = 0 } }
        $before = Get-CleanSize $t; Invoke-Clean $t | Out-Null; $after = Get-CleanSize $t
        $freed = [math]::Max(0, $before - $after)
        $msg = if ($before -eq 0) { 'Rien à nettoyer' } else { "$(Format-Size $freed) libérés" }
        if ($script:LastCleanLocked -gt 0 -and $after -gt 0) { $msg += " · $(Format-Size $after) en cours d'utilisation (fermez jeux, navigateurs et Discord puis relancez)" }
        Write-GTLog "Check-up : $($t.Name) - $msg"
        [pscustomobject]@{ Message = $msg; Freed = $freed; Left = $after }
    }
    'checkup/status'  = { param($b)
        $p = $script:LongTasks[$b.id]
        if (-not $p) { return [pscustomobject]@{ Running = $false; Message = '' } }
        $msg = Get-LongTaskLog $b.id
        if ($p.HasExited) { $script:LongTasks.Remove($b.id); Write-GTLog "Check-up : $($b.id) terminé (code $($p.ExitCode))" }
        [pscustomobject]@{ Running = -not $p.HasExited; Message = $msg; ExitCode = $(if ($p.HasExited) { $p.ExitCode } else { $null }) }
    }
    'games'           = {
        $script:Games = @(Get-InstalledGames); $script:IconCache = @{}; $i = 0
        @($script:Games | ForEach-Object { [pscustomobject]@{ Id = $i; Name = $_.Name; Launcher = $_.Launcher; Path = $_.Path; HasArt = [bool]$_.Art; CanLaunch = [bool]$_.Launch }; $i++ })
    }
    'games/exe'       = { param($b) $g = Get-ListItem $script:Games $b.id 'Jeu'; [pscustomobject]@{ Exe = "$(Find-GameExe $g.Path)" } }
    'games/launch'    = { param($b) $g = Get-ListItem $script:Games $b.id 'Jeu'; if (-not $g.Launch) { throw 'Lancement direct indisponible : utilisez le lanceur du jeu.' }; Start-Process $g.Launch; Write-GTLog "Lancement : $($g.Name)"; @{ ok = 1 } }
    'games/folder'    = { param($b) $g = Get-ListItem $script:Games $b.id 'Jeu'; if (-not (Test-Path -LiteralPath $g.Path)) { throw 'Dossier introuvable.' }; Start-Process explorer.exe "`"$($g.Path)`""; @{ ok = 1 } }
    'profiles'        = { @(Get-GameProfiles) }
    'profiles/set'    = { param($b)
        $p = "$($b.path)".Trim('"', ' ')
        if (-not $p.ToLower().EndsWith('.exe')) { throw "Indiquez le chemin complet de l'exécutable (.exe)." }
        Set-GameProfile $p ([bool]$b.cpu) ([bool]$b.gpu) ([bool]$b.dscp)
        @(Get-GameProfiles)
    }
    'profiles/remove' = { param($b) Remove-GameProfile "$($b.path)"; @(Get-GameProfiles) }
    'boost/toggle'    = { if ($script:GTBoosted.Count -gt 0) { Stop-GameBoost; $n = 0 } else { $n = Start-GameBoost }; [pscustomobject]@{ Count = $n } }
    'startup'         = {
        $script:Startup = @(Get-StartupApps); $i = 0
        @($script:Startup | ForEach-Object { [pscustomobject]@{ Id = $i; Name = $_.Name; Command = $_.Command; Scope = $_.Scope; Enabled = $_.Enabled }; $i++ })
    }
    'startup/set'     = { param($b) $a = Get-ListItem $script:Startup $b.id 'Programme'; Set-StartupAppEnabled $a ([bool]$b.enabled); $a.Enabled = [bool]$b.enabled; @{ ok = 1 } }
    # --- santé
    'open/tool'       = { param($b)
        $tools = @{ reliability = @('perfmon.exe', '/rel'); devices = @('mmc.exe', 'devmgmt.msc'); apps = @('explorer.exe', 'ms-settings:appsfeatures') }
        $x = $tools["$($b.tool)"]; if (-not $x) { throw 'Outil inconnu' }
        Start-Process $x[0] $x[1]; @{ ok = 1 }
    }
    # --- applications (la page n'envoie qu'un identifiant, jamais une commande)
    'apps/remove'     = { param($b) $a = $script:Apps | Where-Object { $_.Id -eq "$($b.id)" } | Select-Object -First 1; if (-not $a) { throw 'Application inconnue' }; Remove-GTApp $a }
    'apps/present'    = { param($b) $a = $script:Apps | Where-Object { $_.Id -eq "$($b.id)" } | Select-Object -First 1; [pscustomobject]@{ Present = $(if ($a) { Test-GTAppPresent $a } else { $false }) } }
    # --- stockage
    'storage'         = { [pscustomobject]@{ Drives = @(Get-GTDrives); Scan = (Get-ScanState) } }
    'storage/scan'    = { param($b)
        $d = @(Get-GTDrives | Where-Object { $_.Letter -eq "$($b.drive)" })[0]; if (-not $d) { throw 'Disque inconnu' }
        Initialize-GTScan; if ($script:Scan) { $script:Scan.Cancel() }
        $script:Scan = New-Object GTScan; $script:Scan.Start("$($d.Letter):"); Get-ScanState
    }
    'storage/cancel'  = { if ($script:Scan) { $script:Scan.Cancel() }; $script:Scan = $null; Clear-Memory; Get-ScanState }
    'storage/status'  = { Get-ScanState }
    'storage/dir'     = { param($b)
        $s = $script:Scan; if (-not $s -or -not $s.Done) { throw 'Analyse le disque d''abord.' }
        $parts = [string[]]@($b.path | Where-Object { $_ }); $n = $s.Find($parts); if (-not $n) { throw 'Dossier introuvable.' }
        $kids = @($n.Kids | Select-Object -First 60); $shown = ($kids | Measure-Object Size -Sum).Sum
        [pscustomobject]@{ Size = $n.Size; Files = $n.Files; Rest = [math]::Max(0, $n.Size - [long]$shown); Items = @($kids | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Size = $_.Size; Files = $_.Files; File = $_.IsFile; Open = [bool]($_.Kids -and $_.Kids.Count); Hint = "$($script:FolderHints[$_.Name.ToLower()])" } }) }
    }
    'storage/files'   = { $s = $script:Scan; if (-not $s -or -not $s.Done) { throw 'Analyse le disque d''abord.' }; , @($s.Biggest(60) | ForEach-Object { [pscustomobject]@{ Path = $_.Path; Size = $_.Size; Date = $_.Date.ToString('dd/MM/yyyy') } }) }
    'storage/open'    = { param($b)
        $s = $script:Scan; if (-not $s) { throw 'Analyse le disque d''abord.' }
        # seuls les chemins trouvés par l'analyse peuvent être ouverts
        $p = if ($null -ne $b.file) { (Get-ListItem $s.Biggest(60) $b.file 'Fichier').Path } else { $parts = [string[]]@($b.path | Where-Object { $_ }); if ($s.Find($parts)) { $s.RootPath + ($parts -join '\') } }
        if (-not $p -or -not (Test-Path -LiteralPath $p)) { throw 'Introuvable : il a peut-être été déplacé ou supprimé.' }
        if ((Test-Path -LiteralPath $p -PathType Container)) { Start-Process explorer.exe "`"$p`"" } else { Start-Process explorer.exe "/select,`"$p`"" }
        @{ ok = 1 }
    }
    'storage/games'   = { param($b)
        if ($b.start -or -not $script:GameScans) {
            Initialize-GTScan; $script:Games = @(Get-InstalledGames); $script:IconCache = @{}; $i = -1
            $script:GameScans = @($script:Games | ForEach-Object { $i++; if ($_.Path -and (Test-Path -LiteralPath $_.Path)) { $s = New-Object GTScan; $s.Start($_.Path); [pscustomobject]@{ Id = $i; Name = $_.Name; Launcher = $_.Launcher; Path = $_.Path; Scan = $s } } })
        }
        [pscustomobject]@{ Done = -not @($script:GameScans | Where-Object { -not $_.Scan.Done }).Count
            Games = @($script:GameScans | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Name = $_.Name; Launcher = $_.Launcher; Path = $_.Path; Size = $_.Scan.Bytes } }) }
    }
    'restore'         = { @(Get-GTRestorePoints) }
    'restore/create'  = { New-GTRestorePoint 'GameTune - manuel'; @(Get-GTRestorePoints) }
    'restore/open'    = { Start-Process rstrui.exe; @{ ok = 1 } }
    'log'             = { Get-GTLogTail 250 }
}

function Invoke-Request($Ctx) {
    $req = $Ctx.Request
    if (-not [Net.IPAddress]::IsLoopback($req.RemoteEndPoint.Address)) { Send-Json $Ctx @{ error = 'Accès réservé à ce PC' } 403; return }
    $hostHdr = "$($req.Headers['Host'])"
    if ($hostHdr -ne "localhost:$script:Port" -and $hostHdr -ne "127.0.0.1:$script:Port") { Send-Json $Ctx @{ error = 'Hôte refusé' } 403; return }
    $path = $req.Url.AbsolutePath

    if ($path.StartsWith('/api/')) {
        $tok = "$($req.Headers['X-GT-Token'])"; if (-not $tok) { $tok = "$($req.QueryString['t'])" }
        if ($tok -ne $script:Token) { Send-Json $Ctx @{ error = 'Jeton invalide' } 403; return }
        $name = $path.Substring(5)

        if ($name -eq 'appicon') {
            $n = -1; $null = [int]::TryParse("$($req.QueryString['n'])", [ref]$n); $bytes = $null
            if ($n -ge 0 -and $n -lt $script:Apps.Count) { $bytes = Get-GTAppIcon $script:Apps[$n] }
            if ($bytes) { Send-Bytes $Ctx $bytes 'image/png' } else { Send-Json $Ctx @{ error = 'introuvable' } 404 }
            return
        }
        if ($name -eq 'art' -or $name -eq 'icon') {
            $id = [int]$req.QueryString['id']; $bytes = $null; $type = 'image/png'
            if ($id -ge 0 -and $id -lt $script:Games.Count) {
                if ($name -eq 'art') { $a = $script:Games[$id].Art; if ($a -and (Test-Path -LiteralPath $a)) { $bytes = [IO.File]::ReadAllBytes($a); $type = 'image/jpeg' } }
                else { $bytes = Get-GameIconPng $id }
            }
            if ($bytes) { Send-Bytes $Ctx $bytes $type } else { Send-Json $Ctx @{ error = 'introuvable' } 404 }
            return
        }

        $h = $script:Api[$name]
        if (-not $h) { Send-Json $Ctx @{ error = "API inconnue : $name" } 404; return }
        $body = $null
        if ($req.HasEntityBody) {
            $sr = New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)
            $txt = $sr.ReadToEnd(); $sr.Close()
            if ($txt) { $body = $txt | ConvertFrom-Json }
        }
        if (-not $body) { $body = [pscustomobject]@{} }
        try {
            $res = & $h $body
            Send-Json $Ctx $res
        } catch {
            Write-GTLog "ERREUR [$name] : $($_.Exception.Message)"
            Send-Json $Ctx @{ error = $_.Exception.Message } 500
        }
        return
    }

    # fichiers statiques de l'interface
    $rel = if ($path -eq '/' -or $path -eq '') { 'index.html' } else { [Uri]::UnescapeDataString($path.TrimStart('/')) }
    if ($rel -match '\.\.' -or $rel -match '[:\\]') { Send-Json $Ctx @{ error = 'refusé' } 403; return }
    $file = Join-Path $script:UiDir $rel
    if (Test-Path -LiteralPath $file -PathType Leaf) { Send-Bytes $Ctx ([IO.File]::ReadAllBytes($file)) (Get-Mime ([IO.Path]::GetExtension($file))) }
    else { Send-Json $Ctx @{ error = 'introuvable' } 404 }
}

# ---------------------------------------------------------------- démarrage
$listener = New-Object Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Start()
$url = "http://localhost:$Port/?t=$script:Token"
Write-GTLog "--- GameTune (interface web) démarré sur le port $Port ---"

# Moteur de fenêtre : n'importe quel navigateur Chromium installé, lancé en "mode application"
# (fenêtre dédiée sans barre d'adresse, profil séparé : aucun accès aux onglets ni aux comptes de l'utilisateur).
function Find-AppEngine {
    $cands = @()
    foreach ($exe in 'msedge.exe', 'chrome.exe', 'brave.exe', 'vivaldi.exe', 'chromium.exe') {
        foreach ($hive in 'HKLM', 'HKCU') {
            $v = (Get-RegValue "$hive\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$exe" '(default)').Value
            if ($v) { $cands += "$v".Trim('"') }
        }
    }
    $cands += "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
              "$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe",
              "$env:ProgramFiles\BraveSoftware\Brave-Browser\Application\brave.exe", "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\Application\brave.exe",
              "$env:LOCALAPPDATA\Vivaldi\Application\vivaldi.exe"
    $cands | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
}
if (-not $NoBrowser) {
    $engine = Find-AppEngine
    $prof = Join-Path $script:GTDataDir 'fenetre'
    if ($engine) {
        Write-GTLog "Fenêtre d'application via $(Split-Path $engine -Leaf)"
        $a = "--app=$url --user-data-dir=`"$prof`" --window-size=1400,900 --no-first-run --no-default-browser-check --disable-sync " +
             "--disable-background-networking --disable-component-update --disable-default-apps --disable-extensions --disable-features=Translate,msEdgeSidebarV2 " +
             "--hide-crash-restore-bubble --class=GameTuneLocal"
        Start-Process -FilePath $engine -ArgumentList $a
    } else {
        Write-GTLog 'Aucun navigateur Chromium trouvé : ouverture dans le navigateur par défaut'
        Start-Process $url
    }
} else { Write-Host "URL : $url" }

Start-GTLoad $Port $script:Token
Start-Bg 'tweaks'; Start-Bg 'sysinfo'      # prêts (ou presque) quand la page les demandera
$startedAt = Get-Date
try {
    while ($script:Running) {
        $async = $listener.BeginGetContext($null, $null)
        while (-not $async.AsyncWaitHandle.WaitOne(1000)) {
            if ($script:HostProc) { if ($script:HostProc.HasExited) { $script:Running = $false; break }; continue }
            # via un navigateur : une page cachée plus de 5 min ne donne signe de vie qu'une fois par minute
            $idle = ((Get-Date) - $script:LastBeat).TotalSeconds
            if (($script:Started -and $idle -gt 100) -or (-not $script:Started -and ((Get-Date) - $startedAt).TotalSeconds -gt 120)) { $script:Running = $false; break }
        }
        if (-not $script:Running) { break }
        $ctx = $listener.EndGetContext($async)
        try { Invoke-Request $ctx } catch { try { Send-Json $ctx @{ error = $_.Exception.Message } 500 } catch {} }
    }
} finally {
    if ($script:GTBoosted.Count -gt 0) { Stop-GameBoost }
    $listener.Stop()
    Write-GTLog '--- GameTune fermé ---'
}
