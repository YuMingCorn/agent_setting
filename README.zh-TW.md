[English](README.md) | **繁體中文**

# Antigravity CLI、Claude Code 與 Codex 的 agent 設定

這個 repo 以 Antigravity CLI（`agy`）與 Agent Skills 格式存放我自訂的 subagent 和 skill。`build.ps1` 也會自動產生 Claude Code 和 Codex 版本到 `targets/`，讓同一組角色分工團隊能在三個工具間共用。

## Quick Start

在 Windows 上，預設安裝到 Antigravity CLI：

```powershell
git clone https://github.com/YuMingCorn/agent_setting.git
cd agent_setting
powershell -ExecutionPolicy Bypass -File .\deploy.ps1
```

一次安裝到三個工具（Antigravity CLI、Claude Code、Codex）：

```powershell
powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -All
```

在 macOS 或 Linux 上，請自行複製檔案。以下範例安裝到 Antigravity CLI：

```sh
git clone https://github.com/YuMingCorn/agent_setting.git
cd agent_setting
mkdir -p ~/.gemini/config/agents ~/.agents/skills
cp agents/* ~/.gemini/config/agents/
cp -R skills/* ~/.agents/skills/
```

只想手動安裝到單一工具時，照下表複製資料夾：

| 工具 | 複製 | 到 |
|---|---|---|
| Antigravity CLI | `agents/*`、`skills/*` | `~/.gemini/config/agents/`、`~/.agents/skills/` |
| Codex | `targets/codex/agents/*`、`targets/codex/skills/*` | `~/.codex/agents/`、`~/.agents/skills/` |
| Claude Code | `targets/claude/agents/*`、`targets/claude/skills/*`、`targets/claude/tools/*` | `~/.claude/agents/`、`~/.claude/skills/`、`~/.claude/tools/` |

安裝後重新開啟工具。試用時可輸入 `/reframe <你的需求>`。

## 內容

| 路徑 | 內容 |
|---|---|
| `agents/` | 7 個 subagent，Antigravity CLI 格式。**修改來源。** |
| `skills/` | 8 個 skill，Agent Skills 格式。**修改來源。** |
| `claude-only/` | 只限 Claude Code 的項目（`agy-runner`、`/brain` 與 `tools/agy_run.py`）。**修改來源。** |
| `targets/` | `build.ps1` 產生的 Claude Code 與 Codex 版本。不要手動修改。 |
| `build.ps1` | 從 `agents/`、`skills/` 與 `claude-only/` 產生 `targets/`。 |
| `deploy.ps1` | 把設定複製到你的家目錄。預設部署 Antigravity CLI，也支援 `-Claude`、`-Codex` 與 `-All`。 |
| `check.ps1` | commit 前檢查 repo 一致性。 |
| `backup.ps1` | 把家目錄中直接修改過的本 repo agent 與 skill 複製回 repo。 |

## Agents

主 agent 依角色職責分派工作，不再綁定特定模型名稱。輕量唯讀角色負責快速查找與清單稽核；深度角色負責跨檔案追蹤、網路查證與獨立驗收；實作角色負責寫程式或批次作業。

| Agent | Antigravity 工具 | Claude Code 模型 | 用途 |
|---|---|---|---|
| `explore` | `read_file`、`run_command` | Haiku | 有明確關鍵字或目標的快速本機唯讀搜尋，回傳 `path:line`。 |
| `search` | `read_file`、`run_command` | Sonnet | 需要判斷的本機唯讀搜尋，例如追蹤跨檔案關係。 |
| `web-research` | `search_web` | Sonnet | 上網查文件、API 和版本，每個結論都附網址和日期。 |
| `audit` | `read_file`、`run_command` | Haiku | 用明確清單檢查大量檔案，只回報違規項目。 |
| `worker` | 完整工具清單 | Haiku | 結果容易檢查的大量重複工作，不寫程式。 |
| `builder` | 完整工具清單 | Opus | 計畫定案後照規格實作，逐檔回報修改。 |
| `checker` | `read_file`、`run_command`、`manage_task` | Sonnet | 對照規格獨立驗收完成的成果，最後回報 `PASS` 或 `FAIL`。 |
| `agy-runner` | 只限 Claude Code | Haiku | 透過 `agy_run.py` 把寫好的任務交給 Antigravity CLI（`agy`）執行並回報變動。 |

