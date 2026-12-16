param(
  [Parameter(Mandatory=$true)][string]$Text,
  [string]$Voice = 'Microsoft Huihui Desktop',
  [int]$Rate = 0
)
# 本地 TTS 说一句。换音色：改 -Voice 参数，或改本文件的 $Voice 默认值（见 docs/STATUS.md「换音色」）。
Add-Type -AssemblyName System.Speech
$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
try { $synth.SelectVoice($Voice) } catch { Write-Host "Voice '$Voice' not installed; using system default." }
$synth.Rate = $Rate
$synth.Volume = 100
$synth.Speak($Text)
$synth.Dispose()
