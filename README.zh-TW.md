[English](README.md) | **繁體中文**

# Claude Code、Codex 與 Antigravity CLI 的 agent 設定

這個 repo 存放我為 Claude Code 自訂的 subagent 和 skill。`build.ps1` 也會產生 Codex 和 Antigravity CLI（`agy`）的版本，所以你可以把部分工作交給這些工具。

## Quick Start

在 Windows 上，一次安裝到三個工具：

```powershell
git clone https://github.com/YuMingCorn/agent_setting.git
cd agent_setting
powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -All
```

在 macOS 或 Linux 上，請自行複製檔案。以下範例安裝到 Codex：

```sh
git clone https://github.com/YuMingCorn/agent_setting.git
cd agent_setting
mkdir -p ~/.agents/skills ~/.codex/agents
cp -R portable/skills/* ~/.agents/skills/
cp portable/codex/agents/* ~/.codex/agents/
```

只想安裝到單一工具時，照下表複製資料夾：

| 工具 | 複製 | 到 |
|---|---|---|
| Claude Code | `agents/*`、`skills/*`、`tools/*` | `~/.claude/agents/`、`~/.claude/skills/`、`~/.claude/tools/` |
| Codex | `portable/skills/*`、`portable/codex/agents/*` | `~/.agents/skills/`、`~/.codex/agents/` |
| Antigravity CLI | `portable/skills/*`、`portable/antigravity/agents/*` | `~/.agents/skills/`（或 `~/.gemini/config/skills/`）、`~/.gemini/config/agents/` |

安裝後重新開啟工具。要在 Claude Code 試用，輸入 `/reframe <你的需求>`。

## 內容

