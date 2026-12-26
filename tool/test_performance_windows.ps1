# Windows frame-time baseline for the reader shell.
#
# Builds a profile-mode Windows runner from integration_test/performance_frames_runner.dart,
# runs it directly (flutter drive cannot attach to a Windows profile build reliably),
# and collects the WIN_PERF samples it writes to windows-frames.jsonl. The runner
# is a plain runApp entrypoint because testWidgets cannot run outside flutter test.
# The test terminates with a WIN_PERF_DONE sentinel carrying the emitted case count;
# the script waits for that sentinel (or the process exit) instead of assuming a
# fixed number of samples. Run metadata is written to metadata.json next to the
# samples.
#
# Compare two runs (for example before and after a Flutter upgrade) by diffing the
# JSONL files; do not assert absolute thresholds in CI.
#
# The measured cases build generated pixels and widget trees only: the test never
# calls App.init(), so no user data, settings or network are touched. A window is
# shown while the measurement runs and is closed by this script.
#
# PERF_OUT travels in the process environment rather than --dart-define so
# repeated samples on the same build reuse the AOT snapshot.
#
# Usage:
#   pwsh tool/test_performance_windows.ps1 [-Fvm <path-to-fvm>] [-TimeoutSeconds 180] [-Runs 1] [-Jobs <n>]
param(
    [string]$Fvm = 'fvm',
    [int]$TimeoutSeconds = 180,
    [int]$Runs = 1,
    [int]$Jobs = [Math]::Min(8, [Environment]::ProcessorCount)
)

$ErrorActionPreference = 'Stop'
if ($Runs -lt 1) {
    throw 'Runs must be at least 1.'
}
if ($Jobs -lt 1) {
    throw 'Jobs must be at least 1.'
}

$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

if (-not (Get-Command $Fvm -ErrorAction SilentlyContinue)) {
    throw "fvm not found on PATH. Install fvm or pass -Fvm <path>."
}

$pinned = (Get-Content (Join-Path $root '.fvmrc') -Raw | ConvertFrom-Json).flutter
if (-not $pinned) {
    throw '.fvmrc does not pin a Flutter version.'
}
$listText = & $Fvm list 2>&1 | Out-String
if ($listText -notmatch [regex]::Escape($pinned)) {
    throw "Flutter $pinned is not installed for fvm. Run: fvm install $pinned"
}

$target = 'integration_test/performance_frames_runner.dart'
if (-not (Test-Path (Join-Path $root $target))) {
    throw "Missing $target"
}

