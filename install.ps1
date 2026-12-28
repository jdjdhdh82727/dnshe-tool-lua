$ErrorActionPreference = "Stop"

$Version = "1.0.0"
$Base = "https://github.com/jdjdhdh82727/dnshe-tool-lua/releases/download/v$Version"
$File = "dnshe-tool-1.0.0-windows_amd64.zip"
$Temp = Join-Path $env:TEMP "dnshe-tool-install"
$InstallDir = Join-Path $env:LOCALAPPDATA "Programs\dnshe-tool"

New-Item -ItemType Directory -Force -Path $Temp | Out-Null
New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null

Write-Host "Downloading DNSHE Tool v$Version..."

Invoke-WebRequest "$Base/$File" -OutFile "$Temp\$File"
Invoke-WebRequest "$Base/SHA256SUMS.txt" -OutFile "$Temp\SHA256SUMS.txt"

$ExpectedLine = Select-String -Path "$Temp\SHA256SUMS.txt" -Pattern ([regex]::Escape($File)) | Select-Object -First 1

if (-not $ExpectedLine) {
    throw "Checksum entry not found for $File"
}

$Expected = ($ExpectedLine.Line -split '\s+')[0]
$Actual = (Get-FileHash "$Temp\$File" -Algorithm SHA256).Hash.ToLower()

if ($Expected.ToLower() -ne $Actual) {
    throw "SHA256 verification failed!"
}

Write-Host "SHA256 verification successful."

Expand-Archive "$Temp\$File" -DestinationPath $Temp -Force

$Exe = Get-ChildItem $Temp -Filter "dnshe-tool.exe" -Recurse |
    Where-Object { $_.FullName -ne "$InstallDir\dnshe-tool.exe" } |
    Select-Object -First 1

if (-not $Exe) {
    throw "dnshe-tool.exe was not found in the archive."
}

Copy-Item $Exe.FullName "$InstallDir\dnshe-tool.exe" -Force

$UserPath = [Environment]::GetEnvironmentVariable("Path", "User")

if (($UserPath -split ';') -notcontains $InstallDir) {
    $NewPath = (($UserPath.TrimEnd(';') + ";" + $InstallDir).Trim(';'))
    [Environment]::SetEnvironmentVariable("Path", $NewPath, "User")
}

Write-Host "DNSHE Tool installed successfully!"
Write-Host "Restart PowerShell, then run: dnshe-tool.exe --version"
