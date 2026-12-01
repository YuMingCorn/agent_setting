"""Extract what the user typed in recent Antigravity (and optionally Claude Code)
sessions, and measure how often the user just accepted the recommended option of a
multiple-choice question.

Reads:
  - Antigravity transcripts: ~/.gemini/antigravity-cli/brain/*/.system_generated/logs/transcript.jsonl
  - Claude Code transcripts: ~/.claude/projects/*/*.jsonl

Writes these UTF-8 files to the output folder:
  messages.txt      the user's own messages, the questions asked and the user's
                    answers, grouped by session in time order.
  stats.md          counts per project, the recommended-option rate, the most
                    repeated short replies, and the answers that did not take the
                    recommended option.
  part0.txt ...     messages.txt split at session borders into parts of about
                    150,000 characters, for reading in parallel.
  focus.txt         with --focus: the messages of that one project only.
  prior_reviews.md  earlier review runs (a user message that starts with
                    /session-review or matches --review-marker): the report that
                    followed and the user's next messages, which show what the
                    user chose to build.

A short user reply after a plain-text question is preceded by a [TEXT-ASK] line
with the end of the assistant's text, so that numbered replies such as
"1. ok 2. delete" can be read in context.

The output holds private conversation text. Keep it outside any git repo.

Usage:
  uv run --no-project python -I session_review.py --out <folder>
      [--source antigravity|claude|all] [--days 30]
      [--project <substring>] [--focus <project folder path>]
"""

import argparse
import collections
import datetime
import glob
import json
import os
import re
import sys

NOISE_PREFIXES = (
    "/clear", "/compact", "/model", "/mcp", "/ide", "/plugin", "/reload-plugins",
    "/exit", "/resume", "/config", "/status", "/cost", "/context", "/login",
    "/artifact",
    "This session is being continued from a previous conversation",
    "<bash-stdout>", "<bash-input>", "<local-command", "Caveat:",
)
REC_MARK = re.compile(r"\(Recommended\)|（建議）|（推薦）|\(推薦\)|\(建議\)|\(recommended\)")
CHUNK_CHARS = 150_000
SHORT_REPLY = 40            # a reply this short after a text question gets [TEXT-ASK]
TEXT_ASK = re.compile(r"[?？]|要不要|需要你決定|你決定|which|should I", re.I)
USER_REQ_RE = re.compile(r"<USER_REQUEST>\s*(.*?)\s*</USER_REQUEST>", re.S)
PATH_RE = re.compile(r'([A-Za-z]:\\[^"\r\n<>|?*]+|/(?:Users|home|workspace|Volumes)/[^"\r\n<>|?*]+)')


def parse_args():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--out", required=True, help="output folder, outside any git repo")
    p.add_argument("--source", choices=("antigravity", "claude", "all"), default="antigravity",
                   help="which transcripts to read (default: antigravity)")
    p.add_argument("--days", type=int, default=30, help="look back this many days (default 30)")
    p.add_argument("--project", default="", help="only sessions whose project name contains this text")
    p.add_argument("--focus", default="", help="path of the project to focus on, usually the working directory")
    p.add_argument("--review-marker", default=r"^/session-review|複盤",
                   help="regex for user messages that start a review (default: /session-review or 複盤)")
    return p.parse_args()


def block_text(content):
    """Join the text of a Claude tool_result content field."""
    if isinstance(content, list):
        return " ".join(x.get("text", "") for x in content if isinstance(x, dict))
    return str(content or "")


def clean_claude_user_text(content):
    if isinstance(content, str):
        text = content
    elif isinstance(content, list):
        text = "".join(b.get("text", "") for b in content if b.get("type") == "text")
    else:
        return ""
    text = re.sub(r"<system-reminder>.*?</system-reminder>", "", text, flags=re.S).strip()
    if "This session is being continued from a previous conversation" in text[:600]:
        return ""
    m = re.search(r"<command-name>(.*?)</command-name>.*?<command-args>(.*?)</command-args>", text, re.S)
    if m:
        text = "/" + m.group(1).strip().lstrip("/") + " " + m.group(2).strip()
    text = text.strip()
    if not text or text.startswith(NOISE_PREFIXES) or "<task-notification>" in text[:200]:
        return ""
    return text


