<# 
  internet-monitor-dual-shell.ps1
  Interactive dual-target internet monitor (PS 5.1 compatible).

  Commands: start, stop, status, watch, analyze, reports, help, quit
  - start   : runs monitor in a background job (logs JSONL every $IntervalSec)
  - status  : runs a live probe NOW (does NOT write to log)
  - watch   : tail today's log (Ctrl+C to exit)
  - analyze : runs the Python analyzer with the right args
  - reports : opens the reports folder in Explorer
#>

# ----------------- CONFIG -----------------
$Global:AppVersion    = "Internet Monitor Shell v0.5"

# Monitor settings
$Global:MonitorDir    = "C:\Users\$env:USERNAME\Documents\Internet Trackers"
$Global:LogSubDir     = (Join-Path $Global:MonitorDir "Logs")
$Global:IntervalSec   = 10
$Global:TargetGoogle  = "8.8.8.8"
$Global:TargetCloud   = "1.1.1.1"

# Analyzer settings
$Global:PythonExe     = "python"  # or "py" or full path to python.exe
$Global:AnalyzerPath  = "C:\Users\$env:USERNAME\Documents\Internet Trackers\analyze_logs.py"
$Global:ReportsDir    = (Join-Path $Global:MonitorDir "reports")

# Ensure log dir exists
New-Item -ItemType Directory -Force -Path $Global:LogSubDir   | Out-Null
New-Item -ItemType Directory -Force -Path $Global:ReportsDir | Out-Null

# ----------------- CORE (PROBE & LOG) -----------------

function Test-OneCore {
  param([Parameter(Mandatory=$true)][string]$Ip)
  $ok = $false; $rtt = $null; $err = $null
  try {
    # PS5: no -TimeoutSeconds
    $reply = Test-Connection -ComputerName $Ip -Count 1 -ErrorAction Stop
    $first = $reply | Select-Object -First 1
    $rtt = $first.ResponseTime
    if ($rtt -ne $null) { $rtt = [int]$rtt }
    $ok = $true
  } catch {
    # Fallback: ping.exe with 2s timeout
    $ping = & ping.exe -n 1 -w 2000 $Ip 2>$null
    if ($LASTEXITCODE -eq 0) {
      $ok = $true
      $m = ($ping | Select-String -Pattern 'time[=<]\s*(\d+)\s*ms' -AllMatches)
      if ($m.Matches.Count -gt 0) { $rtt = [int]$m.Matches[0].Groups[1].Value }
    } else {
      $err = "Ping timeout or unreachable"
    }
  }
  [pscustomobject]@{ ip=$Ip; ok=$ok; rtt_ms=$rtt; error=$err }
}

function Probe-Both {
  param(
    [Parameter(Mandatory=$true)][string]$GoogleIp,
    [Parameter(Mandatory=$true)][string]$CloudflareIp
  )
  $g = Test-OneCore -Ip $GoogleIp
  $c = Test-OneCore -Ip $CloudflareIp
  $overall = if ($g.ok -and $c.ok) { 'OK' } elseif ($g.ok -or $c.ok) { 'PARTIAL' } else { 'FAIL' }
  [pscustomobject]@{
    ts_iso  = (Get-Date).ToString('o')
    host    = $env:COMPUTERNAME
    status  = $overall
    targets = @{ g = $g; c = $c }
  }
}

function Get-LogPath([datetime]$dt) {
  Join-Path $Global:LogSubDir ("internet_" + $dt.ToString("yyyy-MM-dd") + ".jsonl")
}

function Write-RecordJsonl {
  param([Parameter(Mandatory=$true)]$Record)
  $logFile = Get-LogPath (Get-Date)
  try {
    ($Record | ConvertTo-Json -Compress -Depth 6) | Add-Content -Path $logFile -ErrorAction Stop
  } catch {
    Write-Host "Write failed: $logFile`n$($_.Exception.Message)" -ForegroundColor Red
  }
}

function Monitor-Tick {
  param([switch]$NoLog)
  $rec = Probe-Both -GoogleIp $Global:TargetGoogle -CloudflareIp $Global:TargetCloud
  if (-not $NoLog) { Write-RecordJsonl -Record $rec }
  return $rec
}

# ----------------- BACKGROUND JOB CONTROL -----------------

