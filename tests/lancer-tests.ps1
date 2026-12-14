# Lance tous les tests de GameTune, chacun dans son propre processus.
# Usage : powershell -ExecutionPolicy Bypass -File tests\lancer-tests.ps1 [syntaxe] [reglages] [serveur] [compilation]
# Aucun test ne modifie le PC : les réglages sont essayés dans un registre de test, supprimé à la fin.
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Seulement)
$tests = 'syntaxe', 'reglages', 'serveur', 'compilation'
if ($Seulement) { $tests = $tests | Where-Object { $_ -in $Seulement } }
$echecs = @(); $chrono = [Diagnostics.Stopwatch]::StartNew()
foreach ($t in $tests) {
    Write-Host ''
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "$t.ps1")
    if ($LASTEXITCODE -ne 0) { $echecs += $t }
}
Write-Host ''
if ($echecs) { Write-Host "Échec : $($echecs -join ', ') ($([int]$chrono.Elapsed.TotalSeconds) s)" -ForegroundColor Red; exit 1 }
Write-Host "Tous les tests sont passés ($([int]$chrono.Elapsed.TotalSeconds) s)" -ForegroundColor Green