def clean_agy_user_text(content):
    if not isinstance(content, str):
        return ""
    m = USER_REQ_RE.search(content)
    text = m.group(1).strip() if m else content.strip()
    if not text or text.startswith(NOISE_PREFIXES):
        return ""
    return text


def parse_claude_answers(result_text, questions):
    """Map each question to the user's answer in a Claude AskUserQuestion result."""
    answers = {}
    for q in questions:
        qq = q.get("question", "")
        end = r'"(?=\s*,\s*"|\.\s|\.?\s*$|\s+selected preview|\s+user notes)'
        m = re.search(re.escape(qq) + r'"\s*=\s*"(.*?)' + end, result_text, re.S)
        if not m:
            m = re.search(re.escape(qq[:40]) + r'[^"]*"\s*=\s*"(.*?)' + end, result_text, re.S)
        answers[qq] = m.group(1).strip() if m else ""
    return answers


def parse_agy_answers(result_text, questions):
    """Parse Antigravity ask_question output lines: 'A1: ...', 'A2: ...'."""
    by_idx = {}
    for line in (result_text or "").splitlines():
        m = re.match(r"^A(\d+):\s*(.*)$", line.strip())
        if m:
            by_idx[int(m.group(1))] = m.group(2).strip()
    answers = {}
    for idx, q in enumerate(questions, 1):
        answers[q.get("question", "")] = by_idx.get(idx, "")
    return answers


def normalize_path(path):
    return os.path.normcase(os.path.abspath(path)).rstrip("\\/") if path else ""


def project_folder(path):
    """Claude Code names a transcript folder after the project path."""
    return re.sub(r"[^A-Za-z0-9]", "-", os.path.abspath(path)) if path else ""


