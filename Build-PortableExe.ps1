[CmdletBinding()]
param([string] $OutputDirectory)

$ErrorActionPreference = 'Stop'
if (!$OutputDirectory) { $OutputDirectory = Join-Path $PSScriptRoot 'dist' }
$frameworkDirectory = [System.Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()
$compiler = Join-Path $frameworkDirectory 'csc.exe'
if (!(Test-Path -LiteralPath $compiler)) {
    throw 'Run this build with Windows PowerShell 5.1 and .NET Framework 4.x.'
}

[IO.Directory]::CreateDirectory($OutputDirectory) | Out-Null
$output = Join-Path (Resolve-Path -LiteralPath $OutputDirectory).ProviderPath 'Claude-Windows-Environment.exe'
$sources = @(
    '/nologo', '/target:winexe', '/platform:anycpu', '/optimize+', '/codepage:65001',
    '/reference:System.Windows.Forms.dll', "/out:$output",
    "/resource:$(Join-Path $PSScriptRoot 'EnvironmentSwitch.Gui.ps1'),EnvironmentSwitch.Gui.ps1,private",
    "/resource:$(Join-Path $PSScriptRoot 'EnvironmentSwitch.ps1'),EnvironmentSwitch.ps1,private",
    "/resource:$(Join-Path $PSScriptRoot 'LICENSE'),LICENSE,private",
    (Join-Path $PSScriptRoot 'PortableLauncher.cs')
)
& $compiler @sources
if ($LASTEXITCODE -ne 0) { throw "C# compiler exited with code $LASTEXITCODE." }
Get-Item -LiteralPath $output
