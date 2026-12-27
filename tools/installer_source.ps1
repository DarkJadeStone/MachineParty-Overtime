# Shared by packaging and independent distribution review. Never inherit a
# parent checkout's HEAD when building an exported directory inside it.
function Get-InstallerCheckout([string]$Root) {
    $none = [pscustomobject]@{ state='unavailable'; head='' }
    if (-not (Test-Path -LiteralPath (Join-Path $Root '.git')) -or -not (Get-Command git -ErrorAction SilentlyContinue)) { return $none }
    try {
        $rootPath = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\','/')
        $top = & git -C $rootPath rev-parse --show-toplevel 2>$null
        if ($LASTEXITCODE -or !$top -or [IO.Path]::GetFullPath($top).TrimEnd('\','/') -ne $rootPath) { return $none }
        $head = & git -C $rootPath rev-parse --verify HEAD 2>$null
        if ($LASTEXITCODE -or $head -cnotmatch '\A[0-9a-f]{40}\z') { return $none }
        $changes = @(& git -C $rootPath status --porcelain --untracked-files=normal 2>$null)
        if ($LASTEXITCODE) { return $none }
        if ($changes.Count) { return [pscustomobject]@{state='dirty';head=$head} }
        return [pscustomobject]@{state='clean';head=$head}
    } catch { return $none }
}

function Assert-InstallerSource([string]$Root, [string]$Expected, [object[]]$Records, [string]$RuntimeCommit = '') {
    if ($Expected -notmatch '\A[0-9a-f]{40}\z') { throw 'An explicit full -ExpectedSourceCommit is required.' }
    $checkout = Get-InstallerCheckout $Root
    if ($checkout.state -ne 'clean' -or $checkout.head -ne $Expected) { throw 'Expected a clean checkout of the selected source commit.' }
    $required = @('patches/SOURCES.json','tools/build.ps1','tools/build_installer.ps1','tools/installer_source.ps1','installer/Installer.cs')
    $null = & git -C $Root ls-files --error-unmatch -- $required
    if ($LASTEXITCODE) { throw 'Expected tracked public build inputs.' }
    if ($RuntimeCommit) {
        if ($RuntimeCommit -notmatch '\A[0-9a-f]{40}\z') { throw 'Invalid installer source commit.' }
        # Reusing a signed binary is possible for mod-only changes.
        & git -C $Root diff --quiet $RuntimeCommit $Expected -- installer .github/workflows/build-installer.yml
        if ($LASTEXITCODE) { throw 'Installer source differs from the signed build or its revision is unavailable.' }
    }
    # Windows PowerShell 5.1 emits the parsed JSON array as a single pipeline object.
    $expectedRows = @((Get-Content -LiteralPath (Join-Path $Root 'patches/SOURCES.json') -Encoding UTF8 -Raw | ConvertFrom-Json))
    $compiled = @((Get-Content -LiteralPath (Join-Path $Root 'patch_gdc/compiled-sources.json') -Encoding UTF8 -Raw | ConvertFrom-Json))
    $trackedPatches = @(& git -C $Root ls-files -- 'patches/*.gd.patch')
    if ($LASTEXITCODE -or !$Records.Count -or $Records.Count -ne $expectedRows.Count -or
        $Records.Count -ne $compiled.Count -or $Records.Count -ne $trackedPatches.Count) { throw 'Source file count mismatch.' }
    $byPath = @{}
    $byBuild = @{}
    foreach ($r in $expectedRows) { $byPath[$r.path] = $r }
    foreach ($r in $compiled) { $byBuild[$r.path] = $r }
    foreach ($r in $Records) {
        $s = $byPath[$r.path]
        $b = $byBuild[$r.path]
        if (!$s -or !$b -or $s.path -cne $r.path -or $b.path -cne $r.path -or $r.path -cnotmatch '\Apatch/[^\\]+\.gd\z') { throw 'Unexpected source path.' }
        $p = 'patches/' + $r.path.Substring(6) + '.patch'
        $gdc = 'patch_gdc/' + [IO.Path]::GetFileNameWithoutExtension($r.path) + '.gdc'
        if ($trackedPatches -cnotcontains $p -or $s.sha256 -ne $r.sha256 -or $b.sha256 -ne $r.sha256 -or
            $b.bytecodeSha256 -ne $r.bytecodeSha256 -or
            (Get-FileHash -LiteralPath (Join-Path $Root $p) -Algorithm SHA256).Hash -ne $s.patchSha256 -or
            (Get-FileHash -LiteralPath (Join-Path $Root $r.path) -Algorithm SHA256).Hash -ne $r.sha256 -or
            (Get-FileHash -LiteralPath (Join-Path $Root $gdc) -Algorithm SHA256).Hash -ne $r.bytecodeSha256) {
            throw "Source or compiled input differs from the selected revision: $($r.path)"
        }
        $byPath.Remove($r.path)
    }
}