各工具差異：

- 在 Antigravity CLI，subagent 繼承目前 session 模型並明確列出工具清單。因自訂 agent 沒有內建 grep 或 glob 工具，`explore`、`search` 與 `audit` 透過 `run_command` 搜尋，並以說明約束維持唯讀。
- 在 Claude Code，`build.ps1` 會依角色自動補上 `model`、`effort`、Claude 工具名稱（`Read`、`Grep`、`Glob`、`Bash`、`WebSearch`、`WebFetch`）與 `disallowedTools`。
- 在 Codex，agent 會轉成 TOML 格式且不鎖定模型，工具限制靠說明約束。

### `agy-runner`（只限 Claude Code）

放在 `claude-only/` 並搭配 `claude-only/tools/agy_run.py`。在 Claude Code 中需要把工作交給 `agy` 時，由主 agent 寫好任務檔，`agy-runner` 透過 ACP 模式（`agy acp`）執行並控管 `--write` 寫入範圍與 `--allow-cmd` 白名單。

## Skills

| Skill | 可用工具 | 用途 |
|---|---|---|
| `/reframe` | Antigravity CLI、Claude Code、Codex | 動手前把問題定義清楚，確認關鍵術語並重寫需求。 |
| `/sharpen` | Antigravity CLI、Claude Code、Codex | 把做法和驗收標準拉到頂尖水準，重寫提示詞。 |
| `/restate` | Antigravity CLI、Claude Code、Codex | 動手前用自己的話重述目標、假設並提問。 |
| `/first-principle` | Antigravity CLI、Claude Code、Codex | 拆解到公理，再從公理重新推演出解法。 |
| `/wrap-up` | Antigravity CLI、Claude Code、Codex | 收工：用 `checker` 檢查改動、commit，並給總結。 |
| `/session-review` | Antigravity CLI、Claude Code、Codex | 回顧最近的 Antigravity（或 Claude Code）對話紀錄，整理習慣並建議規則或 skill。 |
| `/context-audit` | Antigravity CLI、Claude Code、Codex | 稽核給 agent 看的文字檔，把可強制執行的規則改寫成程式、lint 與測試，並用盲測消融實驗驗證剩餘文字。 |
| `/forge` | Antigravity CLI、Claude Code、Codex | 四種高槓桿工程模式：百倍提速（`speed`）、砍半程式碼不破壞行為（`prune`）、修過的 bug 轉性質測試（`props`）、隱含不變量證明或找反例（`prove`），或以 `all` 依序全部執行。 |
| `/brain` | 只限 Claude Code | 用 Fable（high effort）規劃大型工作，再分派給角色導向團隊。 |

呼叫 skill 時，在 Antigravity CLI 和 Claude Code 輸入 `/名稱`，在 Codex 輸入 `$名稱`。所有 skill 皆為手動觸發：Antigravity 靠描述中的「Use only when ...」，Claude Code 加上 `disable-model-invocation: true`，Codex 則靠自動產生的 `agents/openai.yaml`。

### `/reframe`

```
/reframe [要釐清的需求]
```

動手前先把問題定義對。它讀一手材料、選定解讀、整理 8 到 12 個附出處的關鍵術語、列出相鄰領域做法與遺漏約束，最後重寫需求。它不實作。

### `/sharpen`

```
/sharpen [要做深的需求，通常是 /reframe 的產出]
```

把做法拉到頂尖從業者水準。建議技術選型前先做小實驗驗證，產品取捨留給你決定，驗收只認外部證據。

### `/restate`

```
/restate [要重述的任務，預設是你最新的要求]
```

動手前用自己的話說出你的目標、問題與假設，列出附預設答案的問題等你回覆。這一輪只讀不做修改。

### `/first-principle`

```
/first-principle [要思考的問題，預設是你最新的要求]
```

把假設分成公理、慣例和未驗證的看法，只用公理重新推演解法，並說明與慣例不同處的風險。

### `/wrap-up`

