# agent-skills

Personal skills for Claude Code that work in any project on this machine. Each skill is a folder
in `skills/` with a `SKILL.md` and any scripts it runs.

## Install

```sh
./install
```

It links each folder in `skills/` into `~/.claude/skills/`, so an edit here takes effect in the
next Claude session. It also installs the daily cleanup job described below. Rerun it after
adding a skill. `./install --no-schedule` only makes the links.

To uninstall, delete the links in `~/.claude/skills/`, then remove the job:

```sh
launchctl bootout gui/$(id -u)/local.agent-skills.clean-temp
rm ~/Library/LaunchAgents/local.agent-skills.clean-temp.plist
```

## Skills

| Skill | What it does |
|---|---|
| [tidy-up](skills/tidy-up/SKILL.md) | Finds old Claude scratchpads, test fixtures in the macOS temp folder, loose `/tmp` files and unused git worktrees and branches. It asks, then deletes, and never touches what a running session uses. |

## The daily temp cleanup

macOS empties its temp folder at restart, so a Mac that never restarts keeps every test fixture
and scratchpad forever. `install` sets up a launchd job, `local.agent-skills.clean-temp`, that runs
[`skills/tidy-up/clean-temp.sh`](skills/tidy-up/clean-temp.sh) at 05:00 every day. If the Mac is
asleep then, it runs on wake. It deletes only:

- **Claude scratchpads** (`/private/tmp/claude-<uid>/s/*`) that nothing has changed in two days,
  and that no running Claude session's transcript mentions;
- **items in the macOS temp folder** (`$TMPDIR`) that nothing has changed in two days.

It always keeps:

- folders that macOS protects, and `com.apple.*`;
- anything holding a socket (podman's machine, for example);
- anything another user owns;
- empty scratchpads;
- the rest of Claude Code's temp folders.

If a Claude process is running that has no session record, it leaves every scratchpad alone for
that run.

Each run appends what it deleted, and a summary line, to `~/Library/Logs/clean-temp.log`. To see
what it would delete without deleting anything:

```sh
/bin/bash skills/tidy-up/clean-temp.sh --dry-run
```

## Adding a skill

Make `skills/<name>/SKILL.md` with `name` and `description` frontmatter. The description is what
Claude reads when deciding whether to use the skill, so say in it when to use the skill. Then run
`./install`.

Scripts are written for the bash 3.2 that macOS ships, and run with `/bin/bash`.

Skills that only make sense in one project stay in that project's `.claude/skills/`. Skills
synced from claude.ai stay in `~/.claude/skills/synced/`.
