# Rebuild the whole warehouse from scratch with one command:
#   drop schemas -> python loaders/run_all.py -> dbt deps -> dbt build
# Run from anywhere:  powershell -ExecutionPolicy Bypass -File scripts\rebuild_all.ps1
# Needs: docker compose with the postgres service up, the 10 files in data/raw/, .venv and .env.
#
# WARNING: drops raw, staging, dwh, seeds and snapshots. Everything in them is rebuilt from data/raw/,
# except the run history in raw.ingest_log, which starts again.
#
# Each step is timed, the first non-zero exit code stops the run, and the full output goes to
# logs/rebuild_<timestamp>.log. Keep this file ASCII: PowerShell 5.1 reads a file without BOM as ANSI.

# Continue, not Stop: in 5.1 a native program that writes to a redirected stderr (Python logging,
# psql NOTICE) would end the script under Stop. Failures are caught through the exit code instead.
$ErrorActionPreference = "Continue"
$utf8 = New-Object System.Text.UTF8Encoding $false
$OutputEncoding = $utf8
[Console]::OutputEncoding = $utf8
$env:PYTHONIOENCODING = "utf-8"

$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Push-Location $root

# Use the project's virtual environment even when it is not activated
$venv = Join-Path $root ".venv\Scripts"
if (Test-Path $venv) { $env:PATH = "$venv;$env:PATH" }

$null = New-Item -ItemType Directory -Force (Join-Path $root "logs")
$logPath = Join-Path $root ("logs\rebuild_{0}.log" -f (Get-Date -Format "yyyyMMdd_HHmmss"))
$log = New-Object System.IO.StreamWriter($logPath, $false, $utf8)
$log.AutoFlush = $true

function Write-Line([string]$text) {
    Write-Host $text
    $log.WriteLine($text)
}

$timings = New-Object System.Collections.ArrayList
$dbtSummary = ""

# Runs one step, streams its output to the console and the log, throws on a non-zero exit code
function Invoke-Step([string]$name, [scriptblock]$command) {
    Write-Line ""
    Write-Line "=== $name"
    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    $global:LASTEXITCODE = 0
    & $command 2>&1 | ForEach-Object {
        $line = "$_"
        if ($line -match "Done\. PASS=") { $script:dbtSummary = $line }
        Write-Line $line
    }
    $code = $LASTEXITCODE
    $timer.Stop()
    $null = $timings.Add(("{0,-28} {1,8:N1} s   exit {2}" -f $name, $timer.Elapsed.TotalSeconds, $code))
    if ($code -ne 0) { throw "$name failed (exit code $code)" }
}

# lock_timeout keeps a forgotten SQL client or Power BI session from blocking the drop for ever
$dropSql = "set lock_timeout = '30s'; drop schema if exists raw, staging, dwh, seeds, snapshots cascade;"
$psql = 'psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
# Source files declared in loaders/config.py but missing on disk
$checkFiles = "import sys; sys.path.insert(0, 'loaders'); from config import SOURCES, DATA_RAW_DIR as d; m = [s['file'] for s in SOURCES if not (d / s['file']).exists()]; print('missing source files:', m or 'none'); sys.exit(1 if m else 0)"

$total = [System.Diagnostics.Stopwatch]::StartNew()
$exitCode = 0
try {
    . .\scripts\load_env.ps1

    # Nothing is dropped unless it can be rebuilt
    Invoke-Step "0a. Check source files"   { python -c $checkFiles }
    Invoke-Step "0b. Check PostgreSQL"     { docker compose exec -T postgres sh -c 'pg_isready -U "$POSTGRES_USER" -d "$POSTGRES_DB"' }

    Invoke-Step "1. Drop schemas"          { $dropSql | docker compose exec -T postgres sh -c $psql }
    Invoke-Step "2. Load raw (Bronze)"     { python loaders/run_all.py }
    Set-Location (Join-Path $root "vietdist_dbt")
    Invoke-Step "3. dbt deps"              { dbt --no-use-colors deps }
    Invoke-Step "4. dbt build"             { dbt --no-use-colors build }
}
catch {
    $exitCode = 1
    Write-Line ""
    Write-Line "STOPPED: $($_.Exception.Message)"
}
finally {
    $total.Stop()
    Write-Line ""
    Write-Line "=== Summary"
    foreach ($t in $timings) { Write-Line $t }
    Write-Line ("{0,-28} {1,8:N1} s" -f "Total", $total.Elapsed.TotalSeconds)
    if ($dbtSummary) { Write-Line $dbtSummary }
    if ($exitCode -eq 0) { Write-Line "Result: OK" } else { Write-Line "Result: FAILED" }
    Write-Line "Log: $logPath"
    $log.Close()
    Pop-Location
}
exit $exitCode
