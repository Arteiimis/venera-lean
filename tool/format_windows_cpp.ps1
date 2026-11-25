#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Formats the hand-written C++ of the Windows runner with windows/.clang-format.

.DESCRIPTION
    Only C/C++ files tracked by git under windows/ are touched. windows/flutter/
    holds generated code (ephemeral/, generated_plugin_registrant.*), is
    gitignored, and is rewritten by Flutter on every build, so the git file list
    keeps it out by construction. Never widen the selection to a recursive
    directory scan: that also rewrites the generated copies.

    windows/.clang-format is a byte copy of the machine-wide style at
    D:/clangformat/.clang-format and uses keys that need clang-format >= 23.

.PARAMETER Check
    Report files that would change and exit 1 instead of rewriting them.

.EXAMPLE
    pwsh tool/format_windows_cpp.ps1
    pwsh tool/format_windows_cpp.ps1 -Check
#>
[CmdletBinding()]
param(
    [switch]$Check
)

$ErrorActionPreference = 'Stop'

$repoRoot = (& git -C $PSScriptRoot rev-parse --show-toplevel)
if ($LASTEXITCODE -ne 0) {
    throw "tool/format_windows_cpp.ps1 must live inside the venera-next git work tree"
}

$clangFormat = (Get-Command clang-format -ErrorAction SilentlyContinue).Source
if (-not $clangFormat) {
    throw "clang-format not found on PATH; windows/.clang-format needs LLVM 23 or newer"
}

$versionOutput = ((& $clangFormat --version) -join ' ')
if ($versionOutput -notmatch 'clang-format version (\d+)\.') {
    throw "cannot parse the clang-format version from: $versionOutput"
}
$major = [int]$Matches[1]
if ($major -lt 23) {
    throw "clang-format $major is too old for windows/.clang-format (WrapNamespaceBodyWithEmptyLines, BreakBeforeCloseBracketIf, PenaltyBreakOpenParenthesis need 23+); install LLVM 23 or newer"
}

$files = @(& git -C $repoRoot ls-files -- 'windows/*.c' 'windows/*.cc' 'windows/*.cpp' 'windows/*.h' 'windows/*.hpp')
if ($LASTEXITCODE -ne 0) {
    throw "git ls-files failed with exit code $LASTEXITCODE"
}

function ConvertTo-Lf {
    param([string]$Text)
    ($Text -replace "`r`n", "`n").TrimEnd("`n")
}

$stale = @()
foreach ($relative in $files) {
    $path = Join-Path $repoRoot $relative
    if ($Check) {
        $current = ConvertTo-Lf (Get-Content -LiteralPath $path -Raw)
        $formatted = ConvertTo-Lf (((& $clangFormat --style=file $path) -join "`n"))
        if ($LASTEXITCODE -ne 0) {
            throw "clang-format failed on $relative (exit code $LASTEXITCODE)"
        }
        if ($current -ne $formatted) {
            $stale += $relative
        }
        continue
    }

    & $clangFormat -i --style=file $path
    if ($LASTEXITCODE -ne 0) {
        throw "clang-format failed on $relative (exit code $LASTEXITCODE)"
    }
}

if ($Check) {
    if ($stale.Count -gt 0) {
        Write-Host "would reformat (run pwsh tool/format_windows_cpp.ps1):"
        $stale | ForEach-Object { Write-Host "  $_" }
        exit 1
    }
    Write-Host "$($files.Count) windows/ C/C++ files already formatted"
    exit 0
}

Write-Host "formatted $($files.Count) windows/ C/C++ files with $(Split-Path $clangFormat -Leaf) $($versionOutput.Trim())"
