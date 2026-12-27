# Stable offline executables + a transparent external patch ZIP.
# Mod version and script bytes are not inputs to the executable compiler.
# Supports local deterministic MSBuild/Roslyn compilation (preferred), legacy csc.exe fallback,
# or packaging pre-built (e.g. SignPath-signed) runtime executables via -RuntimeDir.
param(
    [string]$Out = '',
    [switch]$ForceRebuild,
    [string]$RepositoryRoot = '',
    [string]$RuntimeDir = '',
    [switch]$RequireSigned,
    [string]$ExpectedSignerSubject = '',
    [string]$ExpectedSignerThumbprint = '',
    [string]$ExpectedSourceCommit = ''
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'installer_source.ps1')
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$root = if ($RepositoryRoot) { [IO.Path]::GetFullPath($RepositoryRoot) } else { Split-Path -Parent $PSScriptRoot }
$patchRoot = Join-Path $root 'patch'
$gdcRoot = Join-Path $root 'patch_gdc'
$installerDir = Join-Path $root 'installer'
$sourcePath = Join-Path $installerDir 'Installer.cs'
$appManifest = Join-Path $installerDir 'app.manifest'
$iconPath = Join-Path $installerDir 'overtime.ico'
$launcherProj = Join-Path $installerDir 'OvertimeLauncher.csproj'
$cliProj = Join-Path $installerDir 'OvertimeInstall.csproj'
$legacyCompiler = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$legacyFramework = Split-Path -Parent $legacyCompiler
$utf8 = [Text.UTF8Encoding]::new($false)

foreach ($needed in @($patchRoot,$gdcRoot,$sourcePath,$appManifest)) {
    if (-not (Test-Path -LiteralPath $needed)) { throw "Missing build input: $needed" }
}
if ($RequireSigned -and [string]::IsNullOrWhiteSpace($RuntimeDir)) {
    throw '-RequireSigned requires -RuntimeDir pointing to pre-signed runtime executables.'
}
if (($ExpectedSignerSubject -or $ExpectedSignerThumbprint) -and -not $RequireSigned) {
    throw '-ExpectedSignerSubject and -ExpectedSignerThumbprint require -RequireSigned.'
}
# The trust anchor must come from the caller, never from the supplied artifact.
if ($RequireSigned -and $ExpectedSignerThumbprint -cnotmatch '\A[0-9A-Fa-f]{40}\z') {
    throw '-RequireSigned requires -ExpectedSignerThumbprint (40 hexadecimal characters from a trusted source).'
}

