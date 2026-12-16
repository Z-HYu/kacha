$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
if ($env:GITHUB_ACTIONS -eq 'true' -and $env:RUNNER_ENVIRONMENT -eq 'github-hosted') {
  & "$PSScriptRoot\test_windows_close.ps1"
}
$compiler = Get-Command ISCC.exe -ErrorAction SilentlyContinue
if (-not $compiler) {
  $path = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
  if (-not (Test-Path $path)) { throw 'Install Inno Setup 6 before packaging.' }
} else { $path = $compiler.Source }
& $path 'packaging\windows.iss'
if ($LASTEXITCODE -ne 0) { throw 'Windows installer build failed.' }
