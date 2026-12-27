param()
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$work = Join-Path $env:TEMP ('overtime-build-test-' + [guid]::NewGuid().ToString('N'))
$utf8 = [Text.UTF8Encoding]::new($false)
foreach ($directory in @('installer','patch/modules/multiplayer','patch_gdc','tools')) { New-Item -ItemType Directory -Path (Join-Path $work $directory) -Force | Out-Null }
foreach ($file in @('installer/Installer.cs','installer/app.manifest','installer/overtime.ico','installer/OvertimeLauncher.csproj','installer/OvertimeInstall.csproj','installer/OvertimeInstaller.sln','installer/README.md','tools/build_installer.ps1','tools/installer_source.ps1','tools/test_installer_distribution.ps1','patch/modules/multiplayer/network_manager.gd','patch_gdc/network_manager.gdc')) {
    Copy-Item -LiteralPath (Join-Path $repo $file) -Destination (Join-Path $work $file)
}
[IO.File]::SetLastWriteTimeUtc((Join-Path $work 'patch_gdc/network_manager.gdc'), [DateTime]::UtcNow.AddSeconds(1))
$builder = Join-Path $work 'tools/build_installer.ps1'
$distribution = Join-Path $work 'tools/test_installer_distribution.ps1'
$failures = [Collections.Generic.List[string]]::new()
function Build([string]$Name, [hashtable]$Extra = @{}) { & $builder -Out (Join-Path $work $Name) @Extra }
function Info([string]$Name) { Get-Content -LiteralPath (Join-Path $work "$Name/BUILDINFO.json") -Raw -Encoding UTF8 | ConvertFrom-Json }
function Expect-Rejection([string]$Case, [string]$Pattern, [scriptblock]$Action) {
    try { & $Action } catch {
        if ($_.Exception.Message -match $Pattern) { Write-Host "PASS reject $Case ($Pattern)"; return }
        $failures.Add("Unexpected error for $Case - $($_.Exception.Message)")
        return
    }
    $failures.Add("Accepted invalid case: $Case")
}
function Reject-Build([string]$Case, [string]$Pattern, [hashtable]$Extra = @{}) {
    Expect-Rejection $Case $Pattern { Build $Case $Extra }
    $out = Join-Path $work $Case
    if ((Test-Path -LiteralPath $out) -and @(Get-ChildItem -LiteralPath $out -Force | Where-Object Name -ne '.installer-build.lock').Count) {
        $failures.Add("Rejected build left a candidate or staging files: $Case")
    }
}

Build 'first'
Build 'reuse'
$first = Info 'first'; $reuse = Info 'reuse'
if ($first.runtimeKey -ne $reuse.runtimeKey -or $first.artifacts[0].sha256 -ne $reuse.artifacts[0].sha256 -or $first.artifacts[1].sha256 -ne $reuse.artifacts[1].sha256) { throw 'Unchanged runtime was not reused byte-for-byte' }

if ($first.compilerMode -eq 'msbuild-roslyn') {
    Build 'forced' @{ ForceRebuild = $true }
    $forced = Info 'forced'
    if ($forced.artifacts[0].sha256 -ne $first.artifacts[0].sha256 -or $forced.artifacts[1].sha256 -ne $first.artifacts[1].sha256) {
        throw 'MSBuild Roslyn -ForceRebuild was not byte-for-byte deterministic'
    }
    $projPath = Join-Path $work 'installer/OvertimeInstall.csproj'
    $projOrig = [IO.File]::ReadAllText($projPath)
    [IO.File]::WriteAllText($projPath, $projOrig.Replace('<Optimize>true</Optimize>', '<Optimize>false</Optimize>'), $utf8)
    Build 'flags'
    if ((Info 'flags').runtimeKey -eq $first.runtimeKey) { throw 'Project file option change did not invalidate the cache' }
    [IO.File]::WriteAllText($projPath, $projOrig, $utf8)
} else {
    $builderCode = [IO.File]::ReadAllText($builder)
    [IO.File]::WriteAllText($builder, $builderCode.Replace("'/optimize+'", "'/optimize-'"), $utf8)
    Build 'flags'
    if ((Info 'flags').runtimeKey -eq $first.runtimeKey) { throw 'Actual compiler option change did not invalidate the cache' }
    [IO.File]::WriteAllText($builder, $builderCode, $utf8)
}

