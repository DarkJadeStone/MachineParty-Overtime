param([switch]$KeepArtifacts)
$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
$taskTempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$taskTestDir = Join-Path $taskTempRoot ('overtime-payload-test-' + [Guid]::NewGuid().ToString('N'))

function Find-Csc {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (Test-Path -LiteralPath $vswhere) {
        $hit = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\Roslyn\csc.exe' 2>$null | Select-Object -First 1
        if ($hit -and (Test-Path -LiteralPath $hit)) { return [IO.Path]::GetFullPath($hit) }
    }
    foreach ($rootDir in @('C:\Program Files\Microsoft Visual Studio','C:\Program Files (x86)\Microsoft Visual Studio')) {
        if (-not (Test-Path -LiteralPath $rootDir)) { continue }
        $hit = Get-ChildItem -LiteralPath $rootDir -Recurse -Filter 'csc.exe' -File -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match '\\MSBuild\\Current\\Bin\\Roslyn\\csc\.exe$' } |
            Sort-Object FullName -Descending | Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }
    return 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
}

$compiler = Find-Csc
$refDir = 'C:\Program Files (x86)\Reference Assemblies\Microsoft\Framework\.NETFramework\v4.7.2'
$useRef472 = (Test-Path -LiteralPath (Join-Path $refDir 'mscorlib.dll')) -and ($compiler -notlike '*\v4.0.30319\*')
function Ref-Arg([string]$Dll) {
    if ($useRef472) { return "/reference:$(Join-Path $refDir $Dll)" }
    return "/reference:$Dll"
}
$iconPath = Join-Path $taskRoot 'installer\overtime.ico'
$iconArg = if (Test-Path -LiteralPath $iconPath) { @("/win32icon:$iconPath") } else { @() }

