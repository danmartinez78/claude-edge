# Starts the Claude Edge dashboard server (if needed) and opens it as a frameless app window
# on the Xeneon Edge (the 2560x720 / 720x2560 display). Falls back to a normal window elsewhere.
#   -Startup     also register the "Claude Edge" background task that keeps the server running (run-edge.ps1);
#                asks for admin rights once
#   -NoBrowser   only start the server
#   -Restart     restart the running server, e.g. after changing server.js or the config
#   -RegisterTaskFor <user>  used by -Startup for its elevated step; registers the task and exits
param([switch]$Startup, [switch]$NoBrowser, [switch]$Restart, [string]$RegisterTaskFor)

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$taskName = 'Claude Edge'

if ($RegisterTaskFor) {
  # S4U is Task Scheduler's "run whether user is logged on or not": no window and no stored password.
  # An interactive task gets a console window (Windows Terminal ignores -WindowStyle Hidden), and
  # closing that window kills the server.
  $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $action = New-ScheduledTaskAction -Execute $ps `
    -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$(Join-Path $here 'run-edge.ps1')`""
  # At boot, plus every 5 minutes: IgnoreNew makes the repeat do nothing unless the task has stopped.
  $boot = New-ScheduledTaskTrigger -AtStartup
  $repeat = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5)
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
    -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
  $principal = New-ScheduledTaskPrincipal -UserId $RegisterTaskFor -LogonType S4U -RunLevel Limited
  # Stop what's running now, so the new task starts the current code.
  Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
  $server = Join-Path $here 'server.js'
  Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { "$($_.CommandLine)".Contains($server) } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
  Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $boot, $repeat -Settings $settings -Principal $principal -Force | Out-Null
  exit 0
}

$node = (Get-Command node -ErrorAction Stop).Source

# Creates the config (port + token) on first run.
& $node -e "require(process.argv[1]).loadConfig()" (Join-Path $here 'config.js')
$cfg = Get-Content (Join-Path $env:USERPROFILE '.claude-edge\config.json') -Raw | ConvertFrom-Json
$base = "http://127.0.0.1:$($cfg.port)"

function Test-Server { try { (Invoke-WebRequest "$base/health" -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200 } catch { $false } }

if ($Startup) {
  # Registering a background task needs admin rights, so only that step runs elevated (one UAC prompt).
  $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $p = Start-Process $ps -Verb RunAs -Wait -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass',
    '-File', "`"$($MyInvocation.MyCommand.Path)`"", '-RegisterTaskFor', "`"$env:USERDOMAIN\$env:USERNAME`""
  if ($p.ExitCode -ne 0) { throw "Could not register the '$taskName' task (exit code $($p.ExitCode))." }
  $lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'Claude Edge.lnk'
  if (Test-Path $lnk) { Remove-Item $lnk; Write-Host "Removed the old login shortcut: $lnk" }
  Write-Host "Registered the '$taskName' background task."
}

if ($Restart -and (Test-Server)) {
  Invoke-RestMethod "$base/api/restart" -Method Post -Headers @{ Authorization = "Bearer $($cfg.token)" } | Out-Null
  for ($i = 0; $i -lt 40 -and (Test-Server); $i++) { Start-Sleep -Milliseconds 100 }
}

if (-not (Test-Server)) {
  $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
  if ($task) {
    if ($task.State -ne 'Running') { Start-ScheduledTask -TaskName $taskName }
    $log = Join-Path $env:USERPROFILE '.claude-edge\server.log'
  } else {
    $log = Join-Path $env:USERPROFILE '.claude-edge\server.log'
    Start-Process -FilePath $node -ArgumentList "`"$(Join-Path $here 'server.js')`"" -WindowStyle Hidden `
      -RedirectStandardOutput $log -RedirectStandardError "$log.err"
  }
  for ($i = 0; $i -lt 40 -and -not (Test-Server); $i++) { Start-Sleep -Milliseconds 250 }
  if (-not (Test-Server)) { throw "Dashboard server did not start; see $log" }
}
if ($NoBrowser) { return }

Add-Type -AssemblyName System.Windows.Forms
$edge = [System.Windows.Forms.Screen]::AllScreens | Where-Object {
  ($_.Bounds.Width -eq 2560 -and $_.Bounds.Height -eq 720) -or ($_.Bounds.Width -eq 720 -and $_.Bounds.Height -eq 2560)
} | Select-Object -First 1

$browser = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
  "$env:ProgramFiles\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $browser) { throw 'Microsoft Edge or Chrome not found.' }

# A separate profile so the window flags apply even when the browser is already open.
$profileDir = Join-Path $env:LOCALAPPDATA 'claude-edge\browser'
$bargs = @("--app=$base/#t=$($cfg.token)", "--user-data-dir=`"$profileDir`"", '--no-first-run', '--disable-pinch', '--overscroll-history-navigation=0')
if ($edge) {
  $b = $edge.Bounds
  $bargs += "--window-position=$($b.X),$($b.Y)", "--window-size=$($b.Width),$($b.Height)", '--start-fullscreen'
} else {
  Write-Host 'Xeneon Edge (2560x720) not detected; opening a regular window.'
  $bargs += '--window-size=1600,520'
}
Start-Process -FilePath $browser -ArgumentList $bargs