# Pre-built external runtime packaging (-RuntimeDir) & -RequireSigned gate
$extRuntime = Join-Path $work 'external-runtime'
New-Item -ItemType Directory -Path $extRuntime | Out-Null
Copy-Item -LiteralPath (Join-Path $work 'first/overtime_launcher.exe') -Destination (Join-Path $extRuntime 'overtime_launcher.exe')
Copy-Item -LiteralPath (Join-Path $work 'first/overtime_install.exe') -Destination (Join-Path $extRuntime 'overtime_install.exe')
Build 'from-external' @{ RuntimeDir = $extRuntime }
$fromExt = Info 'from-external'
if ($fromExt.compilerMode -ne 'external-runtime' -or $fromExt.artifacts[0].sha256 -ne $first.artifacts[0].sha256 -or $fromExt.artifacts[1].sha256 -ne $first.artifacts[1].sha256 -or $fromExt.allExecutablesSigned) {
    throw 'External runtime packaging produced unexpected metadata or hashes'
}
# No real signing material is needed. A format-only sentinel cannot sign anything.
$sentinel = '0' * 40
Reject-Build 'missing-pin' 'requires -ExpectedSignerThumbprint' @{ RuntimeDir=$extRuntime; RequireSigned=$true }
Reject-Build 'subject-only' 'requires -ExpectedSignerThumbprint' @{ RuntimeDir=$extRuntime; RequireSigned=$true; ExpectedSignerSubject='test-only' }
Reject-Build 'invalid-pin' '40 hexadecimal' @{ RuntimeDir=$extRuntime; RequireSigned=$true; ExpectedSignerThumbprint='*' }
Reject-Build 'pin-no-sign' 'require -RequireSigned' @{ RuntimeDir=$extRuntime; ExpectedSignerThumbprint=$sentinel }
Reject-Build 'subject-no-sign' 'require -RequireSigned' @{ RuntimeDir=$extRuntime; ExpectedSignerSubject='test-only' }
Reject-Build 'missing-sums' 'post-signing SHA256SUMS' @{ RuntimeDir=$extRuntime; RequireSigned=$true; ExpectedSignerThumbprint=$sentinel }
foreach ($info in @($first, $fromExt)) {
    if ($info.signerVerified -isnot [bool] -or $info.signerVerified) { $failures.Add('Missing or incorrect signerVerified for unsigned build') }
    foreach ($entry in $info.signatures.PSObject.Properties) {
        if ($entry.Value.PSObject.Properties['statusMessage'] -or -not $entry.Value.status) {
            $failures.Add("Public signature record contains raw diagnostics or lacks status: $($entry.Name)")
        }
    }
}
# Compile an actual compatible older runtime. Its CLI can validate the current
# payload, so --verify-package alone cannot detect a mixed pair.
$source = Join-Path $work 'installer/Installer.cs'
$originalSource = [IO.File]::ReadAllText($source)
$oldSource = $originalSource.Replace('"' + $first.installerVersion + '"', '"0.0.1"')
$oldSource = [regex]::Replace($oldSource, '(Assembly(?:File)?Version\(")[^"]+', '${1}0.0.1.0')
try {
    [IO.File]::WriteAllText($source, $oldSource, $utf8)
    Build 'older-runtime'
} finally { [IO.File]::WriteAllText($source, $originalSource, $utf8) }
foreach ($exe in @('overtime_launcher.exe','overtime_install.exe')) {
    Copy-Item -LiteralPath (Join-Path $work "older-runtime/$exe") -Destination (Join-Path $extRuntime $exe) -Force
    if ([Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $extRuntime $exe)).ProductVersion -ne '0.0.1') { throw 'Wrong old-version fixture' }
    Reject-Build "mixed-$exe" 'Runtime version mismatch' @{ RuntimeDir=$extRuntime }
    Copy-Item -LiteralPath (Join-Path $work "first/$exe") -Destination (Join-Path $extRuntime $exe) -Force
}
$sums = Join-Path $extRuntime 'SHA256SUMS.txt'
$records = @($first.artifacts | Where-Object { $_.name -like '*.exe' } | ForEach-Object { "$($_.sha256)  $($_.name)" })
[IO.File]::WriteAllLines($sums, [string[]]$records, $utf8)
Build 'matched-manifest' @{ RuntimeDir = $extRuntime }
Reject-Build 'require-signed' 'Authenticode signature required but invalid/missing' @{ RuntimeDir=$extRuntime; RequireSigned=$true; ExpectedSignerThumbprint=$sentinel }
[IO.File]::AppendAllText($sums, $records[0] + [Environment]::NewLine, $utf8)
Reject-Build 'duplicate-sums' 'Runtime checksum mismatch' @{ RuntimeDir=$extRuntime }
$records[0] = ('0' * 64) + $records[0].Substring(64)
[IO.File]::WriteAllLines($sums, [string[]]$records, $utf8)
Reject-Build 'mixed-manifest' 'Runtime checksum mismatch' @{ RuntimeDir=$extRuntime }

