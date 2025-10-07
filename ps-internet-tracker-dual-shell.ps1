<# 
  internet-monitor-dual-shell.ps1
  Interactive shell for a dual-target internet monitor.
  Commands: start, stop, status, watch, help, quit
  powershell -File "C:\Users\bullh\Documents\Internet Trackers\ps-internet-tracker-dual-shell.ps1"
#>

# --- Version ---
$Global:AppVersion = "Internet Monitor Shell v0.2"

# --- Config (edit these if you like) ---
$Global:MonitorDir   = "C:\Users\$env:USERNAME\Documents\Internet Trackers\Logs"
$Global:IntervalSec  = 10
$Global:TargetGoogle = "8.8.8.8"     # Google
$Global:TargetCloud  = "1.1.1.1"     # Cloudflare

# --- Analyzer config ---
# Path to your Python executable. If you use the launcher, set to "py".
$Global:PythonExe    = "python"   # or "py"
# Path to your analyzer script file:
$Global:AnalyzerPath = "C:\Users\bullh\Documents\Internet Trackers\analyze_logs.py"
# Where to drop CSVs/PNGs:
$Global:ReportsDir   = (Join-Path $Global:MonitorDir "reports")

New-Item -ItemType Directory -Force -Path $Global:MonitorDir | Out-Null

function Get-LogPath([datetime]$dt) {
  Join-Path $Global:MonitorDir ("internet_" + $dt.ToString("yyyy-MM-dd") + ".jsonl")
}

function Get-TodaysLogPath {
  Get-LogPath (Get-Date)
}

function Start-Monitor {
  if ($script:MonitorJob -and ($script:MonitorJob.State -in "Running","NotStarted")) {
    Write-Host "Monitor is already running (Job Id: $($script:MonitorJob.Id))." -ForegroundColor Yellow
    return
  }

  $interval = [int]$Global:IntervalSec
  $dir      = [string]$Global:MonitorDir
  $g        = [string]$Global:TargetGoogle
  $c        = [string]$Global:TargetCloud

  $script:MonitorJob = Start-Job -Name "InternetMonitorDual" -ScriptBlock {
    param($dir,$interval,$g,$c)

    function Get-LogPath([datetime]$dt) {
      Join-Path $dir ("internet_" + $dt.ToString("yyyy-MM-dd") + ".jsonl")
    }

  function Test-One {
    param([Parameter(Mandatory=$true)][string]$Ip)

    $ok = $false; $rtt = $null; $err = $null

    try {
      # Try native Test-Connection first (no explicit timeout in PS5)
      $reply = Test-Connection -ComputerName $Ip -Count 1 -ErrorAction Stop
      $first = $reply | Select-Object -First 1
      $rtt = $first.ResponseTime
      if ($rtt -ne $null) { $rtt = [int]$rtt }
      $ok = $true
    } catch {
      # Fallback to ping.exe with a 2000ms timeout
      $ping = & ping.exe -n 1 -w 2000 $Ip 2>$null
      if ($LASTEXITCODE -eq 0) {
        $ok = $true
        # Try to parse "time=12ms" (locale-dependent but common on EN installs)
        $match = ($ping | Select-String -Pattern 'time[=<]\s*(\d+)\s*ms' -AllMatches)
        if ($match.Matches.Count -gt 0) {
          $rtt = [int]$match.Matches[0].Groups[1].Value
        }
      } else {
        $err = "Ping timeout or unreachable"
      }
    }

  [pscustomobject]@{ ip=$Ip; ok=$ok; rtt_ms=$rtt; error=$err }
}

    while ($true) {
      $now = Get-Date
      $logFile = Get-LogPath $now
      $gRes = Test-One -Ip $g
      $cRes = Test-One -Ip $c
      $overall = if ($gRes.ok -and $cRes.ok) { "OK" } elseif ($gRes.ok -or $cRes.ok) { "PARTIAL" } else { "FAIL" }

      $record = [pscustomobject]@{
        ts_iso  = $now.ToString("o")
        host    = $env:COMPUTERNAME
        status  = $overall
        targets = @{ g = $gRes; c = $cRes }
      }

      ($record | ConvertTo-Json -Compress -Depth 5) | Add-Content -Path $logFile
      Start-Sleep -Seconds $interval
    }
  } -ArgumentList $dir,$interval,$g,$c

  $todayLog = Get-LogPath (Get-Date)

  Write-Host "Monitor started." -ForegroundColor Green
  Write-Host ("Writing to: {0}" -f $todayLog)
  Write-Host ("Interval : {0}s" -f $Global:IntervalSec)
}

function Stop-Monitor {
  if (-not $script:MonitorJob) {
    Write-Host "No monitor job found." -ForegroundColor Yellow
    return
  }
  if ($script:MonitorJob.State -eq 'Running') {
    Stop-Job -Job $script:MonitorJob | Out-Null
  }
  Receive-Job -Job $script:MonitorJob -Keep | Out-Null
  Remove-Job -Job $script:MonitorJob -Force | Out-Null
  $script:MonitorJob = $null
  Write-Host "Monitor stopped." -ForegroundColor Green
}

