# Réglages du registre en bac à sable : chaque écriture est redirigée vers HKCU\Software\GameTuneTests.
# Le vrai registre n'est que lu (pour recopier les valeurs actuelles dans le bac à sable), jamais modifié.
. (Join-Path $PSScriptRoot 'outils.ps1')
. (Join-Path $Racine 'src\core.ps1')
$script:GTLogHook = { param($l) }
$Temp = Join-Path ([IO.Path]::GetTempPath()) "gametune-tests-$PID"
New-Item -ItemType Directory -Force $Temp | Out-Null
$script:GTStateFile = Join-Path $Temp 'state.json'
$script:GTLogFile = Join-Path $Temp 'journal.log'

$Bac = 'Software\GameTuneTests'
$cu = [Microsoft.Win32.RegistryKey]::OpenBaseKey('CurrentUser', 'Registry64')
$cu.DeleteSubKeyTree($Bac, $false)

# entrées de chaque réglage, calculées avant la redirection (certaines dépendent du matériel présent)
$Entrees = [ordered]@{}
foreach ($t in $script:GTTweaks) { $all = Get-TweakEntries $t; $e = @($all | Where-Object { $_ }); if ($e.Count) { $Entrees[$t.Id] = $e } }
$Entrees['tcp_ip'] = @($script:TcpReg)

# photographie du vrai registre pour les clés concernées (lecture seule)
$Reel = foreach ($id in $Entrees.Keys) {
    foreach ($e in $Entrees[$id]) { if (Test-RegKey $e.P) { [pscustomobject]@{ E = $e; V = (Get-RegValue $e.P $e.N) } } }
}
# le bac à sable part de l'état actuel du PC, ou d'un PC vierge où aucune de ces clés n'existe encore
function Initialize-Bac([switch]$Vierge) {
    $cu.DeleteSubKeyTree($Bac, $false)
    $null = $cu.CreateSubKey($Bac).Close()
    if (-not $Vierge) {
        foreach ($x in $Reel) {
            $k = $cu.CreateSubKey("$Bac\$($x.E.P.Substring(0, 4))\$($x.E.P.Substring(5))")
            if ($x.V.Exists) { $k.SetValue((Get-RegName $x.E.N), $x.V.Value, [Microsoft.Win32.RegistryValueKind]$x.V.Kind) }
            $k.Close()
        }
    }
    Remove-Item $script:GTStateFile, "$script:GTStateFile.bak" -ErrorAction SilentlyContinue
    Get-Photo
}

# à partir d'ici, toutes les lectures et écritures de GameTune vont dans le bac à sable
function Get-RegBase([string]$Path) {
    if ($Path -match '^(HKLM|HKCU)\\(.+)$') {
        $sub = if ($Matches[2] -like "$Bac\*") { $Matches[2] } else { "$Bac\$($Matches[1])\$($Matches[2])" }
        return @([Microsoft.Win32.RegistryKey]::OpenBaseKey('CurrentUser', 'Registry64'), $sub)
    }
    throw "Chemin registre invalide : $Path"
}
# photographie complète du bac à sable (clés, valeurs, types)
function Get-Photo {
    $o = New-Object System.Collections.Generic.List[string]
    function Lire($k, $p) {
        foreach ($v in ($k.GetValueNames() | Sort-Object)) { $o.Add("$p|$v|$($k.GetValueKind($v))|$(@($k.GetValue($v, $null, 'DoNotExpandEnvironmentNames')) -join ',')") }
        foreach ($s in ($k.GetSubKeyNames() | Sort-Object)) { $o.Add("$p\$s"); $c = $k.OpenSubKey($s); Lire $c "$p\$s"; $c.Close() }
    }
    $r = $cu.OpenSubKey($Bac); if ($r) { Lire $r ''; $r.Close() }
    $o -join "`n"
}

# copies des réglages limitées au registre (sans services, tâches ni commandes système)
$Ids = foreach ($id in $Entrees.Keys) {
    $script:GTTweaks += [pscustomobject]@{ Id = "test_$id"; Name = $id; Cat = 'Test'; Rec = $false; Reboot = ''; RegGen = $null; Tasks = $null
        Apply = $null; Revert = $null; Post = $null; Test = $null; Reg = @($Entrees[$id] | ForEach-Object { $c = $_.PSObject.Copy(); $c.Service = $null; $c }) }
    "test_$id"
}
$Origine = Initialize-Bac