New-Item -ItemType Directory -Path $taskTestDir | Out-Null
try {
    $testExe = Join-Path $taskTestDir 'PayloadTests.exe'
    $baseArgs = @('/nologo','/target:exe','/main:PayloadTests','/codepage:65001',(Ref-Arg 'System.dll'),(Ref-Arg 'System.Core.dll'),(Ref-Arg 'System.IO.Compression.dll'),"/out:$testExe",(Join-Path $taskRoot 'installer\Installer.cs'),(Join-Path $taskRoot 'installer\tests\PayloadTests.cs'))
    if ($useRef472) { $baseArgs = @('/nostdlib+',(Ref-Arg 'mscorlib.dll')) + $baseArgs }
    & $compiler @baseArgs
    if ($LASTEXITCODE -ne 0) { throw 'Payload test compilation failed.' }
    & $testExe
    if ($LASTEXITCODE -ne 0) { throw 'Payload tests failed.' }

    $guiTestExe = Join-Path $taskTestDir 'GuiPayloadTests.exe'
    $guiArgs = @('/nologo','/target:exe','/define:GUI','/main:GuiPayloadTests','/codepage:65001',(Ref-Arg 'System.dll'),(Ref-Arg 'System.Core.dll'),(Ref-Arg 'System.IO.Compression.dll'),(Ref-Arg 'System.Windows.Forms.dll'),(Ref-Arg 'System.Drawing.dll'),"/win32manifest:$(Join-Path $taskRoot 'installer\app.manifest')") + $iconArg + @("/out:$guiTestExe",(Join-Path $taskRoot 'installer\Installer.cs'),(Join-Path $taskRoot 'installer\tests\GuiPayloadTests.cs'))
    if ($useRef472) { $guiArgs = @('/nostdlib+',(Ref-Arg 'mscorlib.dll')) + $guiArgs }
    & $compiler @guiArgs
    if ($LASTEXITCODE -ne 0) { throw 'GUI test compilation failed.' }
    # The core test leaves its last fixture payload deleted; GUI must also start without it.
    $fixturePayload = Join-Path $taskTestDir 'overtime_payload.zip'
    if (Test-Path -LiteralPath $fixturePayload) { Remove-Item -LiteralPath $fixturePayload -Force }
    & $guiTestExe
    if ($LASTEXITCODE -ne 0) { throw 'GUI payload tests failed.' }

    # CLI help text check: ensure overtime_install.exe is shown (no legacy mp8_install.exe) and --lang works in any arg order.
    $cliTestExe = Join-Path $taskTestDir 'overtime_install_help_test.exe'
    $cliArgs = @('/nologo','/target:exe','/codepage:65001',(Ref-Arg 'System.dll'),(Ref-Arg 'System.Core.dll'),(Ref-Arg 'System.IO.Compression.dll'),"/win32manifest:$(Join-Path $taskRoot 'installer\app.manifest')") + $iconArg + @("/out:$cliTestExe",(Join-Path $taskRoot 'installer\Installer.cs'))
    if ($useRef472) { $cliArgs = @('/nostdlib+',(Ref-Arg 'mscorlib.dll')) + $cliArgs }
    & $compiler @cliArgs
    if ($LASTEXITCODE -ne 0) { throw 'CLI help test compilation failed.' }
    # A native pipeline in Windows PowerShell 5.1 can decode UTF-8 as the
    # host code page. Capture the bytes before checking the localized text.
    function Test-CliHelp([string]$Name, [string]$Exe, [string[]]$Arguments, [string]$Heading) {
        $stdout = Join-Path $taskTestDir "$Name.out"
        $stderr = Join-Path $taskTestDir "$Name.err"
        $proc = Start-Process -FilePath $Exe -ArgumentList $Arguments -WindowStyle Hidden -Wait -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        $help = [Text.UTF8Encoding]::new($false, $true).GetString([IO.File]::ReadAllBytes($stdout))
        if ($proc.ExitCode -ne 0 -or ($help.Trim() -split '\r?\n', 2)[0] -cne $Heading -or
            $help -notmatch 'overtime_install\.exe --no-pause' -or $help -match 'mp8_install\.exe|\?\?') {
            throw "CLI $Name check failed (exit=$($proc.ExitCode)):`n$help`n$([IO.File]::ReadAllText($stderr))"
        }
    }
    # Keep this BOM-less script ASCII for Windows PowerShell 5.1.
    $zhHeading = -join [char[]](0x7528, 0x6CD5, 0xFF1A)
    Test-CliHelp 'help-en' $cliTestExe @('--help', '--lang', 'en') 'Usage:'
    Test-CliHelp 'help-zh' $cliTestExe @('--lang', 'zh', '--help') $zhHeading

    # F8: Run the same CLI binary with CP437 forced in an isolated process.
    $helpProbeSrc = Join-Path $taskTestDir 'HelpProbe.cs'
    $helpProbeExe = Join-Path $taskTestDir 'HelpProbe.exe'
    $helpProbeCode = @'
using System;
using System.IO;
using System.Reflection;
using System.Text;
static class HelpProbe {
    static int Main(string[] args) {
        var cli = Assembly.LoadFrom(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "overtime_install_help_test.exe"));
        var original = Console.OutputEncoding;
        try {
            Console.OutputEncoding = Encoding.GetEncoding(437);
            int code = (int)cli.EntryPoint.Invoke(null, new object[] { args });
            if (Console.OutputEncoding.CodePage != 437) {
                Console.Error.WriteLine("CLI left the caller's output code page changed.");
                return 3;
            }
            return code;
        } finally { Console.Out.Flush(); Console.OutputEncoding = original; }
    }
}
'@
    [IO.File]::WriteAllText($helpProbeSrc, $helpProbeCode, [Text.UTF8Encoding]::new($false))
    $probeArgs = @('/nologo','/target:exe','/codepage:65001',"/out:$helpProbeExe",$helpProbeSrc)
    if ($useRef472) { $probeArgs = @('/nostdlib+',(Ref-Arg 'mscorlib.dll')) + $probeArgs }
    & $compiler @probeArgs
    if ($LASTEXITCODE -ne 0) { throw 'HelpProbe compilation failed.' }
    Test-CliHelp 'help-cp437-zh' $helpProbeExe @('--help', '--lang', 'zh') $zhHeading
    Test-CliHelp 'help-cp437-en' $helpProbeExe @('--lang', 'en', '--help') 'Usage:'
    Write-Host 'PASS CLI usage help text (EN/ZH, CP437 UTF-8 guard, no legacy mp8_install.exe)'
} finally {
    if ($KeepArtifacts) { Write-Host "Test artifacts: $taskTestDir" }
    else {
        $taskResolved = [IO.Path]::GetFullPath($taskTestDir)
        if (-not $taskResolved.StartsWith($taskTempRoot, [StringComparison]::OrdinalIgnoreCase) -or (Split-Path -Leaf $taskResolved) -notlike 'overtime-payload-test-*') { throw 'Refusing to remove unexpected test path.' }
        Remove-Item -LiteralPath $taskResolved -Recurse -Force
    }
}
