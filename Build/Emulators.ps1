#requires -Version 7.4
<#
.SYNOPSIS
Packs the newest emulators for Windows and Linux.

.DESCRIPTION
Loads every emulator from the page of its project, checks it with the SHA-256 value of GitHub and creates in the folder "artifacts/release":
  PS-Multi-Tools-<version>-Emulators-win-x64.zip
  PS-Multi-Tools-<version>-Emulators-linux-x64.zip
Extracted into the folder of PS Multi Tools, the program finds them by itself. Build/Emulators.sh does the same for macOS and needs a Mac.

The programs are packed without changes, together with a list of their licenses and source code. DuckStation is not part of it, because its
license does not allow others to pass it on.

.PARAMETER Targets
Systems: win-x64, linux-x64.

.EXAMPLE
./Build/Emulators.ps1
#>
[CmdletBinding()]
param(
    [ValidateSet('win-x64', 'linux-x64')]
    [string[]] $Targets = @('win-x64', 'linux-x64')
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$work = Join-Path $root 'artifacts/emulators'
$release = Join-Path $root 'artifacts/release'
$version = ([xml](Get-Content (Join-Path $root 'Directory.Build.props') -Raw)).Project.PropertyGroup.Version | Where-Object { $_ } | Select-Object -First 1
Import-Module (Join-Path $PSScriptRoot 'Archive.psm1') -Force

# Folder: the place below "Emulators", see Features/Emulators/Emulator.cs. Program: the name that PS Multi Tools looks for on Linux.
# Files: project on GitHub and name of the file for each system, or an address with its SHA-256 value. Inside: the file in a Linux archive.
$emulators = @(
    @{
        Name = 'PCSX2'; Consoles = 'PS2'; Folder = 'PCSX2'; Program = 'pcsx2-qt'; License = 'GPL-3.0'; Page = 'https://pcsx2.net'; Source = 'PCSX2/pcsx2'
        Files = @{ 'win-x64' = 'PCSX2/pcsx2', 'pcsx2-*-windows-x64-Qt.7z'; 'linux-x64' = 'PCSX2/pcsx2', 'pcsx2-*-linux-appimage-x64-Qt.AppImage' }
    }
    @{
        Name = 'RPCS3'; Consoles = 'PS3'; Folder = 'rpcs3'; Program = 'rpcs3'; License = 'GPL-2.0'; Page = 'https://rpcs3.net'; Source = 'RPCS3/rpcs3'
        Files = @{ 'win-x64' = 'RPCS3/rpcs3-binaries-win', 'rpcs3-*_win64_msvc.7z'; 'linux-x64' = 'RPCS3/rpcs3-binaries-linux', 'rpcs3-*_linux64.AppImage' }
    }
    @{
        Name = 'shadPS4'; Consoles = 'PS4'; Folder = 'shadPS4'; Program = 'shadps4'; License = 'GPL-2.0'; Page = 'https://shadps4.net'; Source = 'shadps4-emu/shadPS4'
        Files = @{ 'win-x64' = 'shadps4-emu/shadPS4', 'shadps4-win64-sdl-*.zip'; 'linux-x64' = 'shadps4-emu/shadPS4', 'shadps4-linux-sdl-*.zip' }; Inside = '*.AppImage'
    }
    @{
        Name = 'PPSSPP'; Consoles = 'PSP'; Folder = 'ppsspp'; Program = 'ppsspp'; License = 'GPL-2.0'; Page = 'https://www.ppsspp.org'; Source = 'hrydgard/ppsspp'
        Files = @{ 'win-x64' = 'hrydgard/ppsspp', 'PPSSPP-*-Windows-x64.zip'; 'linux-x64' = 'hrydgard/ppsspp', 'PPSSPP-*-anylinux-x86_64.AppImage' }
    }
    @{
        Name = 'Vita3K'; Consoles = 'PS Vita'; Folder = 'vita3k'; Program = 'Vita3K'; License = 'GPL-2.0'; Page = 'https://vita3k.org'; Source = 'Vita3K/Vita3K'
        Files = @{ 'win-x64' = 'Vita3K/Vita3K', 'windows-latest.zip'; 'linux-x64' = 'Vita3K/Vita3K', 'Vita3K-x86_64.AppImage' }
    }
    @{
        Name = 'ePSXe'; Consoles = 'PS1'; Folder = 'ePSXe'; License = 'Freeware, may be passed on without changes'; Page = 'https://www.epsxe.com'
        # The newest version for Linux is from 2016 and needs libraries that no current distribution has.
        Files = @{ 'win-x64' = 'https://www.epsxe.com/files/ePSXe2018.zip', 'ec0d0e235f839261818acc5118cd810a7193b0fbcbd339517f884dffc31792bb', '2.0.18' }
    }
)

$headers = @{ Accept = 'application/vnd.github+json' }
if ($env:GITHUB_TOKEN) { $headers.Authorization = "Bearer $env:GITHUB_TOKEN" }

# The newest finished release of a project with the file for a system.
function Find-Release([string] $project, [string] $pattern) {
    $found = Invoke-RestMethod "https://api.github.com/repos/$project/releases/latest" -Headers $headers
    $asset = $found.assets | Where-Object { $_.name -like $pattern } | Select-Object -First 1
    if (-not $asset) { throw "The newest release of $project has no file $pattern." }
    if ($asset.digest -notlike 'sha256:*') { throw "GitHub has no SHA-256 value for $($asset.name)." }
    # RPCS3 and Vita3K name the commit, all others have a tag for their source code.
    $commit = [regex]::Match("$($found.tag_name) $($found.body)", '\b[0-9a-f]{40}\b').Value
    $label = $found.name -match '\d' ? $found.name : ([datetime] $found.published_at).ToString('yyyy-MM-dd')
    return @{ Address = $asset.browser_download_url; Name = $asset.name; Sha256 = $asset.digest.Substring(7); Version = $commit ? "$label ($($commit.Substring(0, 8)))" : ($found.tag_name -replace '^v\.?', ''); Source = $commit ? $commit : $found.tag_name }
}

function Get-Download([hashtable] $file) {
    $path = Join-Path $work 'downloads' $file.Name
    $null = New-Item (Split-Path $path) -ItemType Directory -Force
    if (-not (Test-Path $path) -or (Get-FileHash $path).Hash -ne $file.Sha256) {
        Write-Host "  Loading $($file.Name)"
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest $file.Address -OutFile $path
        if ((Get-FileHash $path).Hash -ne $file.Sha256) { throw "$($file.Name) has a wrong SHA-256 value." }
    }
    return $path
}

function Expand-Download([string] $archive, [string] $folder) {
    $null = New-Item $folder -ItemType Directory -Force
    # The tar program of Windows also reads ZIP and 7z archives.
    $tar = $IsWindows ? (Join-Path $env:SystemRoot 'System32/tar.exe') : 'bsdtar'
    & $tar -xf $archive -C $folder
    if ($LASTEXITCODE -ne 0) { throw "$(Split-Path $archive -Leaf) could not be extracted." }
}

$null = New-Item $release -ItemType Directory -Force
foreach ($target in $Targets) {
    Write-Host "Emulators for $target"
    $folder = Join-Path $work $target
    if (Test-Path $folder) { Remove-Item $folder -Recurse -Force }
    $list = @()
    foreach ($emulator in $emulators) {
        $wanted = $emulator.Files[$target]
        if (-not $wanted) { continue }
        $file = $wanted[0].StartsWith('https:') ? @{ Address = $wanted[0]; Name = Split-Path $wanted[0] -Leaf; Sha256 = $wanted[1]; Version = $wanted[2] } : (Find-Release $wanted[0] $wanted[1])
        $download = Get-Download $file
        $place = Join-Path $folder 'Emulators' $emulator.Folder
        if ($file.Name -like '*.AppImage') { $null = New-Item $place -ItemType Directory -Force; Copy-Item $download (Join-Path $place $emulator.Program) }
        elseif ($target -eq 'linux-x64' -and $emulator.Inside) {
            $inside = Join-Path $work 'inside'
            if (Test-Path $inside) { Remove-Item $inside -Recurse -Force }
            Expand-Download $download $inside
            $null = New-Item $place -ItemType Directory -Force
            Move-Item (Get-ChildItem $inside -Recurse -File -Filter $emulator.Inside | Select-Object -First 1).FullName (Join-Path $place $emulator.Program)
        }
        else { Expand-Download $download $place }
        Write-Host "  $($emulator.Name) $($file.Version)"
        $list += '', "$($emulator.Name) $($file.Version), $($emulator.Consoles)", "  License: $($emulator.License)", "  Page: $($emulator.Page)"
        if ($emulator.Source) { $list += "  Source code: https://github.com/$($emulator.Source)/tree/$($file.Source)" }
    }
    $program = $target -eq 'win-x64' ? 'PSMultiTools.exe' : 'PSMultiTools'
    $needs = $target -eq 'win-x64' ? 'PCSX2 and ePSXe need' : 'PCSX2 needs'
    $text = @(
        'Emulators for PS Multi Tools', '',
        "Extract this archive into the folder of PS Multi Tools. The folder Emulators then stands next to $program.",
        'The program finds the emulators by itself. Its page "Emulators" shows them.', '',
        "$needs the BIOS of your own console, RPCS3 and Vita3K the firmware from the page of Sony. PS Multi Tools helps you with both.", '',
        'DuckStation for PS1 games is on its own page, https://www.duckstation.org. Its license does not allow others to pass it on.', '',
        'These programs belong to their projects and are packed without changes:') + $list
    Set-Content (Join-Path $folder 'Emulators/README.txt') $text
    $archive = Join-Path $release "PS-Multi-Tools-$version-Emulators-$target.zip"
    New-Package $folder $archive
    Write-Host "  $(Split-Path $archive -Leaf): $([Math]::Round((Get-Item $archive).Length / 1MB)) MB"
}
