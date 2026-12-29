param([Parameter(Mandatory)][string]$Version)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force src, tools, src\dist\tunneld_windows_amd64 | Out-Null
tar -xzf desktop.tgz -C src
Copy-Item programs\*.exe src\dist\tunneld_windows_amd64

function Get-Checked($Url, $Sha, $Path) {
  Invoke-WebRequest $Url -OutFile $Path
  if ((Get-FileHash $Path).Hash -ne $Sha) { throw "$Url does not match its checksum" }
}
Get-Checked https://www.wintun.net/builds/wintun-0.14.1.zip 07c256185d6ee3652e09fa55c0b673e2624b565e02c4b9091c79ca7d2f24ef51 tools\wintun.zip
Get-Checked https://pkgs.netbird.io/nsis/EnVar_plugin.zip e9aa92de351345ed82795251d838f1ae9041ba35af9d381a5780c7843b01f56a tools\envar.zip
Get-Checked https://pkgs.netbird.io/nsis/ShellExecAsUser_amd64-Unicode.7z 0a55ea25c7330a92cec028eda8afcaf1b1a7092e0dfb77c21c8f654564b4ff9d tools\exec.7z
Expand-Archive tools\wintun.zip tools\w
Copy-Item tools\w\wintun\bin\amd64\wintun.dll src\dist\tunneld_windows_amd64
7z x -y -otools\n tools\envar.zip | Out-Null
7z x -y -otools\n tools\exec.7z | Out-Null
$nsis = "${env:ProgramFiles(x86)}\NSIS"
if (-not (Test-Path "$nsis\makensis.exe")) { choco install nsis -y --no-progress | Out-Null }
Get-ChildItem tools\n -Recurse -Filter *.dll | Copy-Item -Destination "$nsis\Plugins\x86-unicode" -Force

Push-Location src
$wails = go list -m -f '{{.Version}}' github.com/wailsapp/wails/v3
go install "github.com/wailsapp/wails/v3/cmd/wails3@$wails"
& "$(go env GOPATH)\bin\wails3.exe" generate webview2bootstrapper -dir client
$env:APPVER = "$Version.0"
& "$nsis\makensis.exe" /V2 /DARCH=amd64 client\installer.nsis
if ($LASTEXITCODE) { throw 'The installer did not build' }
Pop-Location
Get-ChildItem src -Filter *installer.exe | Select-Object -First 1 | Move-Item -Destination "tunneld_installer_${Version}_windows_amd64.exe"