```
/wrap-up [push | pr] [要寫進總結的備註]
```

結束一個 session。把未檢查的程式或腳本改動交給 `checker`，只 commit 這次 session 的修改並給出獨立總結。只有你明確要求 `push` 或 `pr` 時才推送或開 PR。

### `/session-review`

```
/session-review [天數，預設 30] [專案名稱篩選]
```

透過 `uv run --no-project python -I` 執行 `session_review.py`。預設使用 `--source antigravity` 讀取 `~/.gemini/antigravity-cli/brain/*/.system_generated/logs/transcript.jsonl`，也支援 `--source claude` 與 `--source all`。輸出會寫到 git repo 外的暫存資料夾，比對過去複盤與現有規則後列出編號建議，由你決定要實作哪些項目。

### `/context-audit`

```
/context-audit [範圍路徑或 'inventory-only'，預設整個 repo]
```

稽核 repo 內所有給 agent 看的非結構化文字（`AGENTS.md`、skill、cursor 規則、架構與規格文件）。先盤點檔案位元組大小，將每條規則分類為重述程式碼、可機械強制執行、或不可簡化的判斷準則，並在刪除文字與啟動消融實驗前先暫停取得確認；把可強制執行的規則移入 lint、型別與測試，再用預先登記刪減規則的盲測 A/B/C 消融實驗決定是否保留剩餘文字。

### `/forge`

```
/forge [speed | prune | props | prove | all] [目標路徑或範圍]
```

以量化基準與嚴格驗證執行四種高槓桿工程模式：`speed` 先 profiling 再針對瓶頸朝百倍提速優化；`prune` 先鎖定測試再分批刪除冗餘與過度抽象，朝砍半行數邁進且不破壞行為；`props` 從 git 歷史挖出修過的 bug 並抽象成性質測試；`prove` 找出隱含不變量，以形式驗證證明或產出可重現反例。傳入 `all` 會依安全優先順序（`props` -> `prove` -> `prune` -> `speed`）全部執行，同時保留每個確認閘門。

### `/brain`（只限 Claude Code）

```
/brain <要做的工作，以及怎樣算完成>
```

放在 `claude-only/skills/brain/`。由 Fable 規劃大型工作，並分派給 `builder`、`checker`、`worker`、`explore`、`search`、`web-research` 與 `audit`。

## 修改這個 repo

1. 修改 `agents/`、`skills/` 或 `claude-only/`，再執行 `build.ps1` 重新產生 `targets/`。
2. 更新 `README.md` 和 `README.zh-TW.md`，讓兩份內容一致。
3. 執行 `check.ps1`，最後必須回報 `PASS`。它會檢查：
   - `agents/` 每個 agent 都是小寫檔名與同名 `name`、`subagent: true`、`mainAgent: false` 且使用合法 Antigravity 工具名稱。
   - `skills/` 每個 skill 的 `name` 和資料夾同名，且描述標明手動觸發。
   - 兩份 README 列出所有 agent 和 skill，而且數量正確。
   - `targets/` 和 `build.ps1` 執行結果一致。
   - `.ps1` 檔只用 ASCII 字元。
4. 先預覽再部署：
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -All -DryRun
   powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -All
   ```
   `deploy.ps1` 會先把目前的檔案備份到 `%TEMP%\agent-deploy-backup\`。複製前會比對家目錄和 repo：
   - 家目錄有檔案比 repo 新時就停止。先執行 `backup.ps1`，或加 `-Force` 覆蓋。
   - 列出曾經在 git 歷史裡（包含更名前的舊路徑）但已不在 repo 中的舊檔，只有加 `-Prune` 才會刪除。repo 從沒追蹤過的檔案一律不碰。
5. 將 `targets/` 與來源檔案一起 commit，確認後再推送。

`backup.ps1` 只會把家目錄 `~/.gemini/config/agents/` 與 `~/.agents/skills/` 中屬於本 repo 的檔案複製回來，不會動到其他全域設定。

## 注意

- 腳本需要 Windows PowerShell 5.1 和 `robocopy`，並維持純 ASCII 字元以確保在任何字碼頁都能正常執行。
- `.gitattributes` 固定使用 LF 換行。