def assistant_text(content):
    return "".join(b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text")


def infer_agy_project(events, focus_norm):
    """Infer the project name and whether it matches focus from paths in tool calls."""
    home_norm = normalize_path(os.path.expanduser("~"))
    counts = collections.Counter()
    matched_focus = False
    for d in events:
        if d.get("type") != "PLANNER_RESPONSE":
            continue
        for tc in d.get("tool_calls") or []:
            args = tc.get("args") or {}
            if not isinstance(args, dict):
                continue
            for val in args.values():
                if not isinstance(val, str):
                    continue
                # Tool args in Antigravity transcripts are often JSON-encoded strings.
                s = val
                if len(s) >= 2 and s[0] == '"' and s[-1] == '"':
                    try:
                        s = json.loads(s)
                    except ValueError:
                        pass
                if not isinstance(s, str):
                    continue
                for m in PATH_RE.finditer(s):
                    raw_p = m.group(1).rstrip(".,;:')\"`")
                    norm_p = os.path.normcase(raw_p).rstrip("\\/")
                    if focus_norm and (norm_p == focus_norm or norm_p.startswith(focus_norm + os.sep)):
                        matched_focus = True
                    # Skip user config/temp folders when picking a display project name.
                    if home_norm and (norm_p.startswith(home_norm + os.sep + ".gemini")
                                      or norm_p.startswith(home_norm + os.sep + "appdata")):
                        continue
                    parts = [x for x in re.split(r"[\\/]+", raw_p) if x]
                    if len(parts) >= 3:
                        counts[parts[2]] += 1
                    elif len(parts) == 2:
                        counts[parts[1]] += 1
    if matched_focus and focus_norm:
        return os.path.basename(focus_norm), True
    if counts:
        return counts.most_common(1)[0][0], False
    return "antigravity-unknown", False


def process_antigravity(args, state):
    root = os.path.join(os.path.expanduser("~"), ".gemini", "antigravity-cli", "brain")
    cutoff = datetime.datetime.now().timestamp() - args.days * 86400
    pattern = os.path.join(root, "*", ".system_generated", "logs", "transcript.jsonl")
    files = [f for f in glob.glob(pattern) if os.path.getmtime(f) >= cutoff]
    files.sort(key=os.path.getmtime)
    state["files_read"] += len(files)

    focus_norm = normalize_path(args.focus)
    marker = state["marker"]

    for path in files:
        conv_id = os.path.basename(os.path.dirname(os.path.dirname(os.path.dirname(path))))
        events = []
        with open(path, encoding="utf-8", errors="ignore") as fh:
            for raw in fh:
                try:
                    events.append(json.loads(raw))
                except ValueError:
                    continue
        if not events:
            continue

        project, is_focus = infer_agy_project(events, focus_norm)
        if args.project and args.project.lower() not in project.lower():
            continue

        lines = []
        last_text = ""
        pending_ask = None     # list of normalized question dicts waiting for next GENERIC step
        review = None

        for d in events:
            ts = (d.get("created_at") or "")[:16]
            etype = d.get("type")

            if etype == "USER_INPUT" and d.get("source") == "USER_EXPLICIT":
                pending_ask = None
                text = clean_agy_user_text(d.get("content"))
                if not text:
                    continue
                state["n_msgs"] += 1
                state["per_project"][project] += 1
                if len(text) <= 12:
                    state["short_replies"][text] += 1
                if last_text and len(text) <= SHORT_REPLY and TEXT_ASK.search(last_text[-300:]):
                    state["n_text_asks"] += 1
                    tail = " ".join(last_text[-400:].split())
                    lines.append(f"  [TEXT-ASK] ...{tail}")
                last_text = ""
                lines.append(f"[{ts}] USER: {text[:1200]}")
                if review is not None and len(review[5]) < 3:
                    review[5].append(f"[{ts}] {text[:600]}")
                if marker.search(text):
                    review = [project, conv_id[:8], ts, text[:300], "", []]
                    state["reviews"].append(review)

            elif etype == "PLANNER_RESPONSE":
                t = (d.get("content") or "").strip()
                if t:
                    last_text = t
                    if review is not None and not review[5] and len(t) > len(review[4]):
                        review[4] = t
                for tc in d.get("tool_calls") or []:
                    if tc.get("name") == "ask_question":
                        raw_q = (tc.get("args") or {}).get("questions")
                        qs = []
                        if isinstance(raw_q, str):
                            try:
                                qs = json.loads(raw_q)
                            except ValueError:
                                qs = []
                        elif isinstance(raw_q, list):
                            qs = raw_q
                        norm_qs = []
                        for q in qs:
                            if not isinstance(q, dict):
                                continue
                            opts = []
                            for o in q.get("options") or []:
                                if isinstance(o, str):
                                    opts.append(o)
                                elif isinstance(o, dict):
                                    opts.append(o.get("label", ""))
                            norm_qs.append({"question": q.get("question", ""), "options": opts})
                            lines.append(f"  [ASK] {q.get('question', '')[:300]} :: {' | '.join(opts)[:300]}")
                        if norm_qs:
                            pending_ask = norm_qs

            elif etype == "GENERIC" and pending_ask is not None:
                res_text = d.get("content") or ""
                if re.search(r"^A1:", res_text, re.M):
                    qs = pending_ask
                    pending_ask = None
                    answers = parse_agy_answers(res_text, qs)
                    record_answers(answers, qs, project, is_focus, lines, state)

        if any("USER:" in ln for ln in lines):
            header = f"\n===== {project} / {conv_id[:8]} ====="
            state["out_lines"].append(header)
            state["out_lines"].extend(lines)
            if is_focus:
                state["focus_lines"].append(header)
                state["focus_lines"].extend(lines)


def record_answers(answers, qs, project, is_focus, lines, state):
    for q in qs:
        qq = q.get("question", "")
        ans = answers.get(qq, "")
        lines.append(f"  [ANSWER] {ans[:400]}")
        state["q_total"] += 1
        opts = q.get("options", [])
        labels = [o if isinstance(o, str) else o.get("label", "") for o in opts]
        recs = [REC_MARK.sub("", lbl).strip() for lbl in labels if REC_MARK.search(lbl)]
        if not ans:
            state["q_blank"] += 1
            continue
        if not recs:
            continue
        state["q_with_rec"] += 1
        state["fq_with_rec"] += int(is_focus)
        picked = [REC_MARK.sub("", a).strip() for a in ans.split(", ")]
        if any(r in picked for r in recs):
            state["q_took_rec"] += 1
            state["fq_took_rec"] += int(is_focus)
        else:
            state["not_rec"].append((project, qq[:160], recs[0][:60], ans[:200]))


def process_claude(args, state):
    root = os.path.join(os.path.expanduser("~"), ".claude", "projects")
    cutoff = datetime.datetime.now().timestamp() - args.days * 86400
    files = [
        f for f in glob.glob(os.path.join(root, "*", "*.jsonl"))
        if os.path.getmtime(f) >= cutoff
        and args.project.lower() in os.path.basename(os.path.dirname(f)).lower()
        and "-appdata-local-temp" not in os.path.basename(os.path.dirname(f)).lower()
    ]
    files.sort(key=os.path.getmtime)
    state["files_read"] += len(files)

    seen_asks = set()
    seen_msgs = set()
    focus = project_folder(args.focus).lower()
    marker = state["marker"]

    for path in files:
        project = os.path.basename(os.path.dirname(path))
        asks = {}
        lines = []
        last_text = ""
        is_focus = bool(focus) and project.lower() == focus
        review = None
        with open(path, encoding="utf-8", errors="ignore") as fh:
            for raw in fh:
                try:
                    d = json.loads(raw)
                except ValueError:
                    continue
                if d.get("isSidechain") or d.get("isMeta"):
                    continue
                content = (d.get("message") or {}).get("content")
                ts = (d.get("timestamp") or "")[:16]
                if d.get("type") == "user":
                    if isinstance(content, list):
                        for b in content:
                            if b.get("type") == "tool_result" and b.get("tool_use_id") in asks:
                                qs = asks.pop(b["tool_use_id"])
                                answers = parse_claude_answers(block_text(b.get("content")), qs)
                                record_answers(answers, qs, project, is_focus, lines, state)
                    uid = d.get("uuid")
                    text = clean_claude_user_text(content)
                    if not text or (uid and uid in seen_msgs):
                        continue
                    if uid:
                        seen_msgs.add(uid)
                    state["n_msgs"] += 1
                    state["per_project"][project] += 1
                    if len(text) <= 12:
                        state["short_replies"][text] += 1
                    if last_text and len(text) <= SHORT_REPLY and TEXT_ASK.search(last_text[-300:]):
                        state["n_text_asks"] += 1
                        tail = " ".join(last_text[-400:].split())
                        lines.append(f"  [TEXT-ASK] ...{tail}")
                    last_text = ""
                    lines.append(f"[{ts}] USER: {text[:1200]}")
                    if review is not None and len(review[5]) < 3:
                        review[5].append(f"[{ts}] {text[:600]}")
                    if marker.search(text):
                        review = [project, os.path.basename(path)[:8], ts, text[:300], "", []]
                        state["reviews"].append(review)
                elif d.get("type") == "assistant" and isinstance(content, list):
                    t = assistant_text(content).strip()
                    if t:
                        last_text = t
                        if review is not None and not review[5] and len(t) > len(review[4]):
                            review[4] = t
                    for b in content:
                        if b.get("type") == "tool_use" and b.get("name") == "AskUserQuestion":
                            if b["id"] in seen_asks:
                                continue
                            seen_asks.add(b["id"])
                            qs = (b.get("input") or {}).get("questions", [])
                            asks[b["id"]] = qs
                            for q in qs:
                                opts = " | ".join(o.get("label", "") for o in q.get("options", []))
                                lines.append(f"  [ASK] {q.get('question', '')[:300]} :: {opts[:300]}")
        if any("USER:" in ln for ln in lines):
            header = f"\n===== {project} / {os.path.basename(path)[:8]} ====="
            state["out_lines"].append(header)
            state["out_lines"].extend(lines)
            if is_focus:
                state["focus_lines"].append(header)
                state["focus_lines"].extend(lines)


def main():
    args = parse_args()
    state = {
        "files_read": 0,
        "out_lines": [],
        "focus_lines": [],
        "per_project": collections.Counter(),
        "short_replies": collections.Counter(),
        "q_total": 0,
        "q_with_rec": 0,
        "q_took_rec": 0,
        "q_blank": 0,
        "fq_with_rec": 0,
        "fq_took_rec": 0,
        "not_rec": [],
        "n_msgs": 0,
        "n_text_asks": 0,
        "marker": re.compile(args.review_marker),
        "reviews": [],
    }

    if args.source in ("antigravity", "all"):
        process_antigravity(args, state)
    if args.source in ("claude", "all"):
        process_claude(args, state)

    os.makedirs(args.out, exist_ok=True)
    with open(os.path.join(args.out, "messages.txt"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(state["out_lines"]))

    parts, cur, size = [], [], 0
    for ln in state["out_lines"]:
        if ln.startswith("\n=====") and size > CHUNK_CHARS:
            parts.append(cur)
            cur, size = [], 0
        cur.append(ln)
        size += len(ln)
    if cur:
        parts.append(cur)
    for i, part in enumerate(parts):
        with open(os.path.join(args.out, f"part{i}.txt"), "w", encoding="utf-8") as fh:
            fh.write("\n".join(part))

    if args.focus:
        with open(os.path.join(args.out, "focus.txt"), "w", encoding="utf-8") as fh:
            fh.write("\n".join(state["focus_lines"]))

    pr = ["# Earlier review runs, oldest first", "",
          "The last entry may be the run in progress, with no report yet.", ""]
    for p, sid, ts, req, report, nxt in state["reviews"]:
        pr += [f"## [{ts}] {p} / {sid}", "", f"Request: {req}", "", "### Report", "",
               report[:6000] or "(none)", "", "### The user's next messages", ""]
        pr += [f"- {m}" for m in nxt] or ["- (none)"]
        pr.append("")
    with open(os.path.join(args.out, "prior_reviews.md"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(pr) + "\n")

    q_with_rec = state["q_with_rec"]
    q_took_rec = state["q_took_rec"]
    rate = f"{100 * q_took_rec / q_with_rec:.0f}%" if q_with_rec else "n/a"
    n_sessions = sum(1 for ln in state["out_lines"] if ln.startswith(chr(10) + "====="))
    st = [
        f"# Session review ({args.source}), last {args.days} days",
        "",
        f"- Transcript files read: {state['files_read']}; sessions with user messages: {n_sessions} (use this one)",
        f"- User messages (noise removed): {state['n_msgs']}",
        f"- Multiple-choice questions asked: {state['q_total']} (no answer parsed: {state['q_blank']})",
        f"- Questions with a recommended option: {q_with_rec}; the user took it: {q_took_rec} ({rate})",
        f"- Short replies after a plain-text question ([TEXT-ASK]): {state['n_text_asks']}",
        f"- Earlier review runs found: {len(state['reviews'])}",
        f"- Parts written for reading: {len(parts)}",
        "",
        "## User messages per project",
        "",
    ]
    st += [f"- {p}: {n}" for p, n in state["per_project"].most_common()]
    if args.focus:
        focus_label = os.path.basename(normalize_path(args.focus)) if args.source == "antigravity" else project_folder(args.focus)
        focus_keys = {os.path.basename(normalize_path(args.focus)).lower(), project_folder(args.focus).lower()}
        focus_msgs = sum(n for p, n in state["per_project"].items() if p.lower() in focus_keys)
        frate = f"{100 * state['fq_took_rec'] / state['fq_with_rec']:.0f}%" if state["fq_with_rec"] else "n/a"
        st += ["", f"## Focus project: {focus_label}", "",
               f"- User messages: {focus_msgs}",
               f"- Questions with a recommended option: {state['fq_with_rec']}; the user took it: {state['fq_took_rec']} ({frate})"]
    st += ["", "## Most repeated short replies", ""]
    st += [f"- {r!r}: {n}" for r, n in state["short_replies"].most_common(25)]
    st += ["", "## Answers that did not take the recommended option", ""]
    st += [f"- [{p}] {q} || recommended: {r} || answer: {a}" for p, q, r, a in state["not_rec"]]
    with open(os.path.join(args.out, "stats.md"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(st) + "\n")

    print(f"source={args.source} sessions={n_sessions} messages={state['n_msgs']} questions={state['q_total']} "
          f"with_rec={q_with_rec} took_rec={q_took_rec} ({rate}) text_asks={state['n_text_asks']} "
          f"reviews={len(state['reviews'])} parts={len(parts)}")
    print(f"wrote {os.path.abspath(args.out)}")


if __name__ == "__main__":
    sys.exit(main())
