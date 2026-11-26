# Personal agent rules

Tool-neutral rules for every coding agent. Managed in the dotfiles repo
(`configs/agents/AGENTS.md`) and linked to `~/.claude/CLAUDE.md`, which
Claude Code reads natively and Muse Code loads as its personal-rules
fallback.

## Shared project memory (Basic Memory)

Applies only when a `basic-memory` MCP server is connected (set up per repo
with `agent-memory init`). The same notes are shared between Muse Code and
Claude Code, so write them so the other agent can act on them without this
conversation.

- **Search before asking.** At the start of a task, and before asking the
  user something they may already have answered, call `search_notes` with
  a few keywords (full-text search: use concrete terms, not paraphrases).
  Use `recent_activity` to catch up on what changed lately, and
  `read_note` / `build_context` to follow results.
- **Save what would otherwise be repeated.** After the user states a
  preference, makes a decision, or you learn a non-obvious fact about the
  project (a gotcha, a workaround, why something is the way it is), save it
  with `write_note`. Required: `title`, `directory`, `content`. Use
  directories `decisions/`, `preferences/`, `gotchas/`, `context/`.
- **Update, don't duplicate.** If a matching note exists, change it with
  `edit_note` (`append`, `find_replace`, `replace_section`) instead of
  writing a new one. Remove wrong notes with `delete_note`.
- **Keep notes short and self-contained:** one topic per note, the fact
  first, then a `Why:` line. Include absolute dates, not "yesterday".
- **Don't save** secrets, credentials, tokens, personal data, or things
  already recorded in the code, git history, or AGENTS.md / CLAUDE.md.
- **Never touch `.agent-memory/` with file tools or the shell.** Deleting
  or editing notes outside the MCP tools leaves the index stale and breaks
  later writes. Go through the MCP tools only.
