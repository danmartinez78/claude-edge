# Keeps the Claude Edge server running: starts it, and starts it again whenever it exits.
# Run at boot, with no window, by the "Claude Edge" scheduled task (see start-edge.ps1 -Startup), not by hand.
# Output goes to ~/.claude-edge/server.log with timestamps, appended so the cause of a stop survives.

$ErrorActionPreference = 'Continue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$dir = Join-Path $env:USERPROFILE '.claude-edge'
$log = Join-Path $dir 'server.log'
New-Item -ItemType Directory -Force $dir | Out-Null

function Write-Log($line) { Add-Content -Path $log -Value "$(Get-Date -Format s) $line" -Encoding utf8 }

# Keep the log to about 1 MB.
if ((Test-Path $log) -and (Get-Item $log).Length -gt 1MB) {
  Get-Content $log -Tail 2000 | Set-Content "$log.tmp" -Encoding utf8
  Move-Item -Force "$log.tmp" $log
}

# Wait for node and the server files. At boot, OneDrive may not be serving its files yet.
$server = Join-Path $here 'server.js'
for ($i = 0; ; $i++) {
  $node = (Get-Command node -ErrorAction SilentlyContinue).Source
  $ready = $node -and (Test-Path $server) -and $(try { [IO.File]::ReadAllBytes($server).Length -gt 0 } catch { $false })
  if ($ready) { break }
  if ($i % 12 -eq 0) { Write-Log 'waiting for node and server.js to be readable' }
  Start-Sleep -Seconds 5
}

& $node -e "require(process.argv[1]).loadConfig()" (Join-Path $here 'config.js')
$port = (Get-Content (Join-Path $dir 'config.json') -Raw | ConvertFrom-Json).port
function Test-Server { try { (Invoke-WebRequest "http://127.0.0.1:$port/health" -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200 } catch { $false } }

Write-Log "supervisor started (pid $PID)"
while ($true) {
  if (Test-Server) { Start-Sleep -Seconds 30; continue }  # already running, e.g. started by hand
  Write-Log 'starting server'
  & $node $server 2>&1 | ForEach-Object { Write-Log "$_" }
  $wait = if ($LASTEXITCODE -eq 0) { 2 } else { 10 }  # 0: a requested restart
  Write-Log "server exited with code $LASTEXITCODE; restarting in $wait s"
  Start-Sleep -Seconds $wait
}