function Hash-Bytes([byte[]]$Bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','') } finally { $sha.Dispose() }
}
function Read-Constant([string]$Text, [string]$Name) {
    $declarations = [regex]::Matches($Text, '(?m)^\s*public\s+const\s+string\s+' + [regex]::Escape($Name) + '\s*=\s*"([^"\r\n]+)"\s*;')
    if ($declarations.Count -ne 1) { throw "Expected one string constant $Name" }
    $declarations[0].Groups[1].Value
}
function Remove-BuildStage([string]$Path, [string]$Parent) {
    $resolved = [IO.Path]::GetFullPath($Path)
    $boundary = [IO.Path]::GetFullPath($Parent).TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
    if (-not $resolved.StartsWith($boundary,[StringComparison]::OrdinalIgnoreCase) -or (Split-Path -Leaf $resolved) -notlike '.build-*') { throw "Refusing cleanup: $resolved" }
    if (Test-Path -LiteralPath $resolved) { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
function Write-Zip([string]$Path, $Entries) {
    $file = [IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {
        $zip = [IO.Compression.ZipArchive]::new($file,[IO.Compression.ZipArchiveMode]::Create,$true)
        try {
            foreach ($item in $Entries) {
                $entry = $zip.CreateEntry($item.Name,[IO.Compression.CompressionLevel]::Optimal)
                $entry.LastWriteTime = [DateTimeOffset]::new(2000,1,1,0,0,0,[TimeSpan]::Zero)
                $stream = $entry.Open()
                try { $stream.Write($item.Bytes,0,$item.Bytes.Length) } finally { $stream.Dispose() }
            }
        } finally { $zip.Dispose() }
    } finally { $file.Dispose() }
}
function Assert-PlainDirectory([string]$Path) {
    $probe = [IO.Path]::GetFullPath($Path)
    while (-not (Test-Path -LiteralPath $probe)) { $probe = Split-Path -Parent $probe }
    $node = Get-Item -LiteralPath $probe
    while ($null -ne $node) {
        if ($node.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Reparse point in path: $($node.FullName)" }
        $node = $node.Parent
    }
}
function Find-ModernMSBuild {
    $refDir = 'C:\Program Files (x86)\Reference Assemblies\Microsoft\Framework\.NETFramework\v4.7.2'
    if (-not (Test-Path -LiteralPath (Join-Path $refDir 'mscorlib.dll'))) { return $null }
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (Test-Path -LiteralPath $vswhere) {
        $found = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\MSBuild.exe' 2>$null | Select-Object -First 1
        if ($found -and (Test-Path -LiteralPath $found)) { return [IO.Path]::GetFullPath($found) }
    }
    foreach ($rootDir in @('C:\Program Files\Microsoft Visual Studio','C:\Program Files (x86)\Microsoft Visual Studio')) {
        if (-not (Test-Path -LiteralPath $rootDir)) { continue }
        $hit = Get-ChildItem -LiteralPath $rootDir -Recurse -Filter 'MSBuild.exe' -File -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match '\\MSBuild\\Current\\Bin\\MSBuild\.exe$' } |
            Sort-Object FullName -Descending | Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }
    $cmd = Get-Command msbuild.exe -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source -notlike '*\Microsoft.NET\Framework*') { return $cmd.Source }
    return $null
}
function Get-AuthenticodeRecord([string]$Path) {
    $sig = Get-AuthenticodeSignature -LiteralPath $Path
    $rec = [ordered]@{
        status = [string]$sig.Status
        signed = ($sig.Status -eq 'Valid')
    }
    if ($null -ne $sig.SignerCertificate) {
        $rec.subject = [string]$sig.SignerCertificate.Subject
        $rec.thumbprint = [string]$sig.SignerCertificate.Thumbprint
    }
    if ($null -ne $sig.TimeStamperCertificate) {
        $rec.timestamper = [string]$sig.TimeStamperCertificate.Subject
    }
    # Windows often puts absolute paths into localized signature diagnostics.
    Write-Verbose ([string]$sig.StatusMessage)
    return $rec
}

$checkout = Get-InstallerCheckout $root
$runtimeCommit = ''
$sourceBytes = [IO.File]::ReadAllBytes($sourcePath)
$code = $utf8.GetString($sourceBytes).TrimStart([char]0xFEFF)
$networkSource = [IO.File]::ReadAllText((Join-Path $patchRoot 'modules/multiplayer/network_manager.gd'))
$tagMatch = [regex]::Match($networkSource, 'MP8_VERSION_TAG\s*:\s*String\s*=\s*"([^"]+)"')
if (-not $tagMatch.Success) { throw 'Missing MP8_VERSION_TAG' }
$modTag = $tagMatch.Groups[1].Value
if ($modTag -notmatch '^overtime-[0-9]+\.[0-9]+(?:\.[0-9]+)?(?:-[a-z0-9][a-z0-9.-]*)?$') { throw 'Unsafe Mod tag' }
$modVersion = $modTag.Substring('overtime-'.Length)
$runtimeVersion = Read-Constant $code 'ReleaseNum'
if ($runtimeVersion -notmatch '\A([0-9]+\.[0-9]+)(?:\.([0-9]+))?(?:-[a-z0-9][a-z0-9.-]*)?\z') { throw 'Unsafe installer version' }
$patchNumber = if ($Matches[2]) { $Matches[2] } else { '0' }
$binaryVersion = "$($Matches[1]).$patchNumber.0"
$gameVersion = Read-Constant $code 'GameVersion'
$vanillaHash = Read-Constant $code 'VanillaSha'
$sizeMatch = [regex]::Match($code, '\bVanillaSize\s*=\s*([0-9]+)L')
if (-not $sizeMatch.Success) { throw 'Missing VanillaSize' }
$vanillaSize = $sizeMatch.Groups[1].Value

if ([string]::IsNullOrWhiteSpace($Out)) { $Out = Join-Path $root "dist/overtime-$modVersion-launcher-$runtimeVersion" }
$outDir = [IO.Path]::GetFullPath($Out)
foreach ($protected in @($root, $patchRoot, $gdcRoot, (Join-Path $root 'src'), $installerDir, (Join-Path $root 'tools'), (Join-Path $root 'mpml'), (Join-Path $root 'game_test'))) {
    $boundary = [IO.Path]::GetFullPath($protected).TrimEnd('\','/')
    if ($outDir.TrimEnd('\','/') -eq $boundary -or $boundary.StartsWith($outDir.TrimEnd('\','/') + '\',[StringComparison]::OrdinalIgnoreCase) -or ($protected -ne $root -and $outDir.StartsWith($boundary + '\',[StringComparison]::OrdinalIgnoreCase))) { throw "Unsafe output directory: $outDir" }
}
$playerArchive = "Machine-Party-Overtime-$modVersion.zip"
$consoleArchive = "Machine-Party-Overtime-$modVersion-CLI.zip"
$outputNames = @('overtime_launcher.exe','overtime_install.exe','overtime_payload.zip','BUILDINFO.json','SHA256SUMS.txt','README.md',$playerArchive,$consoleArchive)

function Assert-OutputOwnership {
    Assert-PlainDirectory $outDir
    if (-not (Test-Path -LiteralPath $outDir)) { return }
    if (-not (Test-Path -LiteralPath $outDir -PathType Container)) { throw 'Out must be a directory' }
    $lockPath = Join-Path $outDir '.installer-build.lock'
    if ((Test-Path -LiteralPath $lockPath) -and ((Get-Item -LiteralPath $lockPath).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Linked build lock' }
    $items = @(Get-ChildItem -LiteralPath $outDir -Force | Where-Object Name -ne '.installer-build.lock')
    foreach ($item in $items) {
        if ($item.PSIsContainer -or $item.Name -notin $outputNames -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Unowned output item: $($item.FullName)" }
    }
    if ($items.Count -eq 0) { return }
    $existing = Get-Content -LiteralPath (Join-Path $outDir 'BUILDINFO.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($existing.format -ne 1 -or $existing.modTag -ne $modTag -or $existing.playerArchive -ne $playerArchive -or $existing.consoleArchive -ne $consoleArchive -or @($existing.artifacts).Count -ne 3) { throw 'Output is not a matching installer candidate directory' }
    foreach ($record in $existing.artifacts) {
        if ($record.name -notin @('overtime_launcher.exe','overtime_install.exe','overtime_payload.zip') -or (Get-FileHash -LiteralPath (Join-Path $outDir $record.name)).Hash -ne $record.sha256) { throw 'Existing output differs from its build record; use a new -Out directory' }
    }
}

Assert-OutputOwnership
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$outLock = [IO.File]::Open((Join-Path $outDir '.installer-build.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
$cacheLock = $null
$stage = Join-Path $outDir ('.build-' + [guid]::NewGuid().ToString('N'))
try {
    Assert-OutputOwnership
    New-Item -ItemType Directory -Path $stage | Out-Null
    Write-Host "[1/5] Verify compiled inputs: $modTag / installer $runtimeVersion"
    $sources = @(Get-ChildItem -LiteralPath $patchRoot -Recurse -Filter '*.gd' -File | Sort-Object FullName)
    if ($sources.Count -lt 1 -or $sources.Count -gt 256) { throw 'Patch count outside limits' }
    if (@($sources | Group-Object BaseName | Where-Object Count -gt 1).Count) { throw 'Duplicate compiled script basename' }
    $manifest = [Collections.Generic.List[string]]::new()
    foreach ($line in @("OVERTIME-PAYLOAD`t1","mod_tag`t$modTag","game_version`t$gameVersion","vanilla_sha256`t$vanillaHash","vanilla_size`t$vanillaSize")) { $manifest.Add($line) }
    $payloadEntries = [Collections.Generic.List[object]]::new()
    $sourceRecords = [Collections.Generic.List[object]]::new()
    $total = 0L
    for ($i=0; $i -lt $sources.Count; $i++) {
        $source = $sources[$i]
        $compiledPath = Join-Path $gdcRoot ($source.BaseName + '.gdc')
        if (-not (Test-Path -LiteralPath $compiledPath)) { throw "Missing bytecode: $compiledPath" }
        if ((Get-Item -LiteralPath $compiledPath).LastWriteTimeUtc -lt $source.LastWriteTimeUtc) { throw "Stale bytecode; run build.ps1 -CompileOnly: $($source.Name)" }
        $bytes = [IO.File]::ReadAllBytes($compiledPath)
        if ($bytes.Length -eq 0 -or $bytes.Length -gt 4MB) { throw "Script size outside limits: $($source.Name)" }
        $total += $bytes.Length
        if ($total -gt 32MB) { throw 'Payload exceeds limit' }
        $relative = $source.FullName.Substring($patchRoot.Length + 1).Replace('\','/')
        $target = 'res://' + $relative.Substring(0,$relative.Length-3) + '.gdc'
        $entryName = 'scripts/{0:D3}.gdc' -f $i
        $hash = Hash-Bytes $bytes
        $manifest.Add("file`t$target`t$entryName`t$($bytes.Length)`t$hash")
        $payloadEntries.Add([pscustomobject]@{Name=$entryName;Bytes=$bytes})
        $sourceRecords.Add([ordered]@{path=('patch/'+$relative);sha256=(Get-FileHash -LiteralPath $source.FullName -Algorithm SHA256).Hash;bytecodeSha256=$hash})
    }
    $manifestBytes = $utf8.GetBytes(($manifest -join "`n") + "`n")
    if ($manifestBytes.Length -gt 128KB) { throw 'Manifest exceeds limit' }
    Write-Zip (Join-Path $stage 'overtime_payload.zip') (@([pscustomobject]@{Name='manifest.txt';Bytes=$manifestBytes}) + @($payloadEntries.ToArray()))

    $runtimeNames = @('overtime_launcher.exe','overtime_install.exe')
    $runtimeRecords = [Collections.Generic.List[object]]::new()
    $compilerPlans = @()
    $cacheValid = $false
    $cacheDir = ''
    $cacheRoot = ''
    $compilerMode = ''
    $runtimeKey = ''
    $useExternalRuntime = -not [string]::IsNullOrWhiteSpace($RuntimeDir)

    if ($useExternalRuntime) {
        Write-Host '[2/5] Verify and stage pre-built runtime executables'
        $extDir = [IO.Path]::GetFullPath($RuntimeDir)
        Assert-PlainDirectory $extDir
        if (-not (Test-Path -LiteralPath $extDir -PathType Container)) { throw "RuntimeDir not found: $extDir" }
        $compilerMode = 'external-runtime'
        $extInputs = @('overtime-external-runtime-v1')
        $sumsPath = Join-Path $extDir 'SHA256SUMS.txt'
        # Inspect the directory entry before treating an optional manifest as absent.
        # A junction, directory, or dangling link must never turn off checksum checks.
        $sumsItem = Get-ChildItem -LiteralPath $extDir -Filter 'SHA256SUMS.txt' -Force
        if ($null -ne $sumsItem) {
            if (($sumsItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $sumsItem.LinkType) { throw "Linked runtime checksum manifest: $sumsPath" }
            if ($sumsItem.PSIsContainer) { throw "Invalid runtime checksum manifest: $sumsPath" }
            $runtimeSums = @(Get-Content -LiteralPath $sumsPath -Encoding UTF8)
        } elseif ($RequireSigned) {
            throw 'Use the full signed CI artifact including its post-signing SHA256SUMS.txt'
        }
        foreach ($name in $runtimeNames) {
            $extFile = Join-Path $extDir $name
            if (-not (Test-Path -LiteralPath $extFile -PathType Leaf)) { throw "Missing runtime executable in RuntimeDir: $extFile" }
            $exeItem = Get-Item -LiteralPath $extFile -Force
            if (($exeItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $exeItem.LinkType) { throw "Linked runtime executable: $extFile" }
            $bytes = [IO.File]::ReadAllBytes($extFile)
            if ($bytes.Length -eq 0 -or $bytes.Length -gt 5MB) { throw "Unexpected runtime executable size: $name" }
            $h = Hash-Bytes $bytes
            $runtimeRecords.Add([pscustomobject]@{path=$extFile;name=$name;sha256=$h})
            $extInputs += "$name`:$h"
            $stagedExe = Join-Path $stage $name
            [IO.File]::WriteAllBytes($stagedExe, $bytes)
            if ($null -ne $sumsItem) {
                $lines = @($runtimeSums -match ('\s+\*?' + [regex]::Escape($name) + '$'))
                if ($lines.Count -ne 1 -or $lines[0] -notmatch ('^' + $h + '\s+\*?' + [regex]::Escape($name) + '$')) {
                    throw "Runtime checksum mismatch for $name"
                }
            }
        }
        $runtimeKey = Hash-Bytes ($utf8.GetBytes($extInputs -join "`n"))
    } else {
        Write-Host '[2/5] Build or reuse unchanged runtime executables'
        $inputDir = Join-Path $stage 'inputs'
        New-Item -ItemType Directory -Path $inputDir | Out-Null
        $modernMsbuild = $null
        if ((Test-Path -LiteralPath $launcherProj) -and (Test-Path -LiteralPath $cliProj) -and (Test-Path -LiteralPath $iconPath)) {
            $modernMsbuild = Find-ModernMSBuild
        }
        if ($modernMsbuild) {
            $compilerMode = 'msbuild-roslyn'
            $roslynDir = Join-Path (Split-Path -Parent $modernMsbuild) 'Roslyn'
            $stageFiles = @($sourcePath, $appManifest, $iconPath, $launcherProj, $cliProj)
            foreach ($path in $stageFiles) {
                $bytes = if ($path -eq $sourcePath) { $sourceBytes } else { [IO.File]::ReadAllBytes($path) }
                $name = Split-Path -Leaf $path
                [IO.File]::WriteAllBytes((Join-Path $inputDir $name), $bytes)
                $runtimeRecords.Add([pscustomobject]@{path=$path;name=$name;sha256=(Hash-Bytes $bytes)})
            }
            $refDir = 'C:\Program Files (x86)\Reference Assemblies\Microsoft\Framework\.NETFramework\v4.7.2'
            foreach ($refName in @('mscorlib.dll','System.dll','System.Core.dll','System.IO.Compression.dll','System.Drawing.dll','System.Windows.Forms.dll')) {
                $refPath = Join-Path $refDir $refName
                if (Test-Path -LiteralPath $refPath) {
                    $runtimeRecords.Add([pscustomobject]@{path=$refPath;name=('ref472/' + $refName);sha256=(Get-FileHash -LiteralPath $refPath -Algorithm SHA256).Hash})
                }
            }
            foreach ($toolPath in @($modernMsbuild, (Join-Path $roslynDir 'csc.exe'), (Join-Path $roslynDir 'Microsoft.CodeAnalysis.CSharp.dll'))) {
                $tName = Split-Path -Leaf $toolPath
                $tHash = if (Test-Path -LiteralPath $toolPath) { (Get-FileHash -LiteralPath $toolPath -Algorithm SHA256).Hash } else { 'absent' }
                $runtimeRecords.Add([pscustomobject]@{path=$toolPath;name=('toolchain/' + $tName);sha256=$tHash})
            }
            $compilerPlans = @(
                [pscustomobject]@{name='overtime_launcher.exe';project='inputs\OvertimeLauncher.csproj';outSub='inputs\bin\Release\launcher\overtime_launcher.exe';arguments=@('inputs\OvertimeLauncher.csproj','/nologo','/v:minimal','/t:Rebuild','/p:Configuration=Release','/p:Platform=AnyCPU','/p:Deterministic=true','/p:DeterministicSourcePaths=false')},
                [pscustomobject]@{name='overtime_install.exe';project='inputs\OvertimeInstall.csproj';outSub='inputs\bin\Release\cli\overtime_install.exe';arguments=@('inputs\OvertimeInstall.csproj','/nologo','/v:minimal','/t:Rebuild','/p:Configuration=Release','/p:Platform=AnyCPU','/p:Deterministic=true','/p:DeterministicSourcePaths=false')}
            )
        } else {
            if (-not (Test-Path -LiteralPath $legacyCompiler)) { throw "Missing compiler: neither modern MSBuild nor $legacyCompiler found." }
            $compilerMode = 'netfx4-csc'
            $references = @('mscorlib.dll','System.dll','System.Core.dll','System.IO.Compression.dll','System.Drawing.dll','System.Windows.Forms.dll')
            $extraFiles = @($sourcePath,$appManifest)
            if (Test-Path -LiteralPath $iconPath) { $extraFiles += $iconPath }
            foreach ($path in $extraFiles + @($references | ForEach-Object { Join-Path $legacyFramework $_ })) {
                $bytes = if ($path -eq $sourcePath) { $sourceBytes } else { [IO.File]::ReadAllBytes($path) }
                $name = Split-Path -Leaf $path
                [IO.File]::WriteAllBytes((Join-Path $inputDir $name), $bytes)
                $runtimeRecords.Add([pscustomobject]@{path=$path;name=$name;sha256=(Hash-Bytes $bytes)})
            }
            foreach ($name in @('csc.exe','csc.exe.config','cscomp.dll')) {
                $path = Join-Path $legacyFramework $name
                $hash = if (Test-Path -LiteralPath $path) { (Get-FileHash -LiteralPath $path).Hash } else { 'absent' }
                $runtimeRecords.Add([pscustomobject]@{path=$path;name=$name;sha256=$hash})
            }
            foreach ($name in $runtimeNames) {
                $arguments = @('/nologo','/noconfig','/nostdlib+','/platform:anycpu','/optimize+','/codepage:65001','/win32manifest:inputs\app.manifest',('/out:'+$name))
                if (Test-Path -LiteralPath $iconPath) { $arguments += '/win32icon:inputs\overtime.ico' }
                foreach ($ref in @('mscorlib.dll','System.dll','System.Core.dll','System.IO.Compression.dll')) { $arguments += '/reference:inputs\' + $ref }
                if ($name -eq 'overtime_launcher.exe') { $arguments += @('/target:winexe','/define:GUI','/reference:inputs\System.Drawing.dll','/reference:inputs\System.Windows.Forms.dll') } else { $arguments += '/target:exe' }
                $arguments += 'inputs\Installer.cs'
                $compilerPlans += [pscustomobject]@{name=$name;arguments=$arguments}
            }
        }

        # Hash the actual compiler mode, argv, and all immutable inputs.
        $runtimeInputs = @('overtime-runtime-cache-v3', ('mode:' + $compilerMode), ($compilerPlans | ConvertTo-Json -Depth 5 -Compress))
        foreach ($record in $runtimeRecords) { $runtimeInputs += $record.name + ':' + $record.sha256 }
        $runtimeKey = Hash-Bytes ($utf8.GetBytes($runtimeInputs -join "`n"))
        $cacheRoot = Join-Path $root 'dist/installer-runtime'
        Assert-PlainDirectory $cacheRoot
        New-Item -ItemType Directory -Force -Path $cacheRoot | Out-Null
        $cacheLock = [IO.File]::Open((Join-Path $cacheRoot '.runtime-build.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        $cacheDir = Join-Path $cacheRoot $runtimeKey
        $cacheIndex = Join-Path $cacheDir 'runtime.json'
        if (Test-Path -LiteralPath $cacheIndex) {
            try {
                $cached = Get-Content -LiteralPath $cacheIndex -Raw -Encoding UTF8 | ConvertFrom-Json
                $cacheValid = $cached.key -eq $runtimeKey -and @($cached.files).Count -eq 2 -and @($cached.files.name | Select-Object -Unique).Count -eq 2
                foreach ($record in $cached.files) {
                    if ($record.name -notin @('overtime_launcher.exe','overtime_install.exe')) { $cacheValid=$false; break }
                    if ((Get-FileHash -LiteralPath (Join-Path $cacheDir $record.name) -Algorithm SHA256).Hash -ne $record.sha256) { $cacheValid=$false; break }
                }
            } catch { $cacheValid = $false }
        }
        if ($cacheValid -and -not $ForceRebuild) {
            foreach ($name in $runtimeNames) { Copy-Item -LiteralPath (Join-Path $cacheDir $name) -Destination (Join-Path $stage $name) }
            Write-Host "      Reused runtime $runtimeKey ($compilerMode)"
        } else {
            Push-Location $stage
            try {
                foreach ($plan in $compilerPlans) {
                    $arguments = $plan.arguments
                    if ($compilerMode -eq 'msbuild-roslyn') {
                        $compilerOutput = & $modernMsbuild @arguments 2>&1
                        if ($LASTEXITCODE -ne 0) { throw "MSBuild failed: $compilerOutput" }
                        if ($compilerOutput) { $compilerOutput | Write-Host }
                        Copy-Item -LiteralPath (Join-Path $stage $plan.outSub) -Destination (Join-Path $stage $plan.name) -Force
                    } else {
                        $compilerOutput = & $legacyCompiler @arguments 2>&1
                        if ($LASTEXITCODE -ne 0) { throw "Compiler failed: $compilerOutput" }
                        if ($compilerOutput) { $compilerOutput | Write-Host }
                    }
                    if ((Get-Item -LiteralPath (Join-Path $stage $plan.name)).Length -gt 5MB) { throw 'Unexpected executable size' }
                }
            } finally { Pop-Location }
            Write-Host "      Compiled runtime $runtimeKey ($compilerMode)"
        }
    }

    # Enforce version and product identity for BOTH local builds and external runtimes
    # before invoking the CLI, writing BUILDINFO.json, or populating the local cache.
    foreach ($name in $runtimeNames) {
        $stagedExe = Join-Path $stage $name
        $version = [Diagnostics.FileVersionInfo]::GetVersionInfo($stagedExe)
        $assembly = [Reflection.AssemblyName]::GetAssemblyName($stagedExe)
        if ($version.ProductVersion -cne $runtimeVersion -or $version.FileVersion -cne $binaryVersion -or $assembly.Version.ToString() -cne $binaryVersion) {
            throw "Runtime version mismatch for $name (expected $runtimeVersion / $binaryVersion, found product $($version.ProductVersion), file $($version.FileVersion), assembly $($assembly.Version))"
        }
        if ($version.OriginalFilename -ine $name -or $version.ProductName -cne 'Machine Party Overtime' -or $assembly.Name -ine [IO.Path]::GetFileNameWithoutExtension($name)) {
            throw "Runtime identity mismatch for $name"
        }
    }

    $signatureRecords = [ordered]@{}
    $allSigned = $true
    foreach ($name in $runtimeNames) {
        $sigRec = Get-AuthenticodeRecord (Join-Path $stage $name)
        $signatureRecords[$name] = $sigRec
        if (-not $sigRec.signed) { $allSigned = $false }
    }
    if ($RequireSigned -and -not $allSigned) {
        $bad = ($runtimeNames | Where-Object { -not $signatureRecords[$_].signed } | ForEach-Object { "$_=$($signatureRecords[$_].status)" }) -join ', '
        throw "Authenticode signature required but invalid/missing: $bad"
    }
    if ($RequireSigned) {
        foreach ($name in $runtimeNames) {
            $sigRec = $signatureRecords[$name]
            if ($ExpectedSignerSubject -and -not [string]::Equals($sigRec.subject, $ExpectedSignerSubject, [StringComparison]::Ordinal)) {
                throw "Authenticode signer subject mismatch for $name (expected '$ExpectedSignerSubject', found '$($sigRec.subject)')"
            }
            if (-not [string]::Equals($sigRec.thumbprint, $ExpectedSignerThumbprint, [StringComparison]::OrdinalIgnoreCase)) {
                throw "Authenticode signer thumbprint mismatch for $name (expected '$ExpectedSignerThumbprint', found '$($sigRec.thumbprint)')"
            }
        }
    }

    if ($RequireSigned -or $ExpectedSourceCommit) {
        if ($useExternalRuntime) {
            $runtimeFile = Join-Path $extDir 'SOURCE_COMMIT.txt'
            if (-not (Test-Path -LiteralPath $runtimeFile -PathType Leaf) -or (Get-Item -LiteralPath $runtimeFile -Force).LinkType) { throw 'Expected CI SOURCE_COMMIT.txt for the external runtime.' }
            $runtimeBytes = [IO.File]::ReadAllBytes($runtimeFile)
            $runtimeRecords.Add([pscustomobject]@{path=$runtimeFile;name='SOURCE_COMMIT.txt';sha256=(Hash-Bytes $runtimeBytes)})
            $runtimeCommit = $utf8.GetString($runtimeBytes).Trim()
            if (!$runtimeCommit) { throw 'Missing runtime source commit.' }
        }
        Assert-InstallerSource $root $ExpectedSourceCommit $sourceRecords.ToArray() $runtimeCommit
    }
    Write-Host '[3/5] Verify payload through the actual installer entry point'
    $cliBin = Join-Path $stage 'overtime_install.exe'
    $verifyOutput = & $cliBin --verify-package 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Installer verification failed: $verifyOutput" }
    $verifyOutput | Write-Host

    Write-Host '[4/5] Record hashes and package the candidate'
    # Another development process must not change inputs while this candidate is
    # being assembled. Timestamps reject stale builds; hashes detect this race.
    foreach ($record in $sourceRecords) {
        $currentSource = Join-Path $root $record.path
        $currentCompiled = Join-Path $gdcRoot (([IO.Path]::GetFileNameWithoutExtension($record.path)) + '.gdc')
        if ((Get-FileHash -LiteralPath $currentSource -Algorithm SHA256).Hash -ne $record.sha256 -or (Get-FileHash -LiteralPath $currentCompiled -Algorithm SHA256).Hash -ne $record.bytecodeSha256) { throw "Build input changed: $($record.path)" }
    }
    if ([IO.File]::ReadAllText($sourcePath) -cne $code -or [IO.File]::ReadAllText((Join-Path $patchRoot 'modules/multiplayer/network_manager.gd')) -cne $networkSource) { throw 'Build metadata changed during assembly' }
    foreach ($record in $runtimeRecords) {
        $currentHash = if (Test-Path -LiteralPath $record.path) { (Get-FileHash -LiteralPath $record.path -Algorithm SHA256).Hash } else { 'absent' }
        if ($currentHash -ne $record.sha256) { throw "Runtime input changed: $($record.name)" }
    }
    Copy-Item -LiteralPath (Join-Path $installerDir 'README.md') -Destination (Join-Path $stage 'README.md')
    $artifactRecords = @()
    $checksumLines = @()
    foreach ($name in @('overtime_launcher.exe','overtime_install.exe','overtime_payload.zip')) {
        $hash = (Get-FileHash -LiteralPath (Join-Path $stage $name) -Algorithm SHA256).Hash
        $artifactRecords += [ordered]@{name=$name;sha256=$hash}
        $checksumLines += "$hash  $name"
    }
    $finalCheckout = Get-InstallerCheckout $root
    if ($checkout.state -ne $finalCheckout.state -or $checkout.head -ne $finalCheckout.head) { throw 'Source checkout changed during assembly.' }
    $signingNote = if ($RequireSigned) {
        'Both Authenticode signatures are valid and match the expected signing certificate.'
    } elseif ($allSigned) {
        'Both Authenticode signatures are valid. The expected publisher was not checked.'
    } else {
        'One or both executables lack a valid Authenticode signature. The expected publisher was not verified.'
    }
    $buildInfo = [ordered]@{
        format = 1
        modTag = $modTag
        installerVersion = $runtimeVersion
        gameVersion = $gameVersion
        # HEAD alone does not cover ignored reconstructed scripts or bytecode.
        sourceCommit = if ($ExpectedSourceCommit) { $checkout.head } elseif ($checkout.state -eq 'clean') { 'unverified' } else { $checkout.state }
        sourceState = $checkout.state
        sourceVerified = [bool]$ExpectedSourceCommit
        runtimeSourceCommit = $runtimeCommit
        compilerMode = $compilerMode
        runtimeKey = $runtimeKey
        allExecutablesSigned = $allSigned
        signerVerified = [bool]$RequireSigned
        signatures = $signatureRecords
        scriptCount = $sources.Count
        playerArchive = $playerArchive
        consoleArchive = $consoleArchive
        artifacts = $artifactRecords
        sources = $sourceRecords.ToArray()
        notes = "$signingNote Defender evaluation remains a separate release check."
    }
    [IO.File]::WriteAllText((Join-Path $stage 'BUILDINFO.json'),($buildInfo | ConvertTo-Json -Depth 6),$utf8)
    [IO.File]::WriteAllText((Join-Path $stage 'SHA256SUMS.txt'),($checksumLines -join "`n") + "`n",$utf8)
    foreach ($archive in @(@{Name=$playerArchive;Exe='overtime_launcher.exe'},@{Name=$consoleArchive;Exe='overtime_install.exe'})) {
        $archiveEntries = @()
        foreach ($name in @($archive.Exe,'overtime_payload.zip','README.md','BUILDINFO.json','SHA256SUMS.txt') | Sort-Object) { $archiveEntries += [pscustomobject]@{Name=$name;Bytes=[IO.File]::ReadAllBytes((Join-Path $stage $name))} }
        Write-Zip (Join-Path $stage $archive.Name) $archiveEntries
    }

    # Publish local compiler cache only after all input checks and package assembly pass.
    if ((-not $useExternalRuntime) -and (-not $cacheValid)) {
        $cacheStage = Join-Path $stage 'runtime-cache'
        New-Item -ItemType Directory -Path $cacheStage | Out-Null
        $cacheRecords = @()
        foreach ($name in $runtimeNames) {
            Copy-Item -LiteralPath (Join-Path $stage $name) -Destination (Join-Path $cacheStage $name)
            $cacheRecords += [ordered]@{name=$name;sha256=(Get-FileHash -LiteralPath (Join-Path $cacheStage $name) -Algorithm SHA256).Hash}
        }
        [IO.File]::WriteAllText((Join-Path $cacheStage 'runtime.json'),([ordered]@{key=$runtimeKey;compilerMode=$compilerMode;files=$cacheRecords;compilerPlans=$compilerPlans;inputs=@($runtimeRecords | Select-Object name,sha256)} | ConvertTo-Json -Depth 6),$utf8)
        if (Test-Path -LiteralPath $cacheDir) {
            $resolved = [IO.Path]::GetFullPath($cacheDir)
            if (-not $resolved.StartsWith([IO.Path]::GetFullPath($cacheRoot).TrimEnd('\') + '\',[StringComparison]::OrdinalIgnoreCase) -or (Split-Path -Leaf $resolved) -notmatch '^[A-F0-9]{64}$' -or ((Get-Item -LiteralPath $resolved).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe runtime cache path' }
            Move-Item -LiteralPath $resolved -Destination ($resolved + '.rejected-' + [guid]::NewGuid().ToString('N'))
        }
        Move-Item -LiteralPath $cacheStage -Destination $cacheDir
    }

    Write-Host '[5/5] Publish candidate files locally'
    foreach ($item in Get-ChildItem -LiteralPath $stage -File) { Move-Item -LiteralPath $item.FullName -Destination (Join-Path $outDir $item.Name) -Force }
    Write-Host "Candidate: $outDir"
    Write-Host "Player archive: $playerArchive (keep payload beside the exe)"
    Write-Host "Compiler mode: $compilerMode | Signed: $allSigned | Expected signer verified: $([bool]$RequireSigned)"
    if (-not $allSigned) { Write-Host 'Defender detection reduction has not been established by this build.' }
} finally {
    if ($null -ne $cacheLock) { $cacheLock.Dispose() }
    $outLock.Dispose()
    Remove-BuildStage $stage $outDir
}