# Junctions and NTFS hard links work without developer mode or symlink privileges.
$goodSums = Join-Path $work 'checksums.txt'
[IO.File]::WriteAllLines($goodSums, [string[]]($first.artifacts[0..1] | ForEach-Object { "$($_.sha256)  $($_.name)" }), $utf8)
Remove-Item -LiteralPath $sums
New-Item -ItemType HardLink -Path $sums -Target $goodSums | Out-Null
Reject-Build 'linked-manifest' 'Linked runtime checksum manifest' @{ RuntimeDir=$extRuntime }
Remove-Item -LiteralPath $sums
$targetDir = New-Item -ItemType Directory -Path (Join-Path $work 'junction-target')
New-Item -ItemType Junction -Path $sums -Target $targetDir.FullName | Out-Null
try { Reject-Build 'junction-manifest' 'Linked runtime checksum manifest' @{ RuntimeDir=$extRuntime } }
finally { [IO.Directory]::Delete($sums) }
$extLauncher = Join-Path $extRuntime 'overtime_launcher.exe'
$launcherCopy = Join-Path $work 'launcher-copy.exe'
Move-Item -LiteralPath $extLauncher -Destination $launcherCopy
New-Item -ItemType HardLink -Path $extLauncher -Target $launcherCopy | Out-Null
try { Reject-Build 'linked-launcher' 'Linked runtime executable' @{ RuntimeDir=$extRuntime } }
finally { Remove-Item -LiteralPath $extLauncher; Move-Item -LiteralPath $launcherCopy -Destination $extLauncher }
Copy-Item -LiteralPath (Join-Path $extRuntime 'overtime_install.exe') -Destination $extLauncher -Force
try { Reject-Build 'misnamed-launcher' 'Runtime identity mismatch' @{ RuntimeDir=$extRuntime } }
finally { Copy-Item -LiteralPath (Join-Path $work 'first/overtime_launcher.exe') -Destination $extLauncher -Force }

