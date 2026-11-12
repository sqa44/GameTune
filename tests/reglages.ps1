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

} finally {
    $cu.DeleteSubKeyTree($Bac, $false)
    Remove-Item $Temp -Recurse -Force -ErrorAction SilentlyContinue
}
Stop-Tests
