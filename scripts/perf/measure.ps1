param([string]$Exe, [int]$Seconds = 15)
# Starts the app, waits, and reports memory. Run it on a real machine after signing in for
# meaningful numbers (the CI run only measures the idle start screen).
$p = Start-Process -FilePath $Exe -PassThru
Start-Sleep -Seconds $Seconds
$p.Refresh()
$ws = [math]::Round($p.WorkingSet64 / 1MB, 1)
$pm = [math]::Round($p.PrivateMemorySize64 / 1MB, 1)
"Idle after ${Seconds}s: working set $ws MB, private $pm MB, threads $($p.Threads.Count)"
Stop-Process -Id $p.Id -Force
