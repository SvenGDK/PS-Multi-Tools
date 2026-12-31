#requires -Version 7.4
<#
.SYNOPSIS
Builds PS Multi Tools for Windows, Linux, macOS, Android and iOS and packs it.

.DESCRIPTION
Creates in the folder "artifacts":
  <system>\                 the program with its tools, ready to start
  packages\                 update packages with SHA-256 values (LatestBuild.json)
  release\                  complete releases, only with -DataFolder

With -UpdateRepository the update packages and version files in the root of the repository are replaced.
Installed programs load them from there: Update.zip, LinuxUpdate.zip, macOSUpdate.zip, macOSArm64Update.zip, FreeBSDUpdate.zip,
AndroidUpdate.apk, iOSUpdate.ipa, LatestBuild.json (version 17 and later), LatestBuild.txt and PSMT-Update.exe (versions before 17).

.PARAMETER Targets
Systems to build: win-x64, linux-x64, osx-x64, osx-arm64, android, ios. FreeBSD uses the Linux build.
The app for Android needs the Android SDK and the signing key in PSMultiTools.Android/keystore.properties. The app for iOS needs a Mac with Xcode.
Docs/Building.md describes both.

.PARAMETER IosPackage
The .ipa file that Build/iOS.sh has made on a Mac, for a release that is packed on another system. On a Mac the script builds it itself.

.PARAMETER DataFolder
Folder with files for "Tools" which are not part of the repository, for example emulator files for PS classics. The subfolder Common
is for all systems, the subfolders Windows, Linux and macOS for one of them. The files are only added to the complete releases.
Docs/Building.md lists them.

.PARAMETER UpdateRepository
Copies the packages into the root of the repository.

.PARAMETER PackageAddress
Address of the folder from which installed programs load the packages. Without it they come from the root of the repository.
With the address of a GitHub release the packages do not have to be in the repository. Versions before 17 only know the repository.

.PARAMETER Notes
Short text about the new version for LatestBuild.json.

.EXAMPLE
./Build/Publish.ps1

