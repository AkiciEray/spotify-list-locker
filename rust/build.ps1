# Builds one executable per public version.
# Usage: powershell -ExecutionPolicy Bypass -File .\build.ps1
param(
    [string]$Toolchain = 'stable-x86_64-pc-windows-gnu',
    [string[]]$SelectedVersions = @('0.2', '0.3', '0.4', '0.5')
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

# The GNU toolchain needs dlltool/ld from a full MinGW-w64 installation.
$dlltool = Get-ChildItem -Path "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" -Filter 'dlltool.exe' -Recurse -ErrorAction SilentlyContinue |
    Select-Object -First 1
if ($dlltool) {
    $env:PATH = $dlltool.DirectoryName + ';' + $env:PATH
}

$cargoCommand = Get-Command cargo -ErrorAction SilentlyContinue
if ($cargoCommand) {
    $cargo = $cargoCommand.Source
} else {
    $cargo = Join-Path $env:USERPROFILE '.cargo\bin\cargo.exe'
}

$dist = Join-Path $PSScriptRoot 'dist'
New-Item -ItemType Directory -Path $dist -Force | Out-Null

$allVersions = @(
    @{ Version = '0.2'; Features = 'v02' },
    @{ Version = '0.3'; Features = 'v03' },
    @{ Version = '0.4'; Features = 'v04' },
    @{ Version = '0.5'; Features = 'v05' }
)
$targets = @($allVersions | Where-Object { $SelectedVersions -contains $_.Version })

foreach ($item in $targets) {
    $env:APP_VERSION = $item.Version
    Write-Host "Building v$($item.Version) ($($item.Features))..."

    $stdout = Join-Path $env:TEMP "sll-build-$($item.Version)-out.log"
    $stderr = Join-Path $env:TEMP "sll-build-$($item.Version)-err.log"
    $proc = Start-Process -FilePath $cargo `
        -ArgumentList @("+$Toolchain", 'build', '--release', '--no-default-features', '--features', $item.Features) `
        -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr

    if (Test-Path $stdout) { Get-Content -LiteralPath $stdout -Tail 4 }
    if (Test-Path $stderr) { Get-Content -LiteralPath $stderr -Tail 8 }
    Remove-Item -LiteralPath $stdout, $stderr -Force -ErrorAction SilentlyContinue

    if ($proc.ExitCode -ne 0) {
        throw "Build failed for v$($item.Version)."
    }

    $source = Join-Path $PSScriptRoot 'target\release\spotify-list-locker.exe'
    $target = Join-Path $dist "SpotifyListLocker-v$($item.Version).exe"
    Copy-Item -LiteralPath $source -Destination $target -Force
    Write-Host "Created $target"
}

Get-ChildItem -LiteralPath $dist -Filter '*.exe' |
    Select-Object Name, Length |
    Format-Table -AutoSize
