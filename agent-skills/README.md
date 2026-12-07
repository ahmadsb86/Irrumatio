# Agent skills

Godot skills from [awesome-gamedev-agent-skills](https://github.com/gamedev-skills/awesome-gamedev-agent-skills)
(Apache-2.0, see LICENSE and NOTICE), pinned at commit 38c4a02 (2026-12-07).
Installed: the router (renamed `gamedev-router`) and the `godot/*` skills only.
These are deliberately NOT in `.claude/skills/`, so Claude Code does not discover or load
them (nothing from them sits in the context window by default).

Using one (see the "Skills" rule in CLAUDE.md):
1. Ask Haiqa first: name the skill and what it will accomplish for the task.
2. After a yes, read `agent-skills/<skill>/SKILL.md` (and its references) directly.
   There is no need to install it.
3. Only if Haiqa wants a skill always on, copy its folder into `.claude/skills/`.

To update, re-copy `router/` and `skills/godot/*` from a newer commit and review the diff.
