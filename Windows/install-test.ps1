# Runs install.ps1 against a freshly built download, the way people run it, then opens the installed app.
param($out, $shots)
$ErrorActionPreference = 'Stop'
$failed = 0; function Check($ok, $name) { if ($ok) { "ok      $name" } else { "FAILED  $name"; $script:failed++ } }
$out = (Resolve-Path $out).Path; $dir = "$env:LOCALAPPDATA\Programs\Nova Launcher"; $exe = "$dir\Nova Launcher.exe"
$server = Start-Process python '-m', 'http.server', '8123', '--bind', '127.0.0.1', '--directory', "`"$out`"" -PassThru -WindowStyle Hidden
$script = (Get-Content install.ps1 -Raw).Replace('https://github.com/timmy100962/nova-roblox-launcher/releases/latest/download', 'http://127.0.0.1:8123')
try {
  Start-Sleep 3
  Set-Content "$env:LOCALAPPDATA\Programs\keep.txt" 'mine' -ErrorAction SilentlyContinue
  $said = Invoke-Expression $script 6>&1 | Out-String; $said
  Check ((Test-Path $exe) -and $said -match 'Installed Nova Launcher 3') 'installs'
  Check (Test-Path "$([Environment]::GetFolderPath('Programs'))\Nova Launcher.lnk") 'adds a Start menu shortcut'
  $app = Start-Process $exe -PassThru; Start-Sleep 12; $app.Refresh()
  Check (-not $app.HasExited -and $app.MainWindowTitle -eq 'Nova Launcher') 'the installed app opens'
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $all = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $shot = New-Object Drawing.Bitmap $all.Width, $all.Height
  [Drawing.Graphics]::FromImage($shot).CopyFromScreen($all.Location, [Drawing.Point]::Empty, $all.Size); New-Item $shots -ItemType Directory -Force | Out-Null; $shot.Save("$((Resolve-Path $shots).Path)\installed.png")
  $said = Invoke-Expression $script 6>&1 | Out-String; Check ($said -match 'close Nova Launcher') 'asks to close Nova before an update'
  $app.CloseMainWindow() | Out-Null; $app.WaitForExit(10000) | Out-Null; Check $app.HasExited 'the app closes'
  Check (Test-Path "$env:LOCALAPPDATA\NovaLauncher") 'settings are kept apart from the app'
  Set-Content "$dir\old.txt" 'old'; $said = Invoke-Expression $script 6>&1 | Out-String
  Check ((Test-Path $exe) -and -not (Test-Path "$dir\old.txt") -and $said -match 'Installed') 'updates'
  Add-Content "$out\Nova-Launcher-Windows.zip" 'x'; $said = Invoke-Expression $script 6>&1 | Out-String
  Check ($said -match 'damaged' -and (Test-Path $exe)) 'refuses a damaged download and keeps the old app'
  Check (-not (Get-ChildItem "$env:LOCALAPPDATA\Programs" -Filter '.nova-install-*' -Force)) 'leaves no temporary files'
} finally { Stop-Process $server.Id }
if ($failed) { exit 1 }
