# Packs a built Nova for the Microsoft Store. The Store signs it, so this doesn't.
# The names come from Partner Center > Product identity. The ones below are only for tests.
param($app, $out, $name = 'NovaTest', $publisher = 'CN=Nova Test', $by = 'Nova Test', $title = 'Nova Launcher')
$ErrorActionPreference = 'Stop'
$files = Join-Path ([IO.Path]::GetTempPath()) "nova-store-$PID"
Copy-Item $app $files -Recurse; Copy-Item "$PSScriptRoot/Assets" $files -Recurse
$version = ([xml](Get-Content "$PSScriptRoot/../Nova/Nova.csproj" -Raw)).Project.PropertyGroup.Version + '.0' # The Store wants the last number to be 0.
$manifest = Get-Content "$PSScriptRoot/AppxManifest.xml" -Raw
foreach ($word in @{ Name = $name; Publisher = $publisher; By = $by; Title = $title; Version = $version }.GetEnumerator()) { $manifest = $manifest.Replace("@$($word.Key)@", [Security.SecurityElement]::Escape($word.Value)) }
Set-Content "$files/AppxManifest.xml" $manifest -Encoding utf8
$kit = (Get-ChildItem "${env:ProgramFiles(x86)}/Windows Kits/10/bin/10.*/x64/makeappx.exe" | Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1).FullName
& $kit pack /d $files /p $out /o | Select-Object -Last 3
if ($LASTEXITCODE) { throw 'The package was not made.' }
