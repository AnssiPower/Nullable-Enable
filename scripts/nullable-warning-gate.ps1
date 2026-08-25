[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("Capture", "Compare")]
    [string]$Mode,

    [Parameter(Mandatory = $true)]
    [string]$BaselinePath,

    [string[]]$Targets = @("Expert.sln"),

    [string]$TargetsFile,

    # Checkout to build. Defaults to the WebCore/ clone next to this tooling;
    # pass an agent worktree path when validating a slice branch.
    [string]$RepoRoot,

    [switch]$NoRestore
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Tooling lives in the project root; the WebCore checkout under migration is in WebCore/.
$repoRoot = if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    (Resolve-Path (Join-Path $PSScriptRoot "..\WebCore")).Path
}
else {
    (Resolve-Path $RepoRoot).Path
}
$baselineFullPath = if ([System.IO.Path]::IsPathRooted($BaselinePath)) {
    $BaselinePath
}
else {
    Join-Path $repoRoot $BaselinePath
}
if (-not [string]::IsNullOrWhiteSpace($TargetsFile)) {
    $targetsFullPath = if ([System.IO.Path]::IsPathRooted($TargetsFile)) {
        $TargetsFile
    }
    else {
        Join-Path $repoRoot $TargetsFile
    }
    if (-not (Test-Path -LiteralPath $targetsFullPath -PathType Leaf)) {
        throw "Targets file not found: $targetsFullPath"
    }
    $Targets = @(
        Get-Content -LiteralPath $targetsFullPath |
            ForEach-Object { $_.Trim() } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    )
    if ($Targets.Count -eq 0) {
        throw "Targets file is empty: $targetsFullPath"
    }
}

