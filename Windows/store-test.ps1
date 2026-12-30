# Installs the Store package on a test PC, opens it, then runs Nova's Windows tests as a Store app.
param($app, $shots)
$ErrorActionPreference = 'Stop'
$failed = 0; function Check($ok, $name) { if ($ok) { "ok      $name" } else { "FAILED  $name"; $script:failed++ } }
New-Item $shots -ItemType Directory -Force | Out-Null; $shots = (Resolve-Path $shots).Path; $package = "$env:RUNNER_TEMP\nova.msix"
./Windows/Store/pack.ps1 $app $package
# A certificate that only this test PC trusts, in place of the Store's signature.
$cert = New-SelfSignedCertificate -Type Custom -Subject 'CN=Nova Test' -KeyUsage DigitalSignature -CertStoreLocation Cert:\CurrentUser\My -TextExtension '2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}'
Export-Certificate -Cert $cert -FilePath "$env:RUNNER_TEMP\nova.cer" | Out-Null; Import-Certificate -FilePath "$env:RUNNER_TEMP\nova.cer" -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null
$kit = (Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\10.*\x64\signtool.exe" | Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1).FullName
& $kit sign /fd SHA256 /sha1 $cert.Thumbprint $package | Select-Object -Last 2
try { Set-DisplayResolution -Width 1920 -Height 1080 -Force } catch { "Could not change the screen size: $_" } # The Store wants pictures of at least 1366 x 768.
Add-AppxPackage $package; $nova = Get-AppxPackage NovaTest
Check $nova 'the Store package installs'
Start-Process "shell:AppsFolder\$($nova.PackageFamilyName)!Nova"; Start-Sleep 12
$app1 = Get-Process 'Nova Launcher' -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$($nova.InstallLocation)*" }
Check ($app1 -and $app1.MainWindowTitle -eq 'Nova Launcher') 'the Store app opens'
Check (Test-Path "$env:LOCALAPPDATA\Packages\$($nova.PackageFamilyName)\LocalCache\Local\NovaLauncher") 'its settings are in its own folder, which Windows deletes with the app'
if ($app1) { $app1.CloseMainWindow() | Out-Null; $app1.WaitForExit(10000) | Out-Null; Check $app1.HasExited 'the Store app closes' }
Invoke-CommandInDesktopPackage -PackageFamilyName $nova.PackageFamilyName -AppId Nova -Command (Resolve-Path apptests/AppTests.exe).Path -Args "`"$shots`"" -PreventBreakaway
for ($i = 0; $i -lt 240 -and -not ((Test-Path "$shots\results.txt") -and (Get-Content "$shots\results.txt" -Tail 1) -match 'Windows checks\.$|checks failed\.$'); $i++) { Start-Sleep 1 }
if (Test-Path "$shots\results.txt") { Get-Content "$shots\results.txt" }
Check ((Get-Content "$shots\results.txt" -Tail 1 -ErrorAction SilentlyContinue) -match '^Passed') 'the Windows tests pass as a Store app'
Remove-AppxPackage $nova.PackageFullName; Check (-not (Get-AppxPackage NovaTest)) 'the Store app uninstalls'
if ($failed) { exit 1 }
