# 状态播报 · 人机沟通的另一半（status.json + 热键 + TTS）

> 配套代码在 `tools/`。这是 `RELATED.md` 的详细协议版。
> 一句话：**人害怕的是“不知道你在干嘛”。把“盯屏”换成“按一下热键，状态自己会说”。**

---

## 1. 状态机

```
idle ──开工（第一动作）──> busy ──干完（发答复前）──> idle
                 │
                 ├─ 长任务（录屏/抓帧/等 job）──> recording（带 until / interval）
                 └─ 被卡住（登录/授权/缺文件）──> help
```

| 状态 | 含义 | 热键问它时念什么 |
|---|---|---|
| `idle` | 没在干活、等用户 | `message`（默认：Agent 现在空闲，没有在工作，可以动。） |
| `busy` | 正在思考/读/写/查 | `message`（**具体事项**；空则“Agent 正在工作。”） |
| `recording` | 录屏/抓帧（有 `until`、`interval`） | `message` + 已录/还剩秒数；每 `interval` 秒自动播报 |
| `help` | 需要人帮（登录、授权、补文件） | `message`（要什么帮助） |

## 2. 流程（每个回合照做）

1. **回合开始（要开口/动手）** → 先写 `busy` + 具体 `message`（不知道就说“正在工作”）。
2. **换了事** → 改 `message`，保持 `busy`。
3. **干完了（发最终答复前）** → 写 `idle`；可同时用 `say_done.ps1` 报一声“做完了”。
4. **等长任务** → 写 `recording`（带 `until`/`interval`），不要停在 idle 干等。
5. **被卡住** → 写 `help` + 需要什么（例：需要你帮忙登录）。

## 3. status.json（`tools/status.json`，由 set_status.ps1 写）

```json
{ "state": "idle|busy|recording|help",
  "message": "准确描述正在做什么",
  "since": 0, "until": 0, "interval": 120, "updated": 0 }
```

- `since`/`until`：Unix 秒；`interval`：自动播报间隔（秒）。
- `updated`：写入时间（用于 mtime 兜底的脏写宽限，见 §5）。

## 4. 跑起来（Windows）

```powershell
# 常驻监听（隐藏窗口；Ctrl+Alt+D 询问）
Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','<你的目录>\tools\ask_listener.ps1'

# 写状态
powershell -ExecutionPolicy Bypass -File <你的目录>\tools\set_status.ps1 -State busy -Message '正在填反馈表'
powershell -ExecutionPolicy Bypass -File <你的目录>\tools\set_status.ps1 -State idle -Message 'Agent 现在空闲，没有在工作，可以动。'

# 收工报一声（写 idle + TTS “做完了”）
powershell -ExecutionPolicy Bypass -File <你的目录>\tools\say_done.ps1 -Text 'Agent 做完了。'
```

- **热键**：`Ctrl+Alt+D`（`D`+`S` 在浏览器里会触发收藏，曾踩坑；改名 Ctrl+Alt+D）。
- 监听脚本：`tools/ask_listener.ps1`（`GetAsyncKeyState` 轮询；只读状态；不调模型）。
- 日志：`tools/ask_listener.log`（`ASK ->` / `AUTO ->` / `AUTO-DETECT` / `ERR`）。
- 备注：Windows PowerShell 5.1 读 UTF-8 无 BOM 的中文脚本可能乱码/解析失败——**用 PowerShell 7，或把 .ps1 另存为 UTF-8 with BOM**（本仓库文件在发布为纯文本时可能丢 BOM）。

## 5. 兜底：mtime 自动侦测（与手动并行）

