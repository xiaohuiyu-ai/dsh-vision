Add-Type -AssemblyName System.Speech
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class Hot {
  [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vKey);
}
"@
$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
try { $synth.SelectVoice('Microsoft Huihui Desktop') } catch {}
$synth.Rate = 0
$statusPath = Join-Path $PSScriptRoot 'status.json'
$logPath = Join-Path $PSScriptRoot 'ask_listener.log'
$nextRemind = 0.0
$lastState = ''
$projDir = Join-Path $env:USERPROFILE '.dsh\storages\session_projcache\sessions'
function Limit-Speak([string]$t, [int]$max = 22) {
  if (-not $t) { return '' }
  $t = $t -replace '`', '' -replace '[*#_~>]', ''
  $t = $t -replace '\[[^\]]*\]\([^)]*\)', ''
  $t = $t -replace '[（(][^)）]*[)）]', ''
  $t = $t -replace '\s+', ' '
  $t = $t.Trim(' ', '：', ':', '-', '—', '，', ',', '。')
  if ($t.Length -gt $max) { $t = $t.Substring(0, $max) }
  return $t
}
function Get-AutoText {
  try {
    $f = Get-ChildItem $projDir -Filter *.json -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $f) { return '' }
    $fs=[IO.File]::Open($f.FullName,'Open','Read','ReadWrite'); $sr=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8); $txt=$sr.ReadToEnd(); $sr.Close(); $fs.Close()
    $jj = $txt | ConvertFrom-Json
    $rows = $jj.record.rows
    $parts = @()
    $bad = '(?i)(密码|口令|密钥|令牌|token|password|passwd|secret|邮箱|手机号|手机|电话|身份证|银行|账号|账户|住址|真名|@|https?://|[A-Za-z]:\\\\)'
    $td = $rows.todos.val
    if ($td -and @($td).Count -gt 0) {
      $total=@($td).Count; $done=@($td | Where-Object { $_.status -eq 'completed' }).Count
      $cur=@($td | Where-Object { $_.status -eq 'in_progress' } | Select-Object -First 1)
      if ($cur.Count -eq 0) { $cur=@($td | Where-Object { $_.status -ne 'completed' } | Select-Object -First 1) }
      $title = ''
      if ($cur.Count -gt 0) { $title = Limit-Speak ([string]$cur[0].content) 22 }
      if ($title -and ($title -notmatch $bad)) { $parts += ("正在做：{0}。" -f $title) }
      if ($done -eq 0) { $parts += ("共 {0} 步，正在第 1 步。" -f $total) } else { $parts += ("共 {0} 步，已完成 {1} 步。" -f $total, $done) }
    }
    $pc = $rows.sessionStats.val.pendingCalls
    if ($pc) { $n=@($pc.PSObject.Properties).Count; if ($n -gt 0) { $parts += '还在等工具返回。' } }
    if ($parts.Count -eq 0) { $parts += '正在工作。' }
    return ($parts -join '')
  } catch { return '' }
}
$autoBusy = $false
$autoChecked = 0.0
$sessDir = Join-Path $env:USERPROFILE '.dsh\sessions'
Add-Content -Path $logPath -Value ('BOOT ' + (Get-Date -Format 'HH:mm:ss')) -Encoding UTF8
while ($true) {
  try {
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()/1000.0
    if ($now - $autoChecked -gt 0.8) {
      $autoChecked = $now
      try {
        $latest = Get-ChildItem -Path $sessDir -Recurse -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        $wasAuto = $autoBusy
        $autoBusy = ($latest -and ((Get-Date) - $latest.LastWriteTime).TotalSeconds -lt 20)
        if ($autoBusy -ne $wasAuto) { Add-Content -Path $logPath -Value ('AUTO-DETECT busy=' + $autoBusy) -Encoding UTF8 }
      } catch {}
    }
    $j = $null
    try { $fs=[IO.File]::Open($statusPath,'Open','Read','ReadWrite'); $sr=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8); $txt=$sr.ReadToEnd(); $sr.Close(); $fs.Close(); if($txt){ $j = $txt | ConvertFrom-Json } } catch {}
    if ($j) {
      if ($env:ASK_DBG) { Add-Content -Path $logPath -Value ('DBG state=' + $j.state + ' until=' + $j.until + ' now=' + $now) -Encoding UTF8 }
      if ($j.state -ne $lastState) { $lastState = [string]$j.state; $nextRemind = 0.0 }
      if ($j.state -eq 'recording' -and [double]$j.until -gt 0) {        $left = [math]::Max(0, [double]$j.until - $now)
        $elapsed = [math]::Max(0, $now - [double]$j.since)
        $interval = [double]$j.interval; if ($interval -le 0) { $interval = 120 }
        if ($nextRemind -eq 0) { $nextRemind = $now + $interval }
        # on-demand: D+S
        $kC = ([Hot]::GetAsyncKeyState(0x11) -band 0x8000) -ne 0       # Ctrl
        $kA = ([Hot]::GetAsyncKeyState(0x12) -band 0x8000) -ne 0       # Alt
        $kD = ([Hot]::GetAsyncKeyState(0x44) -band 0x8000) -ne 0
        $kS = ([Hot]::GetAsyncKeyState(0x53) -band 0x8000) -ne 0
        if ($kC -and $kA -and $kD) {
          $d = [string]$j.message; if (-not $d) { $d = 'Agent正在工作' }; $msg = ('{0}，已录 {1} 秒，还剩 {2} 秒。请不要动鼠标和键盘。' -f $d, [math]::Round($elapsed), [math]::Round($left))
          Add-Content -Path $logPath -Value ("{0} ASK -> {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg) -Encoding UTF8
          $synth.SpeakAsyncCancelAll(); $synth.Speak($msg)
          Start-Sleep -Milliseconds 800
          continue
        }
        # 定时播报
        if ($now -ge $nextRemind) {
          $d = [string]$j.message; if (-not $d) { $d = 'Agent正在工作' }; $msg = ('{0}，已录 {1} 秒，还剩 {2} 秒。请不要动鼠标和键盘。' -f $d, [math]::Round($elapsed), [math]::Round($left))
          Add-Content -Path $logPath -Value ("{0} AUTO -> {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg) -Encoding UTF8
          $synth.SpeakAsyncCancelAll(); $synth.Speak($msg)
          $nextRemind = $now + $interval
        }
      } else {
        # idle: on-demand still works
        $kC = ([Hot]::GetAsyncKeyState(0x11) -band 0x8000) -ne 0       # Ctrl
        $kA = ([Hot]::GetAsyncKeyState(0x12) -band 0x8000) -ne 0       # Alt
        $kD = ([Hot]::GetAsyncKeyState(0x44) -band 0x8000) -ne 0
        $kS = ([Hot]::GetAsyncKeyState(0x53) -band 0x8000) -ne 0
        if ($kC -and $kA -and $kD) {
          $st = [string]$j.state
          if ($st -eq 'idle' -and -not ($autoBusy -and ($now - [double]$j.updated) -gt 30)) {
            $msg = [string]$j.message; if (-not $msg) { $msg = 'Agent现在空闲，没有在工作，可以动。' }
          } else {
            $autoTxt = Get-AutoText
            if ($autoTxt) { $msg = $autoTxt }
            elseif ([string]$j.message) { $msg = [string]$j.message }
            else { $msg = 'Agent正在工作。' }
          }
          Add-Content -Path $logPath -Value ("{0} ASK -> {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg) -Encoding UTF8
          $synth.SpeakAsyncCancelAll(); $synth.Speak($msg)
          Start-Sleep -Milliseconds 800
          continue
        }
      }
    }
  } catch { Add-Content -Path $logPath -Value ('ERR ' + $_.Exception.Message) -Encoding UTF8 }
  Start-Sleep -Milliseconds 80
}

















