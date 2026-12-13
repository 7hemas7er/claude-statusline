# claude-statusline

A two-line status line for [Claude Code](https://claude.com/claude-code).

```
user@host:dir │ Opus 5.5 ctx ▰▰▰▱▱▱▱▱▱▱ 27% /400k auto · max 1M
⚙ high │ ⎇ main ↑1 ✱3 │ ▶ GSD phase │ $1.23 +10/-2 ⏱ 2m05s ◷ 5h 12% · 7g 33%
```

- **Line 1:** identity, model, context bar.
- **Line 2:** effort, git (branch, ahead/behind, changes, worktree), the active GSD
  action when `.planning/STATE.md` exists, cost, lines changed, duration, and 5-hour
  and 7-day quota.

The 7-day quota is colored by pace rather than by absolute value: it turns yellow or
red when the current rate would run out before the reset.

## Context window

The bar measures the context against the auto-compact window, which is where
Claude Code compacts, not against the model maximum. Claude Code computes
`used_percentage` on that window (since v2.1.336) but does not pass it to the
status line, so the script resolves it the way Claude Code does:
`CLAUDE_CODE_AUTO_COMPACT_WINDOW`, then `--autocompact`, then `autoCompactWindow`
in the managed, local project, project and user settings, with
`modelSettings.<model>` winning over the top-level value in the same file. `auto`, or
no value, is 400k on models with a native 1M window and the model window otherwise.

- `/400k auto · max 1M`: window from `auto`, and the model maximum when it is larger.
- `/600k`: window set explicitly.
- `~/1M`: the resolved window does not match Claude Code's percentage (for example
  auto-compact turned off in `/config`, which the script does not read), so the window
  is the one Claude Code's numbers imply.

The percentage is recomputed from `total_input_tokens`, because Claude Code rounds it
to a whole number.

## Install

Requires `git` and `jq`.

```sh
curl -fsSL https://raw.githubusercontent.com/7hemas7er/claude-statusline/main/install.sh | bash
```

The script clones the repo into `~/.local/share/claude-statusline` (override with
`CLAUDE_STATUSLINE_DIR`), symlinks the scripts into `~/.claude` and sets `statusLine`
in `settings.json`, leaving the other keys untouched. Any file it replaces is kept
next to the original with a `.bak.<date>` suffix.

## Update

Run the same command again.

## Customize

The files in `~/.claude` are symlinks to the clone: edit them there, then commit and
push.

## Untrusted repositories

The status line refreshes in whatever directory Claude Code is running, so it treats
repositories as untrusted. Repo-local configuration cannot make it run commands
through `core.fsmonitor`, hooks, nested bare repositories, submodules or lazy fetches
in partial clones, and control characters are stripped from directory names, branch
names and `STATE.md` before they are printed.

Clean filters defined in a repository's own config cannot be disabled, so the change
count is skipped there and shows `✱?`. Filters from your global config, such as
`git-lfs`, are not affected. `✱?` also appears when `git status` fails.

## Tests

```sh
tests/run.sh
```

Needs `bash`, `git` and `jq`. CI runs them on Linux and macOS.