function Get-RelativePath {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return ""
    }

    try {
        return [System.IO.Path]::GetRelativePath($repoRoot, $Path).Replace("\", "/")
    }
    catch {
        return $Path.Replace("\", "/")
    }
}

function Get-GitValue {
    param([string[]]$Arguments)

    $value = & git -C $repoRoot @Arguments 2>$null
    if ($LASTEXITCODE -ne 0) {
        return "unknown"
    }

    return ($value | Select-Object -First 1).Trim()
}

function Get-CompilerDiagnostics {
    param(
        [string]$Target,
        [string[]]$Output
    )

    $withLocation = [regex]'^(?<path>.+?)\((?<line>\d+),(?<column>\d+)\):\s+(?<severity>warning|error)\s+(?<code>CS\d{4}):\s+(?<message>.*?)\s+\[(?<project>.+?)\]\s*$'
    $withoutLocation = [regex]'^(?<path>.+?)\s*:\s*(?<severity>warning|error)\s+(?<code>CS\d{4}):\s+(?<message>.*?)\s+\[(?<project>.+?)\]\s*$'

    foreach ($line in $Output) {
        $match = $withLocation.Match($line)
        if (-not $match.Success) {
            $match = $withoutLocation.Match($line)
        }
        if (-not $match.Success) {
            continue
        }

        $path = Get-RelativePath $match.Groups["path"].Value.Trim()
        $project = Get-RelativePath $match.Groups["project"].Value.Trim()
        $lineNumber = $match.Groups["line"].Value
        $columnNumber = $match.Groups["column"].Value
        $code = $match.Groups["code"].Value
        $severity = $match.Groups["severity"].Value.ToLowerInvariant()
        $message = $match.Groups["message"].Value.Trim()
        $key = "$Target|$project|$path|$lineNumber|$columnNumber|$severity|$code|$message"

        [pscustomobject]@{
            Key = $key
            Target = $Target
            Path = $path
            Project = $project
            Line = $lineNumber
            Column = $columnNumber
            Severity = $severity
            Code = $code
            Message = $message
        }
    }
}

function Invoke-CheckedBuild {
    param([string]$Target)

    $arguments = @(
        "build",
        $Target,
        "--no-incremental",
        "-v:minimal",
        "-clp:NoSummary"
    )
    if ($NoRestore) {
        $arguments += "--no-restore"
    }

    Write-Host "Building $Target"
    $output = @(& dotnet @arguments 2>&1 | ForEach-Object { $_.ToString() })
    $exitCode = $LASTEXITCODE

    if ($exitCode -ne 0) {
        $output | Select-Object -Last 80 | ForEach-Object { Write-Host $_ }
        throw "dotnet build failed for $Target with exit code $exitCode"
    }

    return @(Get-CompilerDiagnostics -Target $Target -Output $output)
}

function ConvertTo-CountMap {
    param([object[]]$Diagnostics)

    $map = @{}
    foreach ($group in ($Diagnostics | Group-Object Key)) {
        $sample = $group.Group | Select-Object -First 1
        $map[$group.Name] = [pscustomobject]@{
            Count = $group.Count
            Diagnostic = $sample
        }
    }
    return $map
}

Push-Location $repoRoot
try {
    if ($Mode -eq "Capture") {
        $dirty = @(& git status --porcelain --untracked-files=no)
        if ($LASTEXITCODE -ne 0) {
            throw "git status failed"
        }
        if ($dirty.Count -gt 0) {
            throw "Baseline capture requires a clean tracked worktree"
        }
    }

    $diagnostics = @()
    foreach ($target in $Targets) {
        $diagnostics += Invoke-CheckedBuild -Target $target
    }

    $countMap = ConvertTo-CountMap -Diagnostics $diagnostics
    $entries = @(
        $countMap.GetEnumerator() |
            Sort-Object Name |
            ForEach-Object {
                [pscustomobject]@{
                    key = $_.Key
                    count = $_.Value.Count
                    target = $_.Value.Diagnostic.Target
                    path = $_.Value.Diagnostic.Path
                    project = $_.Value.Diagnostic.Project
                    line = $_.Value.Diagnostic.Line
                    column = $_.Value.Diagnostic.Column
                    severity = $_.Value.Diagnostic.Severity
                    code = $_.Value.Diagnostic.Code
                    message = $_.Value.Diagnostic.Message
                }
            }
    )

    if ($Mode -eq "Capture") {
        $parent = Split-Path -Parent $baselineFullPath
        if (-not [string]::IsNullOrWhiteSpace($parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }

        $payload = [ordered]@{
            schemaVersion = 1
            sourceCommit = Get-GitValue -Arguments @("rev-parse", "HEAD")
            capturedUtc = [DateTime]::UtcNow.ToString("o")
            targets = @($Targets)
            diagnostics = $entries
        }
        $payload | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $baselineFullPath -Encoding utf8
        Write-Host "Captured $($entries.Count) compiler diagnostic signatures in $baselineFullPath"
        exit 0
    }

    if (-not (Test-Path -LiteralPath $baselineFullPath)) {
        throw "Baseline not found: $baselineFullPath"
    }

    $baseline = Get-Content -LiteralPath $baselineFullPath -Raw | ConvertFrom-Json
    $expectedTargets = @($baseline.targets)
    if (Compare-Object -ReferenceObject $expectedTargets -DifferenceObject @($Targets)) {
        throw "Build targets differ from baseline. Expected: $($expectedTargets -join ', ')"
    }

    $baselineMap = @{}
    foreach ($entry in @($baseline.diagnostics)) {
        $baselineMap[$entry.key] = [int]$entry.count
    }

    $newDiagnostics = @()
    foreach ($entry in $entries) {
        $baselineCount = if ($baselineMap.ContainsKey($entry.key)) { $baselineMap[$entry.key] } else { 0 }
        if ([int]$entry.count -gt $baselineCount) {
            $newDiagnostics += $entry
        }
    }

    if ($newDiagnostics.Count -gt 0) {
        Write-Host "New compiler diagnostics detected:" -ForegroundColor Red
        foreach ($entry in $newDiagnostics) {
            Write-Host "  $($entry.code) $($entry.path): $($entry.message)" -ForegroundColor Red
        }
        exit 1
    }

    Write-Host "Compiler diagnostic gate passed. No new C# warnings or errors."
}
finally {
    Pop-Location
}
