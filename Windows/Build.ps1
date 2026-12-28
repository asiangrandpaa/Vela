[CmdletBinding()]
param([string]$OutputDirectory = (Join-Path $PSScriptRoot '..\Build\Windows'))
$ErrorActionPreference = 'Stop'
$framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$compiler = Join-Path $framework 'csc.exe'
$reference = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Reference Assemblies\Microsoft\Framework\.NETFramework\v4.8'
if (!(Test-Path $compiler)) { throw 'The x64 .NET Framework C# compiler is required.' }
$destination = (New-Item -ItemType Directory -Path $OutputDirectory -Force).FullName
$common = @('/noconfig','/nostdlib+','/nologo','/codepage:65001','/platform:x64','/optimize+','/debug-','/langversion:5')
foreach ($name in 'mscorlib','System','System.Core','System.Xml','System.Configuration','System.Web','System.Windows.Forms','System.Drawing','System.Web.Extensions','System.Speech','WindowsBase','UIAutomationClient','UIAutomationTypes') {
    $assembly = @($reference, $framework, "$framework\WPF") | ForEach-Object { Join-Path $_ "$name.dll" } | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (!$assembly) {
        $assembly = Get-ChildItem "$env:WINDIR\Microsoft.NET\assembly\GAC_MSIL\$name" -Filter "$name.dll" -Recurse | Select-Object -ExpandProperty FullName -First 1
    }
    if (!$assembly) { throw "Missing .NET Framework assembly $name" }
    $common += "/reference:$assembly"
}
$sources = @('Commands.cs','Planner.cs','Desktop.cs','Panel.cs') | ForEach-Object { Join-Path $PSScriptRoot $_ }
$app = Join-Path $destination 'Vela.exe'
$checks = Join-Path $destination 'Checks.exe'
# Package the existing project artwork directly as PNG entries in an ICO file.
$icon = Join-Path $destination 'Vela.ico'
$sizes = @(16,32,128,256)
$writer = [IO.BinaryWriter]::new([IO.File]::Create($icon))
try {
    $writer.Write([uint16]0)
    $writer.Write([uint16]1)
    $writer.Write([uint16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    $images = @{}
    foreach ($size in $sizes) {
        $source = "$PSScriptRoot\..\Mac\Assets.xcassets\AppIcon.appiconset\Vela-$size-1.png"
        $images[$size] = [IO.File]::ReadAllBytes($source)
        $writer.Write([byte]($size % 256))
        $writer.Write([byte]($size % 256))
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]32)
        $writer.Write([uint32]$images[$size].Length)
        $writer.Write([uint32]$offset)
        $offset += $images[$size].Length
    }
    foreach ($size in $sizes) { $writer.Write([byte[]]$images[$size]) }
} finally { $writer.Dispose() }
& $compiler @common "/win32icon:$icon" /target:winexe /main:Vela.Panel "/out:$app" @sources
if ($LASTEXITCODE -ne 0) { throw 'Application compilation failed' }
& $compiler @common /target:exe /main:Vela.Checks /define:WORKFLOW_CHECKS "/out:$checks" @sources "$PSScriptRoot\Checks.cs"
if ($LASTEXITCODE -ne 0) { throw 'Test compilation failed' }
& $checks
if ($LASTEXITCODE -ne 0) { throw 'Windows checks failed' }
$version = [Reflection.AssemblyName]::GetAssemblyName($app)
if ($version.ProcessorArchitecture -ne 'Amd64' -or $version.Version.ToString() -ne '1.2.0.4') { throw 'Unexpected architecture or version' }
Write-Output $version.FullName
$zip = Join-Path $destination 'Vela-Windows-x64.zip'
Compress-Archive -LiteralPath @($app, "$PSScriptRoot\README.md", "$PSScriptRoot\..\LICENSE") -DestinationPath $zip -Force
foreach ($file in $app,$zip) {
    Write-Output ("{0}  {1}" -f (Get-FileHash -Algorithm SHA256 $file).Hash, (Split-Path $file -Leaf))
}