function Get-DoneCount([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    try {
        return @(Get-Content -LiteralPath $Path | Where-Object { $_ -match '^WIN_PERF_DONE ' }).Count
    }
    catch {
        return 0
    }
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$runDir = Join-Path $root ".dart_tool/performance-audit/win-run.$stamp"
New-Item -ItemType Directory -Force $runDir | Out-Null
$metadataPath = Join-Path $runDir 'metadata.json'
$jsonlPath = Join-Path $runDir 'windows-frames.jsonl'
$buildLog = Join-Path $runDir 'build.log'
$startedAt = [DateTimeOffset]::UtcNow

$commit = ''
$commitDirty = $false
$gitCommit = & git rev-parse HEAD 2>$null
if ($LASTEXITCODE -eq 0 -and $gitCommit) {
    $commit = ($gitCommit | Out-String).Trim()
    $status = & git status --porcelain 2>$null
    $commitDirty = [bool]($status | Where-Object { $_ })
}

$flutterInfo = $null
try {
    $versionText = (& $Fvm flutter --version --machine 2>$null | Out-String).Trim()
    $flutterInfo = $versionText | ConvertFrom-Json -ErrorAction Stop
}
catch {
    $flutterInfo = $null
}
$flutterVersion = if ($flutterInfo -and $flutterInfo.frameworkVersion) {
    [string]$flutterInfo.frameworkVersion
}
else {
    $pinned
}

$machine = [ordered]@{
    os = [System.Environment]::OSVersion.VersionString
    host = $env:COMPUTERNAME
    processor = $env:PROCESSOR_IDENTIFIER
    logical_processors = [System.Environment]::ProcessorCount
}
try {
    $gpu = Get-CimInstance Win32_VideoController -ErrorAction Stop |
        Select-Object -First 1 -ExpandProperty Name
    if ($gpu) { $machine.gpu = [string]$gpu }
}
catch {
    # GPU details are optional metadata.
}
try {
    $computer = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
    if ($computer.TotalPhysicalMemory) {
        $machine.memory_gb = [math]::Round($computer.TotalPhysicalMemory / 1GB, 1)
    }
}
catch {
    # Memory details are optional metadata.
}

$metadata = [ordered]@{
    started_at = $startedAt.ToString('o')
    commit = $commit
    commit_dirty = $commitDirty
    flutter_version = $flutterVersion
    flutter_pinned = $pinned
    flutter_revision = $(if ($flutterInfo) { [string]$flutterInfo.frameworkRevision } else { $null })
    dart_version = $(if ($flutterInfo) { [string]$flutterInfo.dartSdkVersion } else { $null })
    target = $target
    target_abi = 'windows-x64'
    reused_build = $false
    runs = $Runs
    timeout_seconds = $TimeoutSeconds
    cmake_build_parallel_level = $(if ([string]::IsNullOrEmpty($env:CMAKE_BUILD_PARALLEL_LEVEL)) { "$Jobs" } else { $env:CMAKE_BUILD_PARALLEL_LEVEL })
    pub_cache = $(if ($env:PUB_CACHE) { $env:PUB_CACHE } elseif ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Pub\Cache' } else { Join-Path $HOME '.pub-cache' })
    java_home = $env:JAVA_HOME
    java_version = $(if (Get-Command java -ErrorAction SilentlyContinue) { try { (& java -version 2>&1 | Select-Object -First 1 | Out-String).Trim() } catch { $null } } else { $null })
    cache_before_build = [ordered]@{
        hooks_runner = (Test-Path (Join-Path $root '.dart_tool/hooks_runner'))
        rhttp_build = (Test-Path (Join-Path $root 'build/windows/x64/plugins/rhttp/cargokit_build'))
        windows_build = (Test-Path (Join-Path $root 'build/windows'))
    }
    machine = $machine
}
$metadata | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $metadataPath -Encoding utf8

Write-Host "Flutter: $pinned ($flutterVersion)"
if ($commit) { Write-Host "Commit: $commit$(if ($commitDirty) { ' (dirty)' })" }
Write-Host "Artifacts: $runDir"

if (Test-Path $jsonlPath) { Remove-Item -Force $jsonlPath }

$completed = $false
try {
$running = Get-Process -Name 'venera-lean' -ErrorAction SilentlyContinue
if ($running) {
    throw 'Venera Lean is already running. Close every venera-lean.exe window before measuring: the Windows runner treats an existing window with the same title as a second instance and exits before the tests start.'
}

$previousParallel = $env:CMAKE_BUILD_PARALLEL_LEVEL
$previousPerfOut = $env:PERF_OUT
try {
    if ([string]::IsNullOrEmpty($env:CMAKE_BUILD_PARALLEL_LEVEL)) {
        $env:CMAKE_BUILD_PARALLEL_LEVEL = "$Jobs"
    }

    $dartDefines = @(
        "--dart-define=PERF_COMMIT=$commit",
        "--dart-define=PERF_FLUTTER=$flutterVersion",
        "--dart-define=PERF_DEVICE=$($env:COMPUTERNAME)"
    )
    & $Fvm flutter build windows --profile --target $target @dartDefines --no-pub 2>&1 |
        Tee-Object -FilePath $buildLog | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build windows --profile failed. See $buildLog"
    }

    $exe = Join-Path $root 'build/windows/x64/runner/Profile/venera-lean.exe'
    if (-not (Test-Path $exe)) {
        throw "Missing $exe"
    }

    $previousRun = $env:PERF_RUN
    try {
        $env:PERF_OUT = $jsonlPath
        for ($run = 1; $run -le $Runs; $run++) {
            Write-Host "Running the profile build (run $run/$Runs)..."
            $env:PERF_RUN = "$run"
            $finished = $false
            $process = Start-Process -FilePath $exe -PassThru
            try {
                $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
                while ((Get-Date) -lt $deadline) {
                    if ((Get-DoneCount $jsonlPath) -ge $run) {
                        $finished = $true
                        break
                    }
                    if ($process.HasExited) { break }
                    Start-Sleep -Milliseconds 250
                }
                if (-not $finished -and (Get-DoneCount $jsonlPath) -ge $run) {
                    $finished = $true
                }
            }
            finally {
                if (-not $process.HasExited) {
                    if (-not $process.WaitForExit(1000)) {
                        $process.Kill()
                        $process.WaitForExit(5000) | Out-Null
                    }
                }
            }
            if (-not $finished) {
                throw "Run $run did not emit WIN_PERF_DONE before exiting or timing out. See $runDir"
            }
        }
    }
    finally {
        if ($null -eq $previousRun) {
            Remove-Item Env:PERF_RUN -ErrorAction SilentlyContinue
        }
        else {
            $env:PERF_RUN = $previousRun
        }
    }
}
finally {
    if ($null -eq $previousParallel) {
        Remove-Item Env:CMAKE_BUILD_PARALLEL_LEVEL -ErrorAction SilentlyContinue
    }
    else {
        $env:CMAKE_BUILD_PARALLEL_LEVEL = $previousParallel
    }
    if ($null -eq $previousPerfOut) {
        Remove-Item Env:PERF_OUT -ErrorAction SilentlyContinue
    }
    else {
        $env:PERF_OUT = $previousPerfOut
    }
}

$lines = if (Test-Path $jsonlPath) { @(Get-Content -LiteralPath $jsonlPath) } else { @() }
$samples = @(
    $lines | Where-Object { $_ -match '^WIN_PERF (.*)$' } |
        ForEach-Object { $_.Substring(9) }
)
$doneLines = @(
    $lines | Where-Object { $_ -match '^WIN_PERF_DONE (.*)$' } |
        ForEach-Object { $_.Substring(14) }
)

Write-Host ''
if ($doneLines.Count -lt $Runs) {
    throw "Expected $Runs WIN_PERF_DONE sentinel line(s), got $($doneLines.Count). See $runDir"
}
$expectedSamples = 0
foreach ($doneLine in $doneLines) {
    try {
        $done = $doneLine | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Unparseable WIN_PERF_DONE line: $doneLine"
    }
    if (-not $done.ok) {
        $detail = if ($done.error) { " $($done.error)" } else { '' }
        throw "The test reported an incomplete case set.$detail See $runDir"
    }
    $expectedSamples += [int]$done.cases
}
if ($samples.Count -lt 1) {
    throw "No WIN_PERF samples collected. See $runDir"
}
if ($expectedSamples -gt 0 -and $samples.Count -ne $expectedSamples) {
    throw "WIN_PERF_DONE reported $expectedSamples samples but $($samples.Count) were collected. See $runDir"
}

Write-Host "Samples: $jsonlPath ($($samples.Count))"
foreach ($sample in $samples) {
    Write-Host "  $sample"
}
$completed = $true
}
finally {
    $endedAt = [DateTimeOffset]::UtcNow
    $metadata['ended_at'] = $endedAt.ToString('o')
    $metadata['duration_seconds'] = [math]::Round(($endedAt - $startedAt).TotalSeconds, 3)
    $metadata['exit_status'] = $(if ($completed) { 0 } else { 1 })
    $metadata | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $metadataPath -Encoding utf8
}
