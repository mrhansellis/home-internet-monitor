# internet-monitor.ps1
$logFile = "C:\Users\$env:USERNAME\Documents\Internet Trackers\internet_log.txt"

while ($true) {
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    if (Test-Connection -ComputerName 8.8.8.8 -Count 1 -Quiet) {
        Add-Content -Path $logFile -Value "$timestamp - OK"
    } else {
        Add-Content -Path $logFile -Value "$timestamp - FAIL"
    }
    Start-Sleep -Seconds 30   # check every 30 seconds
}