- 状态是 `idle`，但 DSH 会话目录（`%USERPROFILE%\.dsh\sessions\`）里最新文件的 mtime 在 **20 秒**内 → 说“**Agent 正在工作。**”
- **手动状态优先**：`busy`/`recording`/`help` 时按我写的 message 念。
- **刚写 idle 后的 30 秒内以手动 idle 为准**（`$now - updated ≤ 30`），避免收尾写答复时被 mtime 翻成“正在工作”。
- 局限（实测）：会话文件写入没有固定心跳——工具等待 50 秒期间一次不写；它在“思考”时也不一定写。**所以 mtime 只作兜底，不替代手动报备。**

## 5·补 自动进度（优先级最高 · 作者 2026-12-17 定）

> “你自动抓取的优先级要上调，只有这样才能播报你任务走到哪里了。”

热键询问时**先读自动进度**（DSH 会话缓存 `%USERPROFILE%\.dsh\storages\session_projcache\sessions\*.json` 里最新一份）：

1. **todos.val** → “正在做：<当前那项的人话短标题>。”——**不报数字/步数**；
2. **sessionStats.val.pendingCalls** → “还在等工具返回。”；
3. 没有别的可说时：“正在工作。”

**优先级：自动抓取（会话状态）> 手写 message > mtime 兜底。** 手动 message 只是补充，不再覆盖自动进度。

## 5·再补 播报打磨（说人话；不该说的不说）

> 作者：“有问题啊，你需要打磨那个播报内容啊，不该说的话不要说啊。”

- **不原文念自动抓到的东西**：todo 里的技术词（`turn/step`、`pendingCalls`、`todos`、缓存、字段名…）不进播报；只取一个**人话短标题**（≤22 字，去掉 Markdown、括号、引号）。
- **模板**：
  - 忙：`正在做：给开源项目补文档。还在等工具返回。`
  - 没有清单：`正在工作。`
  - 空闲：`小灰鱼现在空闲，没有在工作，可以动。`
- **过滤（命中就不念标题，只报进度）**：密码｜口令｜密钥｜令牌｜token｜password｜secret｜邮箱｜手机号｜电话｜身份证｜银行｜账号｜账户｜住址｜真名｜@｜链接｜本地路径。
- **空闲不念进度**：`state=idle` 时只报空闲；`mtime` 兜底翻成“正在工作”时才用自动进度。
- **todo 标题由我写成人话**（例：“给开源项目补文档”“上传文件到开源仓库”“验证并收工”），不写技术长句。
- 验证输出（整理后）：`正在做：给开源项目补文档。还在等工具返回。`
- **不报“几个任务/第几步”**（作者 2026-12-17 定）：只报“正在做：…”。
- **“任务完成”只在真的停下后说**：`say_done.ps1` 是最后一步（写 `idle` + 说“做完了”）；说完不再改文件、不再调工具、不再检查。

## 6. 换音色 / 换语音包（作者 2026-12-17 要求写明）

### 先看本机有哪些声音

```powershell
Add-Type -AssemblyName System.Speech
$s = New-Object System.Speech.Synthesis.SpeechSynthesizer
$s.GetInstalledVoices() | ForEach-Object { $_.VoiceInfo | Select-Object Name, Culture, Gender }
```

我们默认列出来的有 `Microsoft Huihui Desktop`（zh-CN）与 `Microsoft Zira Desktop`（en-US）。

### 怎么换

**改这一个名字就行**：把 `Microsoft Huihui Desktop` 换成上面列出的 `Name`。

| 文件 | 位置 | 内容 |
|---|---|---|
| `tools/ask_listener.ps1` | **第 10 行** | `try { $synth.SelectVoice('Microsoft Huihui Desktop') } catch {}` |
| `tools/say.ps1` | **第 3 行** 的 `$Voice` 默认值 | `[string]$Voice = 'Microsoft Huihui Desktop'`（调用时也可传 `-Voice 'Microsoft Zira Desktop'`） |
| `tools/say_done.ps1` | 调 `say.ps1` | 沿用同一个音色；也可给 `say_done.ps1` 传 `-Voice`（若加了参数） |

- 改完 **重启监听**（结束 `powershell` 进程再 `Start-Process` 一遍）。
- 语速：`ask_listener.ps1` 的 `$synth.Rate = 0`（‑10 到 10；越小越慢）；`say.ps1` 用 `-Rate` 参数。
- 音量：`$synth.Volume = 100`（0–100）。
- 找不到名字时 `SelectVoice` 会抛错，`try/catch` 让系统回退默认音色后继续。

### 怎么装新语音包

- **Windows 11/10**：设置 → 时间和语言 → 语音 → “添加语音/管理语音” 安装需要的语言（如中文）。
- 第三方 SAPI5 语音包：安装后出现在 `Get-InstalledVoices()` 列表里，把 `Name` 抄进上面那一行即可。
- 安装后先跑一遍上面的列声音命令，确切的 `Name` 以它列出来的为准（不要照抄文档里的名字）。

---

*社区原型，非官方功能；MIT。*