function Get-MonitorStatus {
  # Job status
  if ($script:MonitorJob) {
    Write-Host ("Job: {0}  State: {1}" -f $script:MonitorJob.Id, $script:MonitorJob.State)
  } else {
    Write-Host "Job: (none)"
  }

  # Latest sample
  $log = Get-TodaysLogPath
  if (-not (Test-Path $log)) {
    Write-Host "No log yet for today: $log" -ForegroundColor Yellow
    return
  }

  $last = Get-Content $log -Tail 1
  if (-not $last) {
    Write-Host "Log exists but is empty."
    return
  }
  try {
    $obj = $last | ConvertFrom-Json
    $ts  = $obj.ts_iso
    $st  = $obj.status
    $gOk = $obj.targets.g.ok
    $cOk = $obj.targets.c.ok
    $grt = $obj.targets.g.rtt_ms
    $crt = $obj.targets.c.rtt_ms

    $badge = switch ($st) {
      'OK'      { '`e[32mOK`e[0m' }
      'PARTIAL' { '`e[33mPARTIAL`e[0m' }
      'FAIL'    { '`e[31mFAIL`e[0m' }
      default   { $st }
    }

    Write-Host ""
    Write-Host "Last sample @ $ts  |  Overall: $badge" -NoNewline
    Write-Host ""
    Write-Host ("  Google (8.8.8.8): {0}  rtt={1} ms" -f $(if ($gOk) {'OK'} else {'FAIL'}), $(if ($null -eq $grt) {'—'} else {$grt}))
    Write-Host ("  Cloudfl (1.1.1.1): {0}  rtt={1} ms" -f $(if ($cOk) {'OK'} else {'FAIL'}), $(if ($null -eq $crt) {'—'} else {$crt}))
    Write-Host ""
  } catch {
    Write-Host "Could not parse last log line." -ForegroundColor Yellow
  }
}

function Watch-Status {
  $log = Get-TodaysLogPath
  if (-not (Test-Path $log)) {
    Write-Host "No log yet for today: $log" -ForegroundColor Yellow
    return
  }
  Write-Host "Watching $log (Ctrl+C to stop)..."
  # Live tail of the log; shows new samples as they arrive
  Get-Content -Path $log -Wait -Tail 10
}

function Show-Help {
  @"
Commands:
  start      Start the internet monitor (background job)
  stop       Stop the monitor
  status     Show job state and latest sample (overall + per-target)
  watch      Tail today's log live (Ctrl+C to exit)
  analyze    Run the Python analyzer on the logs
  reports    Open the reports folder in Explorer
  help       Show this help
  quit       Exit the shell

Current config:
  Log Dir     : $Global:MonitorDir
  Interval    : $Global:IntervalSec s
  Google DNS  : $Global:TargetGoogle
  Cloudflare  : $Global:TargetCloud
"@ | Write-Host
}

function Test-CommandExists {
  param([string]$Name)
  try { $null -ne (Get-Command $Name -ErrorAction Stop) } catch { $false }
}

function Invoke-Analyzer {
  if (-not (Test-Path $Global:AnalyzerPath)) {
    Write-Host "Analyzer not found at: $Global:AnalyzerPath" -ForegroundColor Yellow
    return
  }
  if (-not (Test-Path $Global:MonitorDir)) {
    Write-Host "Log directory not found: $Global:MonitorDir" -ForegroundColor Yellow
    return
  }
  if (-not (Test-CommandExists $Global:PythonExe)) {
    Write-Host "Python command '$Global:PythonExe' not found in PATH." -ForegroundColor Red
    Write-Host "Tip: set \$Global:PythonExe = 'py' or the full path to python.exe"
    return
  }

  New-Item -ItemType Directory -Force -Path $Global:ReportsDir | Out-Null

  $args = @(
    $Global:AnalyzerPath,
    "--log-dir", $Global:MonitorDir,
    "--interval-sec", [string]$Global:IntervalSec,
    "--out-dir", $Global:ReportsDir
  )

  Write-Host "Running analyzer..." -ForegroundColor Cyan
  Write-Host ("`n{0} {1}`n" -f $Global:PythonExe, ($args -join ' '))

  # Run and stream output to this console
  & $Global:PythonExe @args 2>&1 | ForEach-Object { Write-Host $_ }

  if (Test-Path $Global:ReportsDir) {
    Write-Host "`nReports written to: $Global:ReportsDir" -ForegroundColor Green
  }
}

function Open-Reports {
  if (Test-Path $Global:ReportsDir) {
    Start-Process explorer.exe $Global:ReportsDir
  } else {
    Write-Host "No reports folder yet at: $Global:ReportsDir" -ForegroundColor Yellow
  }
}

# --- Simple REPL ---
Write-Host $Global:AppVersion -ForegroundColor Cyan
Write-Host "Type 'help' for commands."
while ($true) {
  $cmd = Read-Host -Prompt "monitor>"
  switch ($cmd.ToLower()) {
    'start'  { Start-Monitor }
    'stop'   { Stop-Monitor }
    'status' { Get-MonitorStatus }
    'watch'  { Watch-Status }
    'tail'   { Watch-Status }
    'analyze'{ Invoke-Analyzer}
    'reports'{ Open-Reports }
    'help'   { Show-Help }
    'quit'   { break }
    default  { if ($cmd.Trim()) { Write-Host "Unknown command '$cmd'. Type 'help'." -ForegroundColor Yellow } }
  }
}
