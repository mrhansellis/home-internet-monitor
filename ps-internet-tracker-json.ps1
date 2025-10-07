# Config
$target = "8.8.8.8"              # change or add a second run with 1.1.1.1 if you like
$intervalSec = 30
$dir = "C:\Users\$env:USERNAME\Documents\Internet Trackers\Logs"  # logs here
New-Item -ItemType Directory -Force -Path $dir | Out-Null

function Get-LogPath {
  param([datetime]$dt)
  return Join-Path $dir ("internet_" + $dt.ToString("yyyy-MM-dd") + ".jsonl")
}

# Loop
while ($true) {
  $now = Get-Date
  $logFile = Get-LogPath -dt $now
  $ok = $false; $rtt = $null; $err = $null

  try {
    # Using -ErrorAction Stop so failures hit catch quickly
    $reply = Test-Connection -ComputerName $target -Count 1 -ErrorAction Stop
    # ResponseTime exists on Windows PowerShell Test-Connection results
    $rtt = [int]($reply | Select-Object -First 1 -ExpandProperty ResponseTime)
    $ok = $true
  } catch {
    $err = $_.Exception.Message
  }

  $record = [pscustomobject]@{
    ts_iso   = $now.ToString("o")  # ISO 8601, timezone-aware
    status   = if ($ok) { "OK" } else { "FAIL" }
    target   = $target
    rtt_ms   = $rtt
    error    = $err
    host     = $env:COMPUTERNAME
  }

  # Append as one compact JSON object per line
  ($record | ConvertTo-Json -Compress) | Add-Content -Path $logFile
  Start-Sleep -Seconds $intervalSec
}
