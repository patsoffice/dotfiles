{ config, ... }:

{
  # Personal agent rules, shared by every coding agent. The source is
  # tool-neutral (configs/agents/AGENTS.md); it's linked to
  # ~/.claude/CLAUDE.md because that's the one path both agents read —
  # Claude Code natively, Muse Code as its personal-rules fallback.
  # Only this file is linked — ~/.claude also holds machine-local state.
  home.file.".claude/CLAUDE.md".source =
    config.lib.file.mkOutOfStoreSymlink "${config.my.dotfilesPath}/agents/AGENTS.md";
}