.EXAMPLE
./Build/Publish.ps1 -Targets win-x64 -DataFolder D:\ReleaseFiles
#>
[CmdletBinding()]
param(
    [ValidateSet('win-x64', 'linux-x64', 'osx-x64', 'osx-arm64', 'android', 'ios')]
    [string[]] $Targets = @('win-x64', 'linux-x64', 'osx-x64', 'osx-arm64', 'android', 'ios'),
    [string] $IosPackage,
    [string] $DataFolder,
    [switch] $UpdateRepository,
    [string] $PackageAddress = 'https://raw.githubusercontent.com/SvenGDK/PS-Multi-Tools/main/',
    [string] $Notes = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$artifacts = Join-Path $root 'artifacts'
$packages = Join-Path $artifacts 'packages'
$release = Join-Path $artifacts 'release'
$version = ([xml](Get-Content (Join-Path $root 'Directory.Build.props') -Raw)).Project.PropertyGroup.Version | Where-Object { $_ } | Select-Object -First 1
$android = Join-Path $root 'PSMultiTools.Android'
$names = @{ 'win-x64' = 'Update.zip'; 'linux-x64' = 'LinuxUpdate.zip'; 'osx-x64' = 'macOSUpdate.zip'; 'osx-arm64' = 'macOSArm64Update.zip'; 'android' = 'AndroidUpdate.apk'; 'ios' = 'iOSUpdate.ipa' }
$systems = @{ 'win-x64' = 'Windows'; 'linux-x64' = 'Linux'; 'osx-x64' = 'macOS'; 'osx-arm64' = 'macOS' }
# GitHub refuses larger files.
$largestFile = 100MB

Import-Module (Join-Path $PSScriptRoot 'Archive.psm1') -Force

function Invoke-Publish([string] $project, [string] $target, [string] $folder) {
    if (Test-Path $folder) { Remove-Item $folder -Recurse -Force }
    dotnet publish (Join-Path $root $project) -c Release -r $target -o $folder --nologo -v quiet
    if ($LASTEXITCODE -ne 0) { throw "$project could not be built for $target." }
}

function Invoke-MacSignature([string[]] $arguments) {
    dotnet run --project (Join-Path $PSScriptRoot 'MacSignature') -c Release -- $arguments
    if ($LASTEXITCODE -ne 0) { throw "MacSignature $($arguments[0]) has failed." }
}

# Tests, checks and builds the app. Android installs an update only when it has the signature of the installed version.
function Invoke-AndroidBuild([string] $package) {
    $gradle = Join-Path $android ($IsWindows ? 'gradlew.bat' : 'gradlew')
    # An update replaces the complete app, so the package for updates needs the lists of titles as well.
    $options = @(if ($DataFolder) { "-Plists=$(Join-Path (Resolve-Path $DataFolder) 'Common')" })
    & $gradle --project-dir $android --console plain --quiet @options :core:test :app:lintRelease :app:assembleRelease | Write-Host
    if ($LASTEXITCODE -ne 0) { throw 'The app for Android could not be built.' }
    Copy-Item (Join-Path $android 'app/build/outputs/apk/release/app-release.apk') $package -Force
}

# The app has no signature, users sign it with their own Apple account when they install it. Only a Mac can build it.
function Invoke-IosBuild([string] $package) {
    if ($IosPackage) {
        # A file of another version would tell its users about an update for ever.
        $archive = [IO.Compression.ZipFile]::OpenRead((Resolve-Path $IosPackage))
        try {
            $entry = $archive.GetEntry('Payload/PSMultiTools.app/Info.plist') ?? $(throw "$IosPackage is no package of the app.")
            $reader = [IO.StreamReader]::new($entry.Open(), [Text.Encoding]::Latin1)
            $text = $reader.ReadToEnd().Replace("`0", '')
            $reader.Dispose()
            if (-not $text.Contains($version)) { throw "$IosPackage does not contain version $version." }
            if ($archive.Entries.FullName -match '_CodeSignature|embedded\.mobileprovision') { throw "$IosPackage has a signature. The release must not have one." }
        }
        finally { $archive.Dispose() }
        Copy-Item $IosPackage $package -Force
        return
    }
    $folder = Join-Path $artifacts 'ios/package'
    $options = @(if ($DataFolder) { '--lists', (Join-Path (Resolve-Path $DataFolder) 'Common') })
    & (Join-Path $PSScriptRoot 'iOS.sh') --output $folder @options | Write-Host
    if ($LASTEXITCODE -ne 0) { throw 'The app for iOS could not be built.' }
    Copy-Item (Join-Path $folder "PS-Multi-Tools-$version-ios.ipa") $package -Force
}

# A build without its external programs would start normally, so nobody would notice before the release.
function Test-Tools([string] $program, [string] $system) {
    $sources = "Tools/$system", "Libraries/$system", 'Tools/Common'
    if ($system -eq 'Windows') { $sources += 'Drivers/Windows/Memory Card Mangement', 'Drivers/Windows/PSX (DESR) Tools' }
    foreach ($source in $sources | ForEach-Object { Join-Path $root $_ } | Where-Object { Test-Path $_ }) {
        foreach ($file in Get-ChildItem $source -Recurse -File) {
            $copy = Join-Path $program 'Tools' ([IO.Path]::GetRelativePath($source, $file.FullName))
            if (-not (Test-Path -LiteralPath $copy) -or (Get-Item -LiteralPath $copy).Length -ne $file.Length) { throw "$copy is missing in the build for $system." }
        }
    }
}

# The first start after an update deletes files of old versions by name. No file of the new version may have such a name.
function Test-CleanUp([string] $program) {
    $old = Get-Content (Join-Path $root 'PSMultiTools.Core/Data/obsolete.txt') | Where-Object { $_ }
    foreach ($file in Get-ChildItem $program -Recurse -File) {
        $name = [IO.Path]::GetRelativePath($program, $file.FullName).Replace('\', '/')
        $hit = $old | Where-Object { $_ -eq $name -or ($_.EndsWith('/') -and $name.StartsWith($_, 'OrdinalIgnoreCase')) } | Select-Object -First 1
        if ($hit) { throw "obsolete.txt contains $hit, so an updated program would delete its own file $name." }
    }
}

# macOS calls a downloaded bundle damaged when its signature does not cover all files, and in Contents/MacOS only programs can be signed.
# So everything else moves to Contents/Resources. Links keep it at its usual place. Returns these links for the archive.
function New-MacBundle([string] $program, [string] $bundle) {
    if (Test-Path $bundle) { Remove-Item $bundle -Recurse -Force }
    $contents = New-Item (Join-Path $bundle 'Contents') -ItemType Directory
    Copy-Item $program (Join-Path $contents 'MacOS') -Recurse
    $resources = New-Item (Join-Path $contents 'Resources') -ItemType Directory
    $links = @{}
    foreach ($item in Get-ChildItem (Join-Path $contents 'MacOS') | Where-Object { $_.Name -notin 'PSMultiTools', 'libvlc' -and $_.Extension -ne '.dylib' }) {
        Move-Item $item.FullName $resources
        $links["MacOS/$($item.Name)"] = "../Resources/$($item.Name)"
    }
    Copy-Item (Join-Path $PSScriptRoot 'macOS/PSMultiTools.icns') $resources
    Copy-Item (Join-Path $PSScriptRoot 'macOS/Languages/*') $resources -Recurse
    (Get-Content (Join-Path $PSScriptRoot 'macOS/Info.plist') -Raw).Replace('$(Version)', $version) | Set-Content (Join-Path $contents 'Info.plist') -NoNewline
    Invoke-MacSignature (@('seal', $bundle) + $links.Keys.ForEach({ "$_=$($links[$_])" })) | Write-Host
    $names = @{}
    foreach ($name in $links.Keys) { $names["$(Split-Path $bundle -Leaf)/Contents/$name"] = $links[$name] }
    return $names
}

# git and virus scanners read new files of this size for some seconds. During this time they cannot be replaced.
function Copy-Package([string] $file, [string] $folder) {
    for ($attempt = 1; ; $attempt++) {
        try { Copy-Item $file $folder -Force; return }
        catch [IO.IOException] {
            if ($attempt -eq 60) { throw "$(Split-Path $file -Leaf) could not be copied into $folder. $($_.Exception.Message) Run the script again before you publish the files." }
            Start-Sleep 1
        }
    }
}

if (-not (Test-Path (Join-Path $root 'PSMultiTools.Core/Data/mirror.txt'))) {
    Write-Warning 'PSMultiTools.Core/Data/mirror.txt is missing. Downloads without an official page will not work in this build.'
}
if ('android' -in $Targets -and -not (Test-Path (Join-Path $android 'keystore.properties'))) {
    throw 'The app for Android needs a signing key in PSMultiTools.Android/keystore.properties. Docs/Building.md describes how to create it. The option -Targets builds the other systems without the app.'
}
if ('ios' -in $Targets -and -not $IosPackage -and -not $IsMacOS) {
    throw 'Only a Mac can build the app for iOS. Run Build/iOS.sh there and name its file with -IosPackage. The option -Targets builds the other systems without the app.'
}
$null = New-Item $packages -ItemType Directory -Force

Write-Host "PS Multi Tools $version"
dotnet run --project (Join-Path $PSScriptRoot 'Translations') -c Release -- check
if ($LASTEXITCODE -ne 0) { throw 'The translations are not complete. Docs/Translations.md describes what to do.' }
dotnet run --project (Join-Path $PSScriptRoot 'Website') -c Release -- check
if ($LASTEXITCODE -ne 0) { throw 'The website shows other tools than this version. Run: dotnet run --project Build/Website' }
$manifest = [ordered]@{ version = $version; notes = $Notes; packages = [ordered]@{} }
foreach ($target in $Targets) {
    Write-Host "Building $target"
    $package = Join-Path $packages $names[$target]
    if ($target -eq 'android') { Invoke-AndroidBuild $package }
    elseif ($target -eq 'ios') { Invoke-IosBuild $package }
    else {
        $program = Join-Path $artifacts $target
        Invoke-Publish 'PSMultiTools/PSMultiTools.csproj' $target $program
        if ($systems[$target] -eq 'macOS') { Invoke-MacSignature 'thin', $program, $target.Substring(4) }
        Test-Tools $program $systems[$target]
        Test-CleanUp $program
        New-Package $program $package
    }
    $file = Get-Item $package
    if ($file.Length -ge $largestFile) { throw "$($file.Name) has $([Math]::Round($file.Length / 1MB)) MB. GitHub accepts files up to 100 MB." }
    $manifest.packages[$target] = [ordered]@{ url = "$($PackageAddress.TrimEnd('/'))/$($file.Name)"; sha256 = (Get-FileHash $package -Algorithm SHA256).Hash.ToLowerInvariant(); size = $file.Length }
    Write-Host "  $($file.Name): $([Math]::Round($file.Length / 1MB, 1)) MB"
    if ($target -eq 'linux-x64') { Copy-Item $package (Join-Path $packages 'FreeBSDUpdate.zip') -Force }
}

if ('win-x64' -in $Targets) {
    Write-Host 'Building PSMT-Update.exe'
    # The compiler looks for the C++ tools of Visual Studio with this program, which is usually not in PATH.
    $env:Path += ";${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer"
    Invoke-Publish 'PSMultiTools.Updater/PSMultiTools.Updater.csproj' 'win-x64' (Join-Path $artifacts 'updater')
    Copy-Item (Join-Path $artifacts 'updater/PSMT-Update.exe') $packages -Force
}

if ($Targets.Count -eq $names.Count) {
    $manifest | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $packages 'LatestBuild.json')
    Set-Content (Join-Path $packages 'LatestBuild.txt') $version -NoNewline
}
else { Write-Host 'LatestBuild.json is only written when all systems are built.' }

if ($DataFolder) {
    $null = New-Item $release -ItemType Directory -Force
    foreach ($target in $Targets) {
        Write-Host "Packing the complete release for $target"
        if ($target -in 'android', 'ios') {
            Copy-Item (Join-Path $packages $names[$target]) (Join-Path $release "PS-Multi-Tools-$version-$target$([IO.Path]::GetExtension($names[$target]))") -Force
            continue
        }
        $program = Join-Path $artifacts "complete/$target"
        if (Test-Path $program) { Remove-Item $program -Recurse -Force }
        Copy-Item (Join-Path $artifacts $target) $program -Recurse
        $sources = $systems[$target], 'Common' | ForEach-Object { Join-Path $DataFolder $_ } | Where-Object { Test-Path $_ }
        if (-not $sources) { Write-Warning "$DataFolder has no folder Common or $($systems[$target]). The release for $target has no additional files." }
        # Files of the repository win over files with the same name in the data folder.
        foreach ($data in $sources) {
            foreach ($file in Get-ChildItem $data -Recurse -File) {
                $copy = Join-Path $program 'Tools' ([IO.Path]::GetRelativePath($data, $file.FullName))
                if (Test-Path -LiteralPath $copy) { continue }
                $null = New-Item (Split-Path $copy) -ItemType Directory -Force
                Copy-Item -LiteralPath $file.FullName $copy
            }
        }

        $archive = Join-Path $release "PS-Multi-Tools-$version-$target.zip"
        if ($systems[$target] -eq 'macOS') {
            $bundle = Join-Path $artifacts "complete/$target-app/PSMultiTools.app"
            $links = New-MacBundle $program $bundle
            New-Package (Split-Path $bundle) $archive -links $links
        }
        else { New-Package $program $archive "PS Multi Tools $version/" }
    }
}

if ($UpdateRepository) {
    if ($Targets.Count -ne $names.Count) { throw '-UpdateRepository needs all systems.' }
    # The version files come last, so they never name packages that are not there yet.
    foreach ($file in Get-ChildItem $packages -File | Sort-Object @{ Expression = { $_.Name -like 'LatestBuild.*' } }, Name) { Copy-Package $file.FullName $root }
    Write-Host 'The packages in the root of the repository are updated.'
}
Write-Host "Finished: $artifacts"
