param([Parameter(Mandatory)][string]$Version)
$ErrorActionPreference = 'Stop'
function Shot($Name) {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $i = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  [System.Drawing.Graphics]::FromImage($i).CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
  $i.Save("$PWD\$Name.png")
}
$dir = "$env:ProgramFiles\tunnelD"
Start-Process ".\tunneld_installer_${Version}_windows_amd64.exe" /S -Wait
Get-ChildItem $dir | Format-Table Name, Length
if ((& "$dir\tunnelD.exe" version) -ne $Version) { throw 'Wrong version installed' }
$s = Get-Service | Where-Object Name -like 'tunnelD*'
if ($s.Status -ne 'Running') { throw "The service is not running: $($s.Status)" }
'PASS service is running'
$v = (Get-Item "$dir\tunnelD-ui.exe").VersionInfo
"Window program: $($v.ProductName) $($v.ProductVersion)"
$ui = Start-Process "$dir\tunnelD-ui.exe" -PassThru
Start-Sleep 20
if ($ui.HasExited) { throw "The window closed by itself, code $($ui.ExitCode)" }
'PASS window program stays open'
try { Shot windows } catch { "No picture: $_" }
Stop-Process $ui -Force
$u = Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\tunnelD'
"Listed in Windows as $($u.DisplayName) $($u.DisplayVersion) by $($u.Publisher)"
Start-Process $u.UninstallString.Trim('"') -ArgumentList '/S', "_?=$dir" -Wait
if (Get-Service | Where-Object Name -like 'tunnelD*') { throw 'The service was left behind' }
'PASS uninstall removed the service'
