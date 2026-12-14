# Syntaxe et encodage : tout le code doit se charger sous Windows PowerShell 5.1
. (Join-Path $PSScriptRoot 'outils.ps1')
Write-Host 'Syntaxe et encodage'

foreach ($f in Get-ChildItem $Racine -Recurse -Filter *.ps1 | Where-Object { $_.FullName -notmatch '\\\.git\\' }) {
    $nom = $f.FullName.Substring($Racine.Length + 1)
    Test-Cas "$nom se charge sans erreur" {
        $err = $null; [void][Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$err)
        Assert-Vrai (-not $err) (($err | Select-Object -First 2 | ForEach-Object { "ligne $($_.Extent.StartLineNumber) : $($_.Message)" }) -join ' ; ')
    }
}
# sans BOM, PowerShell 5.1 lit les accents de travers
foreach ($f in Get-ChildItem (Join-Path $Racine 'src') -Filter *.ps1) {
    Test-Cas "src\$($f.Name) est en UTF-8 avec BOM" { $b = [IO.File]::ReadAllBytes($f.FullName); $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF }
}
$node = Get-Command node -ErrorAction SilentlyContinue
if ($node) {
    Test-Cas 'src\ui\app.js se charge sans erreur' {
        $sortie = & $node.Source --check (Join-Path $Racine 'src\ui\app.js') 2>&1
        Assert-Vrai ($LASTEXITCODE -eq 0) "$sortie"
    }
} else { Write-Host '  ignoré  app.js (Node.js absent)' }
Test-Cas 'index.html charge les fichiers de l''interface' {
    $h = [IO.File]::ReadAllText((Join-Path $Racine 'src\ui\index.html'))
    foreach ($m in [regex]::Matches($h, '(?:src|href)="([^":?#]+)"')) {
        Assert-Vrai (Test-Path (Join-Path $Racine "src\ui\$($m.Groups[1].Value)")) "$($m.Groups[1].Value) introuvable"
    }
}
Stop-Tests
