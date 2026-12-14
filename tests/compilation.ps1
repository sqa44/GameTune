# Compilation : l'exe se construit et embarque exactement les fichiers du dépôt
. (Join-Path $PSScriptRoot 'outils.ps1')
Write-Host 'Compilation'
$Exe = Join-Path ([IO.Path]::GetTempPath()) "GameTune-test-$PID.exe"
try {
    Test-Cas 'GameTune.exe se compile' {
        $sortie = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Racine 'build\build.ps1') -Out $Exe -AsInvoker 2>&1
        Assert-Vrai ($LASTEXITCODE -eq 0 -and (Test-Path $Exe)) "$sortie"
    }
    Test-Cas 'L''exe contient tous les fichiers de l''application, à jour' {
        $a = [Reflection.Assembly]::ReflectionOnlyLoadFrom($Exe)
        $noms = $a.GetManifestResourceNames()
        $attendus = @{ 'gt/core.ps1' = 'src\core.ps1'; 'gt/extras.ps1' = 'src\extras.ps1'; 'gt/server.ps1' = 'src\server.ps1'
            'gt/interface-classique.ps1' = 'src\interface-classique.ps1'; 'gt/ui/app.js' = 'src\ui\app.js'; 'gt/ui/index.html' = 'src\ui\index.html'
            'gt/lib/x64/WebView2Loader.dll' = 'lib\x64\WebView2Loader.dll'; 'gt/lib/Microsoft.Web.WebView2.Core.dll' = 'lib\Microsoft.Web.WebView2.Core.dll' }
        foreach ($k in $attendus.Keys) {
            Assert-Vrai ($noms -contains $k) "$k absent"
            $s = $a.GetManifestResourceStream($k); $b = New-Object byte[] $s.Length; $null = $s.Read($b, 0, $b.Length)
            Assert-Vrai ([Convert]::ToBase64String($b) -eq [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $Racine $attendus[$k])))) "$k différent du dépôt"
        }
    }
} finally { Remove-Item $Exe -ErrorAction SilentlyContinue }
Stop-Tests
