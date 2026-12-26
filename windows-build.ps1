$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
dotnet build Checks.csproj --configuration Release --artifacts-path .build/checks
if ($LASTEXITCODE) { throw 'Test build failed' }
dotnet .build/checks/bin/Checks/release/Checks.dll
if ($LASTEXITCODE) { throw 'Core tests failed' }
dotnet publish Manager.csproj -c Release -r win-x64 --self-contained true -o dist
if ($LASTEXITCODE) { throw 'Publish failed' }
$exe = Get-Item 'dist/Codex-Profile-Manager-1.1.0-windows-x64.exe'
if (Test-Path 'ui-error.txt') { Remove-Item 'ui-error.txt' }
$process = Start-Process -FilePath $exe.FullName -ArgumentList '--ui-test' -PassThru -WorkingDirectory $PSScriptRoot
if (!$process.WaitForExit(90000)) {
    $process.Kill()
    throw 'UI test timed out'
}
if ($process.ExitCode -ne 0) {
    if (Test-Path 'ui-error.txt') { Get-Content 'ui-error.txt' }
    throw "UI test failed with exit code $($process.ExitCode)"
}
if (!(Test-Path 'win-test/window.png')) { throw 'Missing UI screenshot' }
Write-Output 'PASS packaged WPF window, filter, preview, lock and bilingual tour controls'
Get-FileHash $exe.FullName -Algorithm SHA256 | Format-List
