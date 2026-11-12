# Outils communs aux tests de GameTune (aucune dépendance : PowerShell 5.1 suffit)
$ErrorActionPreference = 'Stop'
$script:Racine = Split-Path -Parent $PSScriptRoot
$script:Reussis = 0
$script:Echecs = New-Object System.Collections.Generic.List[string]

function Test-Cas([string]$Nom, [scriptblock]$Corps) {
    try {
        $r = & $Corps
        if ($r -is [bool] -and -not $r) { throw 'condition non remplie' }
        Write-Host "  OK      $Nom"
        $script:Reussis++
    } catch {
        Write-Host "  ÉCHEC   $Nom : $($_.Exception.Message)" -ForegroundColor Red
        $script:Echecs.Add($Nom)
    }
}
function Assert-Egal($Obtenu, $Attendu, [string]$Quoi = 'valeur') {
    if ($Obtenu -ne $Attendu) { throw "$Quoi : attendu « $Attendu », obtenu « $Obtenu »" }
}
function Assert-Vrai($Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
function Stop-Tests {
    Write-Host ("  {0} réussi(s), {1} échec(s)" -f $script:Reussis, $script:Echecs.Count)
    exit ([int]($script:Echecs.Count -gt 0))
}