# Check the packaged files independently, before the CLI is launched.
$candidate = Join-Path $work 'from-external'
& $distribution -Directory $candidate
Expect-Rejection 'distribution-missing-pin' 'requires -ExpectedSignerThumbprint' { & $distribution -Directory $candidate -RequireSigned }
Expect-Rejection 'distribution-unsigned' 'Authenticode signature required' { & $distribution -Directory $candidate -RequireSigned -ExpectedSignerThumbprint $sentinel }
if ($fromExt.sourceState -ne 'unavailable' -or $fromExt.sourceVerified) { throw 'A copied directory must not claim a source commit' }
Expect-Rejection 'distribution-source-unavailable' 'Expected source commit mismatch' { & $distribution -Directory $candidate -ExpectedSourceCommit $sentinel }
$candidateInfo = Join-Path $candidate 'BUILDINFO.json'
$savedInfo = [IO.File]::ReadAllText($candidateInfo)
try {
    $fromExt.allExecutablesSigned = $true
    [IO.File]::WriteAllText($candidateInfo, ($fromExt | ConvertTo-Json -Depth 6), $utf8)
    Expect-Rejection 'distribution-false-claim' 'signature metadata' { & $distribution -Directory $candidate }
    $fromExt.allExecutablesSigned = $false
    $fromExt | Add-Member -MemberType NoteProperty -Name signerVerified -Value $true -Force
    [IO.File]::WriteAllText($candidateInfo, ($fromExt | ConvertTo-Json -Depth 6), $utf8)
    Expect-Rejection 'distribution-false-signer' 'signature metadata' { & $distribution -Directory $candidate }
} finally { [IO.File]::WriteAllText($candidateInfo, $savedInfo, $utf8) }
$candidateSums = Join-Path $candidate 'SHA256SUMS.txt'
$sumsCopy = Join-Path $work 'distribution-sums.txt'
Move-Item -LiteralPath $candidateSums -Destination $sumsCopy
New-Item -ItemType HardLink -Path $candidateSums -Target $sumsCopy | Out-Null
try { Expect-Rejection 'distribution-linked-sums' 'Linked distribution file' { & $distribution -Directory $candidate } }
finally { Remove-Item -LiteralPath $candidateSums; Move-Item -LiteralPath $sumsCopy -Destination $candidateSums }

