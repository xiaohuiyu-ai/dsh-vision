param([string]$Text = 'Agent 做完了。')
# 收工：先把状态写回 idle，再用本地 TTS 报一声“做完了”。
& (Join-Path $PSScriptRoot 'set_status.ps1') -State idle -Message 'Agent 现在空闲，没有在工作，可以动。'
& (Join-Path $PSScriptRoot 'say.ps1') -Text $Text