try {
    Write-Host 'Réglages du registre (bac à sable)'
    foreach ($id in $Ids) {
        Test-Cas "$($id.Substring(5)) : appliqué, détecté puis annulé à l'identique" {
            Enable-GTTweak $id
            Assert-Vrai (Test-GTTweak (Get-GTTweak $id)) 'réglage non détecté après application'
            Disable-GTTweak $id
            Assert-Vrai ((Get-Photo) -eq $Origine) 'le registre ne revient pas à son état d''origine'
            Assert-Vrai (-not (Get-GTState).applied.ContainsKey($id)) 'sauvegarde non retirée'
        }
    }

    # --- cas difficiles
    Test-Cas 'Tous appliqués puis annulés dans le désordre' {
        foreach ($id in $Ids) { Enable-GTTweak $id }
        foreach ($id in ($Ids | Get-Random -Count $Ids.Count)) { Disable-GTTweak $id }
        (Get-Photo) -eq $Origine
    }
    foreach ($depart in 'état actuel du PC', 'PC vierge') {
        Test-Cas "Annuler un réglage ne défait pas les autres (clés partagées, $depart)" {
            $avant = Initialize-Bac -Vierge:($depart -eq 'PC vierge')
            $actifs = @(foreach ($id in $Ids) { try { Enable-GTTweak $id; $id } catch { } })      # sur un PC vierge, certains ne s'appliquent pas
            Assert-Vrai ($actifs.Count -ge 20) "seulement $($actifs.Count) réglages appliqués"
            $casse = @()
            foreach ($id in $actifs) {
                Disable-GTTweak $id
                foreach ($o in $actifs) { if ($o -ne $id -and -not (Test-GTTweak (Get-GTTweak $o))) { $casse += "$id défait $o" } }
                Enable-GTTweak $id
            }
            foreach ($id in $actifs) { Disable-GTTweak $id }
            Assert-Vrai (-not $casse) (($casse | Select-Object -First 3) -join ', ')
            Assert-Vrai ((Get-Photo) -eq $avant) 'le registre ne revient pas à son état de départ'
        }
    }
    $Origine = Initialize-Bac
    Test-Cas 'Annulation refusée par Windows : valeurs d''origine gardées pour réessayer' {
        $id = $Ids[0]; Enable-GTTweak $id
        $set = ${function:Set-RegValue}; $del = ${function:Remove-RegValue}
        function Set-RegValue { throw 'refus simulé' }; function Remove-RegValue { throw 'refus simulé' }
        $refus = $false
        try { Disable-GTTweak $id } catch { $refus = $true }
        ${function:Set-RegValue} = $set; ${function:Remove-RegValue} = $del
        Assert-Vrai $refus 'l''échec de l''annulation n''a pas été signalé'
        Assert-Vrai ((Get-GTState).applied.ContainsKey($id)) 'valeurs d''origine perdues'
        Disable-GTTweak $id
        (Get-Photo) -eq $Origine
    }
    Test-Cas 'Fichier de sauvegarde vide ou coupé : la copie précédente est reprise' {
        Enable-GTTweak $Ids[0]; Enable-GTTweak $Ids[1]
        $brut = [IO.File]::ReadAllBytes($script:GTStateFile)
        foreach ($coupe in 0, 40) {
            [IO.File]::WriteAllBytes($script:GTStateFile, [byte[]]@($brut | Select-Object -First $coupe))
            Assert-Vrai ((Get-GTState).applied.ContainsKey($Ids[0])) "fichier coupé à $coupe octets : réglage perdu"
        }
        [IO.File]::WriteAllBytes($script:GTStateFile, $brut)
        Disable-GTTweak $Ids[1]; Disable-GTTweak $Ids[0]
        (Get-Photo) -eq $Origine
    }
    # --- fin des cas difficiles
} finally {
    $cu.DeleteSubKeyTree($Bac, $false)
    Remove-Item $Temp -Recurse -Force -ErrorAction SilentlyContinue
}
Stop-Tests
