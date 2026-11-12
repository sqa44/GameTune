# Compile GameTune.exe (aucune installation requise : utilise le compilateur C# fourni avec Windows)
# Usage : powershell -ExecutionPolicy Bypass -File build\build.ps1 [-Out chemin.exe] [-AsInvoker]
#   -AsInvoker : variante d'essai (sans droits admin, données séparées dans %LOCALAPPDATA%\GameTune-test)
param([string]$Out, [switch]$AsInvoker)
$ErrorActionPreference = 'Stop'
$build = $PSScriptRoot
$root = Split-Path -Parent $build                 # racine du projet
$src = Join-Path $root 'src'
if (-not $Out) { $Out = Join-Path $root 'GameTune.exe' }

# ---------------------------------------------------------------- icône (logo\icone-app.ico)
# Les tailles < 256 px sont converties de PNG en bitmap 32 bits : lisibles par tous les lecteurs d'icônes.
Add-Type -AssemblyName System.Drawing
function ConvertTo-IconBitmap([byte[]]$Png) {
    $bmp = New-Object Drawing.Bitmap (New-Object IO.MemoryStream (, $Png)); $s = $bmp.Width
    $ms = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $ms
    $w.Write([uint32]40); $w.Write([int32]$s); $w.Write([int32]($s * 2)); $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]0); $w.Write([uint32]0); $w.Write([int32]0); $w.Write([int32]0); $w.Write([uint32]0); $w.Write([uint32]0)
    for ($y = $s - 1; $y -ge 0; $y--) { for ($x = 0; $x -lt $s; $x++) { $c = $bmp.GetPixel($x, $y); $w.Write([byte]$c.B); $w.Write([byte]$c.G); $w.Write([byte]$c.R); $w.Write([byte]$c.A) } }
    $w.Write((New-Object byte[] ([int]([math]::Ceiling($s / 32.0)) * 4 * $s)))
    $w.Flush(); $bmp.Dispose()
    return , $ms.ToArray()
}
$ico = Join-Path $build 'GameTune.ico'
$icoSrc = [IO.File]::ReadAllBytes((Join-Path $root 'logo\icone-app.ico'))
$sizes = @(); $imgs = @()
for ($i = 0; $i -lt [BitConverter]::ToUInt16($icoSrc, 4); $i++) {
    $o = 6 + 16 * $i; $s = [int]$icoSrc[$o]; if ($s -eq 0) { $s = 256 }
    $len = [BitConverter]::ToUInt32($icoSrc, $o + 8); $pos = [BitConverter]::ToUInt32($icoSrc, $o + 12)
    $data = New-Object byte[] $len; [Array]::Copy($icoSrc, [long]$pos, $data, 0, [long]$len)
    if ($s -lt 256 -and $data[0] -eq 0x89) { $data = ConvertTo-IconBitmap $data }
    $sizes += $s; $imgs += , $data
}
$fs = [IO.File]::Create($ico); $bw = New-Object IO.BinaryWriter $fs
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
$off = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i] % 256
    $bw.Write([byte]$s); $bw.Write([byte]$s); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]1); $bw.Write([uint16]32); $bw.Write([uint32]$imgs[$i].Length); $bw.Write([uint32]$off)
    $off += $imgs[$i].Length
}
foreach ($d in $imgs) { $bw.Write([byte[]]$d) }
$bw.Close()

# ---------------------------------------------------------------- fichiers embarqués
# nom dans l'exe = chemin une fois extrait : src\ui\app.js -> ui/app.js, lib\x64\... -> lib/x64/...
$include = [ordered]@{}
foreach ($f in 'core.ps1', 'extras.ps1', 'server.ps1', 'interface-classique.ps1') { $include[$f] = Join-Path $src $f }
foreach ($f in Get-ChildItem (Join-Path $src 'ui') -File) { $include["ui/$($f.Name)"] = $f.FullName }
foreach ($f in Get-ChildItem (Join-Path $root 'lib') -File -Recurse) { $include[($f.FullName.Substring($root.Length + 1) -replace '\\', '/')] = $f.FullName }
$include['README.md'] = Join-Path $root 'README.md'
$res = foreach ($k in $include.Keys) {
    $full = $include[$k]
    if (-not (Test-Path -LiteralPath $full)) { throw "Fichier manquant : $k" }
    "/resource:`"$full`",gt/$k"
}

# ---------------------------------------------------------------- compilation
$csc = Join-Path $env:windir 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { $csc = Join-Path $env:windir 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
$manifest = Join-Path $build 'app.manifest'
if ($AsInvoker) {
    $manifest = Join-Path $env:TEMP 'gt_asinvoker.manifest'
    (Get-Content (Join-Path $build 'app.manifest') -Raw).Replace('requireAdministrator', 'asInvoker') | Set-Content $manifest -Encoding UTF8
}
$argsList = @('/nologo', '/target:winexe', '/platform:anycpu', '/optimize+', "/out:`"$Out`"", "/win32icon:`"$ico`"", "/win32manifest:`"$manifest`"",
              '/r:System.Windows.Forms.dll', "/r:`"$root\lib\Microsoft.Web.WebView2.Core.dll`"", "/r:`"$root\lib\Microsoft.Web.WebView2.WinForms.dll`"",
              "/resource:`"$ico`",icon") + $res + "`"$(Join-Path $build 'Launcher.cs')`"" + "`"$(Join-Path $build 'Window.cs')`""
$argsList += "`"$(Join-Path $build 'Setup.cs')`""
if ($AsInvoker) { $argsList = @('/define:TEST') + $argsList }   # variante d'essai : sans droits admin, n'installe rien
$p = Start-Process -FilePath $csc -ArgumentList $argsList -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $env:TEMP 'gt_csc.log')
Get-Content (Join-Path $env:TEMP 'gt_csc.log')
if ($p.ExitCode -ne 0) { throw "Échec de compilation (code $($p.ExitCode))" }
"GameTune.exe créé : $Out ({0:N0} Ko)" -f ((Get-Item $Out).Length / 1KB)
