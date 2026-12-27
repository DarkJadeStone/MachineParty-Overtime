param(
    [Parameter(Mandatory=$true)][string]$Directory,
    [string]$MpmlDirectory = '',
    [switch]$RequireSigned,
    [string]$ExpectedSignerSubject = '',
    [string]$ExpectedSignerThumbprint = '',
    [string]$ExpectedSourceCommit = ''
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'installer_source.ps1')
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (($ExpectedSignerSubject -or $ExpectedSignerThumbprint) -and -not $RequireSigned) {
    throw '-ExpectedSignerSubject and -ExpectedSignerThumbprint require -RequireSigned.'
}
if ($RequireSigned -and $ExpectedSignerThumbprint -cnotmatch '\A[0-9A-Fa-f]{40}\z') {
    throw '-RequireSigned requires -ExpectedSignerThumbprint (40 hexadecimal characters from a trusted source).'
}
$directoryPath = (Resolve-Path -LiteralPath $Directory).Path
for ($node = Get-Item -LiteralPath $directoryPath -Force; $null -ne $node; $node = $node.Parent) {
    if ($node.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked distribution path: $($node.FullName)" }
}
function Assert-DistributionFile([string]$Name) {
    if (-not $Name -or [IO.Path]::GetFileName($Name) -cne $Name) { throw "Invalid distribution filename: $Name" }
    $path = Join-Path $directoryPath $Name
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Distribution missing: $Name" }
    $item = Get-Item -LiteralPath $path -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.LinkType) { throw "Linked distribution file: $Name" }
}
foreach ($name in @('overtime_launcher.exe', 'overtime_install.exe', 'overtime_payload.zip', 'BUILDINFO.json', 'SHA256SUMS.txt', 'README.md')) {
    Assert-DistributionFile $name
}
$info = Get-Content -LiteralPath (Join-Path $directoryPath 'BUILDINFO.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if ($info.format -ne 1 -or -not $info.runtimeKey -or -not $info.modTag) { throw 'Invalid BUILDINFO.json' }
if ($info.installerVersion -isnot [string] -or $info.installerVersion -notmatch '\A([0-9]+\.[0-9]+)(?:\.([0-9]+))?(?:-[a-z0-9][a-z0-9.-]*)?\z') { throw 'Invalid installer version in BUILDINFO.json' }
$patchNumber = if ($Matches[2]) { $Matches[2] } else { '0' }
$binaryVersion = "$($Matches[1]).$patchNumber.0"
$allSigned = $true
foreach ($name in @('overtime_launcher.exe','overtime_install.exe')) {
    $path = Join-Path $directoryPath $name
    $version = [Diagnostics.FileVersionInfo]::GetVersionInfo($path)
    $assembly = [Reflection.AssemblyName]::GetAssemblyName($path)
    if ($version.ProductVersion -cne $info.installerVersion -or $version.FileVersion -cne $binaryVersion -or
        $assembly.Version.ToString() -cne $binaryVersion -or $assembly.Name -ine [IO.Path]::GetFileNameWithoutExtension($name) -or
        $version.OriginalFilename -ine $name -or $version.ProductName -cne 'Machine Party Overtime') { throw "Runtime identity mismatch: $name" }

    # BUILDINFO is a record, not a source of trust. Independently inspect both binaries.
    $sig = Get-AuthenticodeSignature -LiteralPath $path
    $signed = $sig.Status -eq 'Valid'
    if (-not $signed) { $allSigned = $false }
    if ($RequireSigned) {
        if (-not $signed) { throw "Authenticode signature required but invalid/missing: $name" }
        if (-not [string]::Equals($sig.SignerCertificate.Thumbprint, $ExpectedSignerThumbprint, [StringComparison]::OrdinalIgnoreCase)) { throw "Authenticode signer thumbprint mismatch for $name" }
        if ($ExpectedSignerSubject -and -not [string]::Equals($sig.SignerCertificate.Subject, $ExpectedSignerSubject, [StringComparison]::Ordinal)) { throw "Authenticode signer subject mismatch for $name" }
    }
    $record = $info.signatures.$name
    if ($record.status -isnot [string] -or $record.status -cne [string]$sig.Status -or
        $record.signed -isnot [bool] -or $record.signed -ne $signed -or $record.PSObject.Properties['statusMessage'] -or
        [string]$record.thumbprint -ine [string]$sig.SignerCertificate.Thumbprint -or [string]$record.subject -cne [string]$sig.SignerCertificate.Subject) {
        throw "Invalid public signature metadata: $name"
    }
}
if ($info.allExecutablesSigned -isnot [bool] -or $info.allExecutablesSigned -ne $allSigned -or
    ($info.PSObject.Properties['signerVerified'] -and $info.signerVerified -isnot [bool]) -or
    ($info.signerVerified -and -not $allSigned)) {
    throw 'Invalid aggregate signature metadata'
}
if ($info.signerVerified -and -not $RequireSigned) {
    throw 'Recheck the claimed signer with -RequireSigned and -ExpectedSignerThumbprint from a trusted source.'
}
if ($RequireSigned -or $ExpectedSourceCommit -or $info.sourceVerified) {
    if (!$ExpectedSourceCommit -or $info.sourceVerified -isnot [bool] -or !$info.sourceVerified -or
        $info.sourceState -cne 'clean' -or $info.sourceCommit -ne $ExpectedSourceCommit) { throw 'Expected source commit mismatch or missing -ExpectedSourceCommit.' }
    if (($RequireSigned -or $info.compilerMode -eq 'external-runtime') -and !$info.runtimeSourceCommit) { throw 'Missing runtime source commit.' }
    Assert-InstallerSource (Split-Path -Parent $PSScriptRoot) $ExpectedSourceCommit @($info.sources) $info.runtimeSourceCommit
}
if (@($info.artifacts).Count -ne 3 -or @($info.artifacts.name | Select-Object -Unique).Count -ne 3) { throw 'Artifact list must contain the three distinct build artifacts' }
$checksums = @(Get-Content -LiteralPath (Join-Path $directoryPath 'SHA256SUMS.txt') -Encoding UTF8)
if ($checksums.Count -ne 3) { throw 'Checksum file has wrong number of entries' }
foreach ($artifact in $info.artifacts) {
    if ($artifact.name -notin @('overtime_launcher.exe','overtime_install.exe','overtime_payload.zip')) { throw 'Unexpected artifact in build information' }
    $actual = (Get-FileHash -LiteralPath (Join-Path $directoryPath $artifact.name) -Algorithm SHA256).Hash
    if ($actual -ne $artifact.sha256) { throw "Build information hash mismatch: $($artifact.name)" }
    if ($checksums -notcontains "$actual  $($artifact.name)") { throw "Checksum record missing/wrong: $($artifact.name)" }
}
$payload = [IO.Compression.ZipFile]::OpenRead((Join-Path $directoryPath 'overtime_payload.zip'))
try {
    $manifestEntry = $payload.GetEntry('manifest.txt')
    if (-not $manifestEntry) { throw 'Payload manifest missing' }
    $reader = [IO.StreamReader]::new($manifestEntry.Open(), [Text.Encoding]::UTF8)
    try { $manifest = $reader.ReadToEnd() } finally { $reader.Dispose() }
    if (-not $manifest.StartsWith("OVERTIME-PAYLOAD`t1`n")) { throw 'Wrong payload format' }
    if (($manifest -split "`n") -notcontains "mod_tag`t$($info.modTag)") { throw 'Payload and build information versions differ' }
    $fileRows = @($manifest -split "`n" | Where-Object { $_.StartsWith("file`t") })
    if ($fileRows.Count -ne $info.scriptCount -or $payload.Entries.Count -ne $fileRows.Count + 1) { throw 'Payload entry count mismatch' }
    $compiledByTarget = @{}
    foreach ($source in $info.sources) {
        if ($source.path -cnotmatch '^patch/(.+)\.gd$') { throw 'Invalid source manifest path' }
        $compiledByTarget[('res://' + $Matches[1] + '.gdc')] = $source.bytecodeSha256
    }
    if ($compiledByTarget.Count -ne $fileRows.Count) { throw 'Source manifest count mismatch' }
    foreach ($row in $fileRows) {
        $fields = $row -split "`t"
        if ($fields.Count -ne 5) { throw 'Invalid file row' }
        if ($compiledByTarget[$fields[1]] -ne $fields[4]) { throw "Bytecode source mismatch: $($fields[1])" }
        $compiledByTarget.Remove($fields[1])
        $entry = $payload.GetEntry($fields[2])
        if (-not $entry -or $entry.Length -ne [long]$fields[3]) { throw "Entry missing/wrong size: $($fields[2])" }
        $stream = $entry.Open()
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $actual = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') }
        finally { $sha.Dispose(); $stream.Dispose() }
        if ($actual -ne $fields[4]) { throw "Entry hash mismatch: $($fields[2])" }
    }
} finally { $payload.Dispose() }
foreach ($archive in @(@{Name=$info.playerArchive;Exe='overtime_launcher.exe'},@{Name=$info.consoleArchive;Exe='overtime_install.exe'})) {
    Assert-DistributionFile $archive.Name
    $zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $directoryPath $archive.Name))
    try {
        $expected = @('BUILDINFO.json','README.md','SHA256SUMS.txt',$archive.Exe,'overtime_payload.zip') | Sort-Object
        $actual = @($zip.Entries | ForEach-Object FullName) | Sort-Object
        if (@(Compare-Object $expected $actual).Count -ne 0) { throw "Archive has missing or extra files: $($archive.Name)" }
        foreach ($entry in $zip.Entries) {
            $stream = $entry.Open()
            $sha = [Security.Cryptography.SHA256]::Create()
            try { $hash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','') }
            finally { $sha.Dispose(); $stream.Dispose() }
            if ($hash -ne (Get-FileHash -LiteralPath (Join-Path $directoryPath $entry.FullName)).Hash) { throw "Archived content differs: $($entry.FullName)" }
        }
    } finally { $zip.Dispose() }
}
if ($MpmlDirectory) {
    $overlay = [IO.Compression.ZipFile]::OpenRead((Join-Path $MpmlDirectory 'overtime_overlay.zip'))
    try {
        # Godot adds zero-length directory entries; compare actual resources.
        $resources = @($overlay.Entries | Where-Object { -not $_.FullName.EndsWith('/') })
        if ($resources.Count -ne $fileRows.Count) { throw 'MPML resource count differs from installer' }
        foreach ($row in $fileRows) {
            $fields = $row -split "`t"
            $entry = $overlay.GetEntry($fields[1].Substring(6))
            if (-not $entry -or $entry.Length -ne [long]$fields[3]) { throw "MPML resource missing/wrong size: $($fields[1])" }
            $stream = $entry.Open()
            $sha = [Security.Cryptography.SHA256]::Create()
            try { $hash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','') }
            finally { $sha.Dispose(); $stream.Dispose() }
            if ($hash -ne $fields[4]) { throw "MPML bytecode differs: $($fields[1])" }
        }
        Write-Host "PASS installer/MPML parity: $($resources.Count) identical script resources"
    } finally { $overlay.Dispose() }
}
$verifyOutput = & (Join-Path $directoryPath 'overtime_install.exe') --verify-package 2>&1
if ($LASTEXITCODE -ne 0) { throw "Runtime rejected payload: $verifyOutput" }
$verifyOutput
Write-Host "PASS distribution: $($info.modTag), $($info.scriptCount) scripts, runtime $($info.runtimeKey), expected signer verified: $([bool]$RequireSigned)"
