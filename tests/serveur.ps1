# Serveur local : réponses de l'API et refus de tout ce qui ne vient pas de l'interface
. (Join-Path $PSScriptRoot 'outils.ps1')
$l = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $l.Start(); $Port = $l.LocalEndpoint.Port; $l.Stop()
$Jeton = [guid]::NewGuid().ToString('N')
$env:GT_TOKEN = $Jeton; $env:GT_HOST_PID = "$PID"          # le serveur s'arrête tout seul si ce test s'arrête
$Serveur = Start-Process powershell.exe -PassThru -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $Racine 'src\server.ps1')`" -NoElevate -NoBrowser -Port $Port"
$env:GT_TOKEN = $null; $env:GT_HOST_PID = $null

# requête HTTP brute : permet d'envoyer un faux hôte ou un chemin non nettoyé
function Send-Requete([string]$Methode, [string]$Chemin, [string]$Hote = "localhost:$Port", [string]$Cle = $Jeton, [string]$Corps = '') {
    $c = New-Object Net.Sockets.TcpClient('127.0.0.1', $Port)
    try {
        $s = $c.GetStream(); $s.ReadTimeout = 60000
        $octets = [Text.Encoding]::UTF8.GetBytes($Corps)
        $tete = "$Methode $Chemin HTTP/1.1`r`nHost: $Hote`r`nConnection: close`r`n"
        if ($Cle) { $tete += "X-GT-Token: $Cle`r`n" }
        if ($Methode -eq 'POST') { $tete += "Content-Type: application/json`r`nContent-Length: $($octets.Length)`r`n" }
        $b = [Text.Encoding]::ASCII.GetBytes("$tete`r`n"); $s.Write($b, 0, $b.Length); $s.Write($octets, 0, $octets.Length)
        $r = (New-Object IO.StreamReader($s, [Text.Encoding]::UTF8)).ReadToEnd()
        $i = $r.IndexOf("`r`n`r`n")
        [pscustomobject]@{ Code = [int]($r -split ' ')[1]; Corps = $(if ($i -ge 0) { $r.Substring($i + 4) } else { '' }) }
    } finally { $c.Close() }
}
function Invoke-Api([string]$Nom, $Donnees = @{}) {
    $r = Send-Requete 'POST' "/api/$Nom" -Corps (ConvertTo-Json $Donnees -Compress)
    if ($r.Code -ne 200) { throw "HTTP $($r.Code) : $($r.Corps)" }
    $r.Corps | ConvertFrom-Json
}

try {
    $attente = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        try { $null = Invoke-Api 'init'; break } catch { if ($attente.Elapsed.TotalSeconds -gt 40) { throw 'le serveur ne démarre pas' }; Start-Sleep -Milliseconds 200 }
    }
    Write-Host "Serveur local (prêt en $([int]$attente.Elapsed.TotalMilliseconds) ms)"

    Test-Cas 'Répond avec le bon jeton' { (Invoke-Api 'init').Computer -eq $env:COMPUTERNAME }
    Test-Cas 'Page d''accueil servie' { $r = Send-Requete 'GET' '/' -Cle ''; ($r.Code -eq 200) -and $r.Corps.Contains('GameTune') }
    Test-Cas 'Requête sans jeton refusée' { (Send-Requete 'POST' '/api/init' -Cle '').Code -eq 403 }
    Test-Cas 'Mauvais jeton refusé' { (Send-Requete 'POST' '/api/init' -Cle ('0' * 32)).Code -eq 403 }
    # refusé par Windows (400) ou par GameTune (403), jamais servi
    Test-Cas 'Hôte inconnu refusé' { foreach ($h in "exemple.com:$Port", "localhost.exemple.com:$Port") { Assert-Vrai ((Send-Requete 'POST' '/api/init' -Hote $h).Code -in 400, 403) "$h accepté" } }
    Test-Cas 'Impossible de sortir du dossier de l''interface' {
        foreach ($c in '/../core.ps1', '/..%2fcore.ps1', '/%2e%2e/server.ps1', '/ui/..\..\core.ps1') {
            $r = Send-Requete 'GET' $c -Cle ''
            Assert-Vrai ($r.Code -ne 200 -and -not $r.Corps.Contains('function ')) "$c a été servi"
        }
    }
    Test-Cas 'API inconnue : 404' { (Send-Requete 'POST' '/api/inexistante').Code -eq 404 }
    Test-Cas 'Numéro de jeu ou de programme hors limites refusé' {
        foreach ($a in @(@('games/launch', @{ id = 999 }), @('games/exe', @{ id = -1 }), @('startup/set', @{ id = 999; enabled = $true }))) {
            $r = Send-Requete 'POST' "/api/$($a[0])" -Corps (ConvertTo-Json $a[1] -Compress)
            Assert-Egal $r.Code 500 "$($a[0]) $($a[1].id)"
        }
    }
    Test-Cas 'Analyse des réglages en arrière-plan, sans bloquer le serveur' {
        $r = Invoke-Api 'bg' @{ job = 'tweaks' }; $lent = 0
        while (-not $r.Done) {
            $w = [Diagnostics.Stopwatch]::StartNew(); $null = Invoke-Api 'heartbeat'; if ($w.ElapsedMilliseconds -gt $lent) { $lent = $w.ElapsedMilliseconds }
            Start-Sleep -Milliseconds 150; $r = Invoke-Api 'bg' @{ job = 'tweaks' }
        }
        $liste = @($r.Data)
        Assert-Vrai ($liste.Count -ge 40) "seulement $($liste.Count) réglages"
        Assert-Vrai (-not @($liste | Where-Object { -not $_.Id -or -not $_.Name }).Count) 'réglage incomplet'
        Assert-Vrai ($lent -lt 2000) "serveur bloqué $lent ms pendant l'analyse"
    }
    Test-Cas 'Lectures longues : infos système, santé, matériel' {
        foreach ($j in 'sysinfo', 'health', 'hardware') {
            $r = Invoke-Api 'bg' @{ job = $j }; $t = [Diagnostics.Stopwatch]::StartNew()
            while (-not $r.Done) { if ($t.Elapsed.TotalSeconds -gt 90) { throw "$j trop long" }; Start-Sleep -Milliseconds 200; $r = Invoke-Api 'bg' @{ job = $j } }
            Assert-Vrai ($null -ne $r.Data) "$j vide"
        }
    }
    Test-Cas 'Arrêt propre à la demande de l''interface' { $null = Invoke-Api 'quit'; $Serveur.WaitForExit(15000) }
} finally {
    if (-not $Serveur.HasExited) { Stop-Process -Id $Serveur.Id -Force -ErrorAction SilentlyContinue }
}
Stop-Tests
