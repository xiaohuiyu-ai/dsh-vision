param(
  [Parameter(Mandatory=$true)][ValidateSet('idle','busy','recording','help')][string]$State,
  [string]$Message = "",
  [double]$Until = 0,
  [double]$IntervalSec = 120
)
# 写 status.json（和监听脚本同目录）。
$path = Join-Path $PSScriptRoot 'status.json'
$now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()/1000.0
$since = 0.0
if ($State -eq 'recording') {
  try {
    $old = Get-Content -Path $path -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($old.state -eq 'recording' -and [double]$old.since -gt 0) { $since = [double]$old.since } else { $since = $now }
  } catch { $since = $now }
}
$j = @{ state = $State; message = $Message; since = $since; until = $Until; interval = $IntervalSec; updated = $now } | ConvertTo-Json -Compress
for ($k = 0; $k -lt 30; $k++) {
  try { [IO.File]::WriteAllText($path, $j, (New-Object System.Text.UTF8Encoding($false))); break }
  catch { Start-Sleep -Milliseconds 100 }
}