function Start-Monitor {
  if ($script:MonitorJob -and ($script:MonitorJob.State -in "Running","NotStarted")) {
    Write-Host "Monitor is already running." -ForegroundColor Yellow
    return
  }

  $dir      = [string]$Global:MonitorDir
  $logdir   = [string]$Global:LogSubDir
  $interval = [int]$Global:IntervalSec
  $g        = [string]$Global:TargetGoogle
  $c        = [string]$Global:TargetCloud

  # function bodies (unchanged)
  $fn_TestOne     = ${function:Test-OneCore}.ToString()
  $fn_ProbeBoth   = ${function:Probe-Both}.ToString()
  $fn_GetLogPath  = ${function:Get-LogPath}.ToString()
  $fn_WriteJsonl  = ${function:Write-RecordJsonl}.ToString()
  $fn_Tick        = ${function:Monitor-Tick}.ToString()

  $script:MonitorJob = Start-Job -Name "InternetMonitorDual" -ScriptBlock {
    param($dir,$logdir,$interval,$g,$c,$fn_TestOne,$fn_ProbeBoth,$fn_GetLogPath,$fn_WriteJsonl,$fn_Tick)

    # Rehydrate globals
    $Global:MonitorDir   = $dir
    $Global:LogSubDir    = $logdir
    $Global:TargetGoogle = $g
    $Global:TargetCloud  = $c

    # Ensure the log directory exists in the job runspace
    New-Item -ItemType Directory -Force -Path $Global:LogSubDir | Out-Null

    # Rehydrate functions
    Set-Item -Path function:Test-OneCore       -Value $fn_TestOne
    Set-Item -Path function:Probe-Both         -Value $fn_ProbeBoth
    Set-Item -Path function:Get-LogPath        -Value $fn_GetLogPath
    Set-Item -Path function:Write-RecordJsonl  -Value $fn_WriteJsonl
    Set-Item -Path function:Monitor-Tick       -Value $fn_Tick

    while ($true) {
      Monitor-Tick      # logs by default
      Start-Sleep -Seconds $interval
    }
  } -ArgumentList $dir,$logdir,$interval,$g,$c,$fn_TestOne,$fn_ProbeBoth,$fn_GetLogPath,$fn_WriteJsonl,$fn_Tick


  # Minimal, useful start message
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

# ----------------- STATUS / WATCH -----------------

function Get-MonitorStatus {
  if ($script:MonitorJob) { Write-Host ("Job state: {0}" -f $script:MonitorJob.State) }
  else { Write-Host "Job state: (not started)" }

  $rec = Monitor-Tick -NoLog  # live probe, no write
  $overall = $rec.status
  switch ($overall) { 'OK'{$color='Green'} 'PARTIAL'{$color='Yellow'} 'FAIL'{$color='Red'} default{$color='White'} }

  $nowStr = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
  Write-Host ("Now @ {0}  |  Overall: " -f $nowStr) -NoNewline
  Write-Host $overall -ForegroundColor $color

  $g = $rec.targets.g; $c = $rec.targets.c
  $em = [string][char]0x2014
  $grt = if ($null -eq $g.rtt_ms) { $em } else { [string]$g.rtt_ms }
  $crt = if ($null -eq $c.rtt_ms) { $em } else { [string]$c.rtt_ms }

  $gErr = if ($g.error) { " ($($g.error))" } else { "" }
  $cErr = if ($c.error) { " ($($c.error))" } else { "" }

  Write-Host ("  Google (8.8.8.8): {0}  rtt={1} ms{2}" -f ($(if ($g.ok) {'OK'} else {'FAIL'}), $grt, $gErr))
  Write-Host ("  Cloudfl (1.1.1.1): {0}  rtt={1} ms{2}" -f ($(if ($c.ok) {'OK'} else {'FAIL'}), $crt, $cErr))
  Write-Host ""
}

function Watch-Status {
  $log = Get-LogPath (Get-Date)
  if (-not (Test-Path $log)) {
    Write-Host "No log yet for today: $log" -ForegroundColor Yellow
    return
  }
  Write-Host "Watching $log (Ctrl+C to stop)..."
  Get-Content -Path $log -Wait -Tail 10
}

function Show-TodaySummary {
  $log = Get-LogPath (Get-Date)
  if (-not (Test-Path $log)) {
    Write-Host "No log yet for today: $log" -ForegroundColor Yellow
    return
  }

  # Load today's JSONL into objects
  $lines = Get-Content $log
  $objs = $lines | ForEach-Object { $_ | ConvertFrom-Json }

  if (-not $objs -or $objs.Count -eq 0) {
    Write-Host "No records found in today's log." -ForegroundColor Yellow
    return
  }

  # Overall counts
  $statusCounts = $objs | Group-Object status | Sort-Object Name
  Write-Host "`n=== Today's Outage Summary ==="
  foreach ($g in $statusCounts) {
    "{0,-8}: {1}" -f $g.Name, $g.Count | Write-Host
  }

  # --- Approximate downtime calculation ---
  # Approach: For each sample, attribute up to one sample interval of time to its status.
  # This is conservative and avoids over-counting during long gaps.
  $interval = [double]$Global:IntervalSec
  $failSec = 0.0
  $partialSec = 0.0

  # Sort by timestamp just in case
  $ordered = $objs | Sort-Object { [datetime]$_.ts_iso }

  for ($i = 0; $i -lt $ordered.Count; $i++) {
    $cur = [datetime]$ordered[$i].ts_iso
    $next = if ($i -lt $ordered.Count - 1) { [datetime]$ordered[$i+1].ts_iso } else { $cur.AddSeconds($interval) }

    # elapsed between consecutive samples (or interval for last)
    $delta = ($next - $cur).TotalSeconds
    if ($delta -le 0) { $delta = $interval }

    # Cap to one interval to avoid inflating during long gaps
    $delta = [math]::Min($delta, $interval)

    switch ($ordered[$i].status) {
      'FAIL'    { $failSec    += $delta }
      'PARTIAL' { $partialSec += $delta }
    }
  }

  $failMin    = [math]::Round($failSec / 60.0, 1)
  $partialMin = [math]::Round($partialSec / 60.0, 1)

  Write-Host ""
  Write-Host ("Approx downtime (FULL / FAIL): {0} min" -f $failMin)
  Write-Host ("Approx degraded time (PARTIAL): {0} min" -f $partialMin)

  # --- (Optional) Detailed breakdown as you had it; keeping N/A behavior unchanged ---
  $details = @()
  foreach ($o in $objs) {
    if ($o.targets -is [hashtable]) {
      $gok = $false; $cok = $false
      if ($o.targets.g) { $gok = [bool]$o.targets.g.ok }
      if ($o.targets.c) { $cok = [bool]$o.targets.c.ok }
      if ($gok -and $cok)       { $details += "OK" }
      elseif (-not $gok -and $cok) { $details += "Google-only fail" }
      elseif ($gok -and -not $cok) { $details += "Cloudflare-only fail" }
      else                        { $details += "Both fail" }
    } else {
      $details += "N/A"
    }
  }

  $detailCounts = $details | Group-Object | Sort-Object Name
  Write-Host "`nDetailed breakdown:"
  foreach ($g in $detailCounts) {
    "{0,-20}: {1}" -f $g.Name, $g.Count | Write-Host
  }
  Write-Host ""
}

# ----------------- ANALYZER INTEGRATION -----------------

function Test-CommandExists {
  param([string]$Name)
  try { $null -ne (Get-Command $Name -ErrorAction Stop) } catch { $false }
}

function Invoke-Analyzer {
  if (-not (Test-Path $Global:AnalyzerPath)) {
    Write-Host "Analyzer not found at: $Global:AnalyzerPath" -ForegroundColor Yellow
    return
  }
  if (-not (Test-Path $Global:LogSubDir)) {
    Write-Host "Log directory not found: $Global:LogSubDir" -ForegroundColor Yellow
    return
  }
  if (-not (Test-CommandExists $Global:PythonExe)) {
    Write-Host "Python command '$Global:PythonExe' not found in PATH." -ForegroundColor Red
    Write-Host "Tip: set `$Global:PythonExe = 'py' or the full path to python.exe"
    return
  }

  New-Item -ItemType Directory -Force -Path $Global:ReportsDir | Out-Null

  $args = @(
    $Global:AnalyzerPath,
    "--log-dir", $Global:LogSubDir,
    "--interval-sec", [string]$Global:IntervalSec,
    "--out-dir", $Global:ReportsDir
  )

  Write-Host "Running analyzer..." -ForegroundColor Cyan
  Write-Host ("`n{0} {1}`n" -f $Global:PythonExe, ($args -join ' '))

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

# ----------------- HELP -----------------

function Show-Help {
@"
Commands:
  start      Start the internet monitor (background job)
  stop       Stop the monitor
  status     Live probe right now (does NOT write to log)
  watch      Tail today's log live (Ctrl+C to exit)
  summary    Show summary of today's activity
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

# ----------------- REPL -----------------
Write-Host $Global:AppVersion -ForegroundColor Cyan
Write-Host "Type 'help' for commands."

while ($true) {
  $cmd = Read-Host -Prompt "monitor>"
  switch ($cmd.ToLower()) {
    'start'   { Start-Monitor }
    'stop'    { Stop-Monitor }
    'status'  { Get-MonitorStatus }
    'watch'   { Watch-Status }
    'summary' { Show-TodaySummary}
    'analyze' { Invoke-Analyzer }
    'reports' { Open-Reports }
    'help'    { Show-Help }
    'quit'    { break }
    default   { if ($cmd.Trim()) { Write-Host "Unknown command '$cmd'. Type 'help'." -ForegroundColor Yellow } }
  }
}