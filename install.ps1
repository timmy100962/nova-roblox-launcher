# Installs or updates Nova Launcher for Windows from its latest GitHub release. Your Nova settings are kept.
# Everything is inside these brackets, so a download that stops halfway runs nothing.
& {
  $ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
  $url = 'https://github.com/timmy100962/nova-roblox-launcher/releases/latest/download'
  $zip = 'Nova-Launcher-Windows.zip'
  $programs = Join-Path $env:LOCALAPPDATA 'Programs'
  $dir = Join-Path $programs 'Nova Launcher'; $exe = Join-Path $dir 'Nova Launcher.exe'
  $tmp = Join-Path $programs ".nova-install-$PID"; $old = Join-Path $tmp 'old'
  try {
    $build = [Environment]::OSVersion.Version.Build
    if (-not [Environment]::Is64BitOperatingSystem -or $build -lt 19041) { throw 'it needs 64-bit Windows 10 (version 2004) or newer.' }
    if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -and $build -lt 22000) { throw 'on a PC with an ARM chip it needs Windows 11.' }
    if ((Test-Path $dir) -and -not (Test-Path $exe) -and (Get-ChildItem $dir -Force)) { throw "there is something else in $dir." }
    if (Get-Process 'Nova Launcher' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe }) { throw 'close Nova Launcher, then run this again.' }

    New-Item $tmp -ItemType Directory -Force | Out-Null
    Write-Host 'Downloading Nova Launcher...'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    foreach ($file in $zip, "$zip.sha256") {
      try { Invoke-WebRequest "$url/$file" -OutFile (Join-Path $tmp $file) -UseBasicParsing } catch { throw "the download failed. Check your connection and try again. ($($_.Exception.Message))" }
    }
    $wanted = ((Get-Content (Join-Path $tmp "$zip.sha256") -Raw).Trim() -split '\s+')[0]
    if ((Get-FileHash (Join-Path $tmp $zip) -Algorithm SHA256).Hash -ne $wanted) { throw 'the download was damaged. Try again.' }
    Expand-Archive (Join-Path $tmp $zip) (Join-Path $tmp 'new')
    $new = Join-Path $tmp 'new\Nova Launcher'
    if (-not (Test-Path (Join-Path $new 'Nova Launcher.exe'))) { throw 'the download was damaged. Try again.' }

    if (Test-Path $dir) { Move-Item $dir $old }
    try { Move-Item $new $dir } catch { if (Test-Path $old) { Move-Item $old $dir }; throw "could not write to $dir." }

    $link = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Programs')) 'Nova Launcher.lnk'))
    $link.TargetPath = $exe; $link.WorkingDirectory = $dir; $link.Save()
    Write-Host "Installed Nova Launcher $((Get-Item $exe).VersionInfo.FileVersion). Open it from the Start menu."
    Write-Host 'Nova Chat is off until you sign in. What Nova sends and to whom: https://github.com/timmy100962/nova-roblox-launcher/blob/main/PRIVACY.md'
  } catch {
    Write-Host "Nova was not installed: $($_.Exception.Message)" -ForegroundColor Red
  } finally {
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
  }
}