| 路徑 | 內容 |
|---|---|
| `agents/` | 8 個 subagent，Claude Code 格式。**修改來源。** |
| `skills/` | 7 個 skill，Claude Code 格式。**修改來源。** |
| `tools/` | agent 呼叫的腳本，例如 `agy_run.py`。部署到 `~/.claude/tools/`。 |
| `portable/` | `build.ps1` 產生的檔案：Codex 和 Antigravity CLI 的 agent（`agy-runner` 除外），以及 [Agent Skills](https://agentskills.io/specification) 格式的 5 個 skill。不要手動修改。 |
| `build.ps1` | 從 `agents/` 和 `skills/` 產生 `portable/`。 |
| `deploy.ps1` | 把檔案複製到你的家目錄。 |
| `check.ps1` | commit 前檢查 repo。 |
| `backup.ps1` | 把直接在 `~/.claude` 做的修改複製回 repo。 |

## Agents

主 agent 依工作類型啟動合適的 subagent。Haiku agent 做機械式工作。Sonnet agent 做需要判斷的搜尋和檢查。Opus agent 負責實作。

| Agent | 模型 | 工具 | 用途 |
|---|---|---|---|
| `haiku-explore` | Haiku | Read、Grep、Glob | 有明確目標的本機搜尋，回傳 `path:line`。 |
| `sonnet-search` | Sonnet | Read、Grep、Glob | 需要判斷的本機搜尋，例如追蹤跨檔案的關係。 |
| `sonnet-web` | Sonnet | WebSearch、WebFetch | 上網查文件、API 和版本。每個結論都附網址和日期。 |
| `haiku-audit` | Haiku | Read、Grep、Glob | 用明確的清單檢查大量檔案，只回報違規。 |
| `haiku-worker` | Haiku | 全部 | 結果容易檢查的大量重複工作。不寫程式。 |
| `opus-builder` | Opus | 全部 | 計畫定案後照說明實作，逐檔回報修改。 |
| `sonnet-checker` | Sonnet | Read、Grep、Glob、Bash | 對照說明檢查完成的成果，最後回報 `PASS` 或 `FAIL`。 |
| `agy-runner` | Haiku | Read、Bash | 只限 Claude Code。把寫好的任務交給 Antigravity CLI（`agy`），回報 agy 改了什麼。只在你要求用 agy 時執行。 |

Codex 和 Antigravity CLI 的 agent 與 Claude Code 版有以下差異：

- 不指定模型，所以每個 agent 都用主 session 的模型。
- `build.ps1` 會把工具名稱轉成 Antigravity CLI 的名稱，例如 `Read` 轉成 `read_file`。
- Antigravity CLI 不給自訂 agent 搜尋工具。`Grep` 和 `Glob` 轉成 `run_command`，所以 agent 用 shell 指令搜尋。`WebFetch` 轉成 `search_web`。
- 在 Antigravity CLI，沒有 `tools` 的 agent 會寫入完整的工具清單。少了這份清單，Antigravity CLI 只給 agent 一小組唯讀工具。
- Codex 不能限制工具。agent 是否唯讀、是否只查本機或只查網路，只靠 agent 的說明約束。
- 在 Antigravity CLI，搜尋 agent 需要 `run_command`，所以它們是否唯讀也只靠說明約束。

### `agy-runner`（只限 Claude Code）

主 agent 先把任務寫成檔案，`agy-runner` 再執行 `tools/agy_run.py`。這個腳本做以下的事：

- 依 `--task` 指定的任務類型（`read`、`rewrite` 或 `simple`）選模型。
- 跳過你在 `--exhausted` 列出的額度組別。
- 用 ACP 模式（`agy acp`）執行 agy，由腳本自己回答每個權限請求。
- 只允許寫進 `--write` 指定的資料夾。沒有 `--write` 就是唯讀任務。
- 只允許以 `--allow-cmd` 前綴開頭的 shell 指令。指令不能含有引號、管線或 `..`。
- 結束時列出寫入範圍內和範圍外有變動的檔案。

有些動作腳本擋不住。以下是我在 2026-11-26 用 agy 1.5.18 實測的結果：

- agy 讀任何檔案都不發出權限請求，`.env` 也讀得到。
- agy 會自己放行寫進系統暫存資料夾的動作。因此腳本拒絕在暫存資料夾裡的專案。

腳本不用一般的 `agy -p`，因為在這個模式下，agy 不發出權限請求就能寫到任何地方。

## Skills

| Skill | 可用工具 | 用途 |
|---|---|---|
| `/reframe` | Claude Code、Codex、Antigravity CLI | 動手前把問題定義清楚，重寫需求。 |
| `/sharpen` | Claude Code、Codex、Antigravity CLI | 把做法和驗收拉到頂尖水準，重寫提示詞。 |
| `/restate` | Claude Code、Codex、Antigravity CLI | 用自己的話重述你的目標並提問。 |
| `/first-principle` | Claude Code、Codex、Antigravity CLI | 拆到公理，再從公理推演出解法。 |
| `/wrap-up` | Claude Code、Codex、Antigravity CLI | 收工：檢查、commit，並給總結。 |
| `/session-review` | 只限 Claude Code | 回顧最近的 session，建議新的 skill、腳本或規則。 |
| `/brain` | 只限 Claude Code | 用 Fable 規劃大型工作，再分派給 agent。 |

呼叫 skill 時，在 Claude Code 和 Antigravity CLI 輸入 `/名稱`，在 Codex 輸入 `$名稱`。skill 只在你明確呼叫時執行。Claude Code 靠 `disable-model-invocation: true` 強制做到，Codex 靠自動產生的 `agents/openai.yaml`。Antigravity CLI 沒有這種設定，只能靠 skill 的描述要求模型不要自行啟動。

### `/reframe`

```
/reframe [要釐清的需求]
```

動手前先把問題定義對、說清楚。它讀一手材料，選定一種需求的解讀。它整理 8 到 12 個關鍵術語，每個都附已核驗的出處。它也列出相鄰領域的做法，以及需求遺漏的約束。最後把需求重寫成可以交給 agent 的版本。它不實作。

### `/sharpen`

```
/sharpen [要做深的需求，通常是 /reframe 的產出]
```

把做法拉到頂尖從業者的水準。建議技術選型之前，它先用小實驗驗證。產品取捨留給你決定。驗收只認外部證據，例如測試結果或基準測試。最後輸出一份 agent 可以直接執行的提示詞。使用順序：`/reframe`，接著 `/sharpen`，然後實作。

### `/restate`

```
/restate [要重述的任務，預設是你最新的要求]
```

動手前，它用自己的話說出你的目標、你的問題和它做的假設。接著列出附預設答案的問題，等你回覆。這一輪它只讀檔案，不做任何修改。

### `/first-principle`

```
/first-principle [要思考的問題，預設是你最新的要求]
```

把一般解法背後的假設分成公理、慣例和未驗證的看法，再只用公理重新推演解法。和一般解法不同的每一處，它都說明風險。事實靠讀程式碼或實測確認，不憑記憶。

### `/wrap-up`

```
/wrap-up [push | pr] [要寫進總結的備註]
```

結束一個 session。它先把還沒檢查的改動交給 `sonnet-checker`，再逐檔 commit 這個 session 的修改，最後給一段總結，列出沒做完的事。只有你寫了 `push` 或 `pr`，它才推送或開 pull request。它不會 force-push、merge 或刪除分支。

### `/session-review`（只限 Claude Code）

```
/session-review [天數，預設 30] [專案名稱篩選]
```

讀 `~/.claude/projects/` 裡的對話紀錄，找出以下的事：

- 你想被告知的事。
- 不必問你的問題。
- 目前專案裡可以做成 skill、腳本或規則的事。

它會先讀過去的複盤和你現有的規則，所以不會重提你拒絕過的建議，也不會重複已有的規則。它只列出編號的建議，你選了才動手。腳本用 `uv run --no-project python` 執行。

### `/brain`（只限 Claude Code）

```
/brain <要做的工作，以及怎樣算完成>
```

由 Fable（high effort）規劃大型工作並拆成幾個部分。只有交給上面的 agent 比自己做更划算時，它才分派。宣布完成前，它先讓 `sonnet-checker` 檢查成果。這個 skill 需要只有 Claude Code 才有的模型和功能，所以不在 `portable/` 裡。

## 修改這個 repo

1. 修改 `agents/` 或 `skills/`，再執行 `build.ps1` 重新產生 `portable/`。
2. 更新 `README.md` 和 `README.zh-TW.md`，讓兩份內容一致。
3. 執行 `check.ps1`。最後會回報 `PASS` 或 `FAIL`。它檢查以下項目：
   - 每個 agent 的 name 和檔名相同。
   - 每個 skill 的 name 和資料夾同名，而且有 `disable-model-invocation: true`。
   - 兩份 README 都列出每個 agent 和每個 skill，而且數量正確。
   - build 之後，`portable/` 沒有未 commit 的變動。
   - `.ps1` 檔只用 ASCII 字元。
4. 先預覽再部署。只想部署到 Claude Code 時，不加 `-All`。
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -All -DryRun
   powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -All
   ```
   `deploy.ps1` 會先把目前的檔案備份到 `%TEMP%\claude-deploy-backup\`。它不碰 `~/.claude/skills/synced/`。複製前，它會比對家目錄和 repo：
   - 家目錄有檔案比 repo 新時，它就停止，以免你直接改過的內容被蓋掉。先執行 `backup.ps1`，或加 `-Force` 覆蓋。
   - 它會列出舊檔。舊檔是曾經在 repo 裡（git 歷史裡有）、現在已經不在 repo、但家目錄還留著的檔案。只有加 `-Prune` 才會刪除舊檔。repo 從來沒有的檔案，它一律不碰。
5. commit 並推送。

`backup.ps1` 用 `robocopy /MIR` 把 `~/.claude` 鏡像到 repo。你在 `~/.claude` 刪掉的檔案，repo 裡也會刪掉。直接改了 `~/.claude`（`agents`、`skills` 或 `tools`）的話，先執行 `backup.ps1`，再執行 `build.ps1`。

## 注意

- Claude Code 版已測試。Antigravity CLI 的 agent 格式和工具名稱已在 2026-11-26 用 `agy` 實際確認。Codex 版照官方文件產生，還沒有人實際執行過。
- 腳本只能在 Windows 執行，因為需要 PowerShell 5.1 和 `robocopy`。腳本只用 ASCII 字元，所以 PowerShell 5.1 在任何字碼頁都能正確讀取。
- 產生 Antigravity CLI 版時，`build.ps1` 會把 agent 名稱轉成小寫。遇到小寫字母、數字、`-` 和 `_` 以外的字元，它就報錯並停止。
- `.gitattributes` 固定使用 LF 換行。