# F7: Local build must reject ReleaseNum vs AssemblyInformationalVersion drift before publishing candidate or cache.
$driftCacheBefore = @(Get-ChildItem -LiteralPath (Join-Path $work 'dist/installer-runtime') -Directory | Select-Object -ExpandProperty Name)
$drifts = [ordered]@{
    ReleaseNum = @('public const string ReleaseNum = "[^"]+";', 'public const string ReleaseNum = "0.0.2";', 'Runtime version mismatch')
    FileVersion = @('AssemblyFileVersion\("[^"]+"\)', 'AssemblyFileVersion("0.0.2.0")', 'Runtime version mismatch')
    AssemblyVersion = @('AssemblyVersion\("[^"]+"\)', 'AssemblyVersion("0.0.2.0")', 'Runtime version mismatch')
    ProductName = @('AssemblyProduct\("[^"]+"\)', 'AssemblyProduct("Test product")', 'Runtime identity mismatch')
}
try {
    foreach ($key in $drifts.Keys) {
        $case = $drifts[$key]
        $driftSource = [regex]::Replace($originalSource, $case[0], $case[1])
        if ($driftSource -ceq $originalSource) { throw "Drift fixture unchanged: $key" }
        # A comment documenting the old number must not mask a changed declaration.
        if ($key -eq 'ReleaseNum') { $driftSource = '// ReleaseNum = "' + $first.installerVersion + '"' + [Environment]::NewLine + $driftSource }
        [IO.File]::WriteAllText($source, $driftSource, $utf8)
        Reject-Build "local-$key" $case[2]
    }
} finally {
    [IO.File]::WriteAllText($source, $originalSource, $utf8)
}
$driftCacheAfter = @(Get-ChildItem -LiteralPath (Join-Path $work 'dist/installer-runtime') -Directory | Select-Object -ExpandProperty Name)
if (@(Compare-Object $driftCacheBefore $driftCacheAfter).Count) { $failures.Add('Version or identity drift populated the local cache') }
# R5: use a disposable multi-script public checkout with no upstream.
$fixture = Join-Path $work 'source-fixture'
New-Item -ItemType Directory -Path $fixture | Out-Null
foreach ($folder in @('tools','installer','patch','patch_gdc')) {
    Copy-Item -LiteralPath (Join-Path $work $folder) -Destination (Join-Path $fixture $folder) -Recurse
}
$patchDir = Join-Path $fixture 'patches/modules/multiplayer'
New-Item -ItemType Directory -Path $patchDir -Force | Out-Null
$delta = Join-Path $patchDir 'network_manager.gd.patch'
[IO.File]::WriteAllText($delta, 'synthetic patch', $utf8)
[IO.File]::WriteAllText((Join-Path $fixture 'tools/build.ps1'), '# fixture', $utf8)
[IO.File]::WriteAllLines((Join-Path $fixture '.gitignore'), [string[]]@('/dist/','/patch/','/patch_gdc/'), $utf8)
# Two entries catch PowerShell 5.1 treating a JSON array as one pipeline item.
$record = $first.sources[0]
$second = [ordered]@{path='patch/modules/multiplayer/second.gd';sha256=$record.sha256;bytecodeSha256=$record.bytecodeSha256}
Copy-Item -LiteralPath (Join-Path $fixture $record.path) -Destination (Join-Path $fixture $second.path)
Copy-Item -LiteralPath (Join-Path $fixture 'patch_gdc/network_manager.gdc') -Destination (Join-Path $fixture 'patch_gdc/second.gdc')
Copy-Item -LiteralPath $delta -Destination (Join-Path $patchDir 'second.gd.patch')
$indexRows = foreach ($file in @($record, $second)) {
    [ordered]@{path=$file.path;sha256=$file.sha256;patchSha256=(Get-FileHash -LiteralPath $delta).Hash}
}
[IO.File]::WriteAllText((Join-Path $fixture 'patches/SOURCES.json'), (ConvertTo-Json -InputObject $indexRows), $utf8)
[IO.File]::WriteAllText((Join-Path $fixture 'patch_gdc/compiled-sources.json'), (ConvertTo-Json -InputObject @($record,$second)), $utf8)
git -C $fixture init -q
if ($LASTEXITCODE) { throw 'Cannot create temporary source fixture' }
git -C $fixture -c core.autocrlf=false add -- .gitignore installer tools patches
if ($LASTEXITCODE) { throw 'Cannot stage source fixture' }
git -C $fixture -c user.name=Fixture -c user.email=fixture@example.invalid commit -qm 'Synthetic test fixture'
if ($LASTEXITCODE) { throw 'Cannot prepare source fixture' }
$sha = git -C $fixture rev-parse HEAD
$pack = Join-Path $fixture 'tools/build_installer.ps1'
$review = Join-Path $fixture 'tools/test_installer_distribution.ps1'
$verifiedDir = Join-Path $fixture 'dist/verified'
$devDir = Join-Path $fixture 'dist/dev'
& $pack -Out $devDir
$dev = Get-Content -LiteralPath (Join-Path $devDir 'BUILDINFO.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if ($dev.sourceState -ne 'clean' -or $dev.sourceCommit -ne 'unverified' -or $dev.sourceVerified) { throw 'Unverified local build claimed a source revision' }
& $pack -Out $verifiedDir -ExpectedSourceCommit $sha
& $review -Directory $verifiedDir -ExpectedSourceCommit $sha
Expect-Rejection 'mismatched-commit' 'Expected source commit mismatch' { & $review -Directory $verifiedDir -ExpectedSourceCommit $sentinel }
Expect-Rejection 'omitted-commit' 'Expected source commit mismatch' { & $review -Directory $verifiedDir }
$gdc = Join-Path $fixture 'patch_gdc/network_manager.gdc'
$original = [IO.File]::ReadAllBytes($gdc)
try {
    [IO.File]::AppendAllText($gdc, 'different', $utf8)
    Expect-Rejection 'mismatched-bytecode' 'compiled input differs' { & $review -Directory $verifiedDir -ExpectedSourceCommit $sha }
} finally { [IO.File]::WriteAllBytes($gdc, $original) }
[IO.File]::AppendAllText($delta, 'uncommitted change', $utf8)
Expect-Rejection 'dirty-source' 'clean checkout' { & $review -Directory $verifiedDir -ExpectedSourceCommit $sha }
$dirty = Join-Path $fixture 'dist/dirty'
& $pack -Out $dirty
$dirtyInfo = Get-Content -LiteralPath (Join-Path $dirty 'BUILDINFO.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if ($dirtyInfo.sourceCommit -ne 'dirty' -or $dirtyInfo.sourceState -ne 'dirty' -or $dirtyInfo.sourceVerified) { throw 'Dirty inputs were labeled with HEAD' }
Write-Host 'PASS R5 source commit, local bytecode, clean checkout and dirty labeling'

if ($failures.Count) { throw ($failures -join [Environment]::NewLine) }
Write-Host 'PASS F7 and F9: runtime identities, signed mode, plain checksum manifests and distribution metadata'

New-Item -ItemType Directory -Path (Join-Path $work 'foreign') | Out-Null
[IO.File]::WriteAllText((Join-Path $work 'foreign/overtime_launcher.exe'), 'unrelated file', $utf8)
$refused = $false
try { Build 'foreign' } catch { $refused = $true }
if (-not $refused -or [IO.File]::ReadAllText((Join-Path $work 'foreign/overtime_launcher.exe')) -ne 'unrelated file') { throw 'Foreign output was overwritten' }

# Race on an isolated copy only. A large, valid source comment makes it easy to
# mutate AFTER the immutable snapshot exists and before compilation completes.
$source = Join-Path $work 'installer/Installer.cs'
$code = [IO.File]::ReadAllText($source)
$raceCode = $code + "`n/*" + ((('x' * 4096) + "`n") * 4096) + "*/`n"
[IO.File]::WriteAllText($source, $raceCode, $utf8)
$cacheBefore = @(Get-ChildItem -LiteralPath (Join-Path $work 'dist/installer-runtime') -Directory | Select-Object -ExpandProperty Name)
$out = Join-Path $work 'race'
$stdout = Join-Path $work 'race.stdout.txt'; $stderr = Join-Path $work 'race.stderr.txt'
$shell = (Get-Process -Id $PID).Path
$p = Start-Process -FilePath $shell -ArgumentList @('-NoProfile','-File',('"'+$builder+'"'),'-Out',('"'+$out+'"')) -WindowStyle Hidden -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
$null = $p.Handle
$changed = $false
$timer = [Diagnostics.Stopwatch]::StartNew()
while (-not $p.HasExited -and $timer.ElapsedMilliseconds -lt 15000) {
    $snapshot = @(Get-ChildItem -Path (Join-Path $out '.build-*/inputs/Installer.cs') -ErrorAction SilentlyContinue)
    if ($snapshot.Count -and $snapshot[0].Length -eq $utf8.GetByteCount($raceCode)) {
        [IO.File]::WriteAllText($source, $code + "`n// changed while compiling`n", $utf8)
        $changed = $true
        break
    }
    Start-Sleep -Milliseconds 10
}
if (-not $p.WaitForExit(30000)) { $p.Kill(); throw 'Build race fixture timed out' }
if (-not $changed -or $p.ExitCode -eq 0 -or -not (Select-String -LiteralPath $stderr -Pattern 'Build metadata changed' -Quiet)) { Get-Content -LiteralPath $stderr -Encoding UTF8; throw 'Source race did not abort before publishing' }
$cacheAfter = @(Get-ChildItem -LiteralPath (Join-Path $work 'dist/installer-runtime') -Directory | Select-Object -ExpandProperty Name)
if (@(Compare-Object $cacheBefore $cacheAfter).Count -or (Test-Path -LiteralPath (Join-Path $out 'BUILDINFO.json'))) { throw 'Aborted build published a cache entry or candidate' }

[IO.File]::WriteAllText($source, $code, $utf8)
Build 'restored'
if ((Info 'restored').artifacts[0].sha256 -ne $first.artifacts[0].sha256) { throw 'Source race poisoned the previous runtime' }
Write-Host "PASS build cache ($($first.compilerMode)): deterministic rebuild, identical reuse, flag invalidation, -RuntimeDir/-RequireSigned, foreign protection, source-race abort"
Write-Host "Build test artifacts: $work"
