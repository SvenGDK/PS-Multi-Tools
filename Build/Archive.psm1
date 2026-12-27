#requires -Version 7.4
# Creates archives for Publish.ps1 and Emulators.ps1.
$ErrorActionPreference = 'Stop'

# unzip on Linux and macOS needs the permissions of the files.
# The links are names in the archive with their targets. Windows cannot create such links without special rights.
function New-Package([string] $folder, [string] $archive, [string] $prefix = '', [hashtable] $links = @{}) {
    if (Test-Path $archive) { Remove-Item $archive }
    $zip = [IO.Compression.ZipFile]::Open($archive, 'Create')
    try {
        foreach ($file in Get-ChildItem $folder -Recurse -File -Force | Sort-Object FullName) {
            $name = $prefix + [IO.Path]::GetRelativePath($folder, $file.FullName).Replace('\', '/')
            $entry = $zip.CreateEntry($name, 'SmallestSize')
            $entry.LastWriteTime = $file.LastWriteTime
            $entry.ExternalAttributes = (Get-UnixMode $file.FullName) -shl 16
            $source = [IO.File]::OpenRead($file.FullName)
            $target = $entry.Open()
            try { $source.CopyTo($target) } finally { $target.Dispose(); $source.Dispose() }
        }
        foreach ($name in $links.Keys | Sort-Object) {
            $entry = $zip.CreateEntry($prefix + $name, 'NoCompression')
            $entry.ExternalAttributes = 0xA1FF -shl 16
            $target = $entry.Open()
            try { $target.Write([Text.Encoding]::UTF8.GetBytes($links[$name])) } finally { $target.Dispose() }
        }
    }
    finally { $zip.Dispose() }
    Set-UnixOrigin $archive
}

# 0100755 for programs (ELF, Mach-O and scripts), 0100644 for everything else.
function Get-UnixMode([string] $path) {
    $stream = [IO.File]::OpenRead($path)
    try { $head = [byte[]]::new(4); $count = $stream.Read($head, 0, 4) } finally { $stream.Dispose() }
    $magic = if ($count -eq 4) { [Convert]::ToHexString($head) } else { '' }
    $program = $magic -in '7F454C46', 'CFFAEDFE', 'CAFEBABE', 'CAFEBABF' -or $magic.StartsWith('2321')
    return $program ? 0x81ED : 0x81A4
}

# .NET marks archives made on Windows as FAT. Some programs only read the permissions of archives with a Unix mark.
function Set-UnixOrigin([string] $archive) {
    $file = [IO.File]::Open($archive, 'Open', 'ReadWrite')
    try {
        $tail = [byte[]]::new([Math]::Min($file.Length, 65557))
        $null = $file.Seek(-$tail.Length, 'End')
        $file.ReadExactly($tail)
        for ($end = $tail.Length - 22; [BitConverter]::ToUInt32($tail, $end) -ne 0x06054B50; $end--) { }
        $count = [BitConverter]::ToUInt16($tail, $end + 10)
        $directory = [byte[]]::new([BitConverter]::ToUInt32($tail, $end + 12))
        $start = [BitConverter]::ToUInt32($tail, $end + 16)
        $null = $file.Seek($start, 'Begin')
        $file.ReadExactly($directory)
        for ($i = 0; $i -lt $count; $i++) {
            if ([BitConverter]::ToUInt32($directory, $position) -ne 0x02014B50) { throw "The directory of $archive has an unknown format." }
            $directory[$position + 5] = 3
            $position += 46 + [BitConverter]::ToUInt16($directory, $position + 28) + [BitConverter]::ToUInt16($directory, $position + 30) + [BitConverter]::ToUInt16($directory, $position + 32)
        }
        $null = $file.Seek($start, 'Begin')
        $file.Write($directory)
    }
    finally { $file.Dispose() }
}

Export-ModuleMember -Function New-Package
