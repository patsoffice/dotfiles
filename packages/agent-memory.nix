{
  writeShellApplication,
  git,
  jq,
  uv,
}:

# agent-memory — per-repo shared memory for Muse Code and Claude Code, backed
# by Basic Memory (https://github.com/basicmachines-co/basic-memory) over MCP.
#
# Notes live in <repo>/.agent-memory/ as plain Markdown, one Basic Memory
# project per repo. Both agents read the same <repo>/.mcp.json, which points
# at `agent-memory mcp <project>` so the Basic Memory version is pinned here
# rather than in every repo. The usage rules both agents follow live in
# configs/agents/AGENTS.md (linked to ~/.claude/CLAUDE.md; Muse loads it as
# its personal-rules fallback).
let
  # 0.18.x tool names (write_note, search_notes, edit_note, ...) are what
  # configs/agents/AGENTS.md documents — update both together on a bump.
  basicMemoryVersion = "0.18.5";
in
writeShellApplication {
  name = "agent-memory";
  runtimeInputs = [
    git
    jq
    uv
  ];
  text = ''
    BM_SPEC="basic-memory@${basicMemoryVersion}"
    MEM_DIR_NAME=".agent-memory"

    bm() { uvx --quiet "$BM_SPEC" "$@" 2>/dev/null; }

    usage() {
      cat <<'EOF'
    agent-memory — shared Basic Memory store for Muse Code + Claude Code

    Usage:
      agent-memory init [--name <project>]   Set up memory for the current repo
      agent-memory status                    Show this repo's memory setup
      agent-memory mcp <project>             Run the MCP server (used by .mcp.json)
      agent-memory bm <args...>              Run the pinned basic-memory CLI

    init registers <repo>/.agent-memory as Basic Memory project <project>
    (default: repo directory name), adds a "basic-memory" server to
    <repo>/.mcp.json, and gitignores both locally via .git/info/exclude.
    Never delete notes with rm — ask an agent to use delete_note, or the
    index goes stale.
    EOF
    }

    repo_root() {
      git rev-parse --show-toplevel 2>/dev/null || {
        echo "agent-memory: not inside a git repository" >&2
        exit 2
      }
    }

    # Path a registered project points at, or empty if not registered.
    project_path() {
      local cfg="$HOME/.basic-memory/config.json"
      [[ -f "$cfg" ]] || return 0
      jq -r --arg n "$1" '.projects[$n] // empty' "$cfg"
    }

    exclude_locally() {
      local root="$1" entry="$2" exclude
      exclude="$(git -C "$root" rev-parse --path-format=absolute --git-common-dir)/info/exclude"
      mkdir -p "$(dirname "$exclude")"
      touch "$exclude"
      grep -qxF "$entry" "$exclude" || printf '%s\n' "$entry" >>"$exclude"
    }

    cmd_init() {
      local name="" root mem existing mcp entry tmp
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --name) name="$2"; shift 2 ;;
          -h | --help) usage; exit 0 ;;
          *) echo "agent-memory init: unknown argument '$1'" >&2; exit 2 ;;
        esac
      done
      root="$(repo_root)"
      [[ -n "$name" ]] || name="$(basename "$root")"
      mem="$root/$MEM_DIR_NAME"

      existing="$(project_path "$name")"
      if [[ -n "$existing" && "$existing" != "$mem" ]]; then
        echo "agent-memory: project '$name' already points at $existing" >&2
        echo "  re-run with --name <other> to pick a distinct project name" >&2
        exit 1
      fi
      mkdir -p "$mem"
      if [[ -z "$existing" ]]; then
        bm project add "$name" "$mem" >/dev/null || {
          echo "agent-memory: 'basic-memory project add' failed; run: agent-memory bm project add $name $mem" >&2
          exit 1
        }
        echo "registered Basic Memory project '$name' -> $mem"
      else
        echo "project '$name' already registered -> $mem"
      fi

      mcp="$root/.mcp.json"
      entry="$(jq -n --arg p "$name" \
        '{type: "stdio", command: "agent-memory", args: ["mcp", $p]}')"
      if [[ -f "$mcp" ]]; then
        tmp="$(mktemp)"
        jq --argjson e "$entry" '.mcpServers["basic-memory"] = $e' "$mcp" >"$tmp"
        mv "$tmp" "$mcp"
      else
        jq -n --argjson e "$entry" '{mcpServers: {"basic-memory": $e}}' >"$mcp"
      fi
      echo "wrote basic-memory server to $mcp"

      exclude_locally "$root" "/$MEM_DIR_NAME/"
      if git -C "$root" ls-files --error-unmatch .mcp.json >/dev/null 2>&1; then
        echo "note: .mcp.json is tracked in git — the basic-memory entry will show up in diffs"
      else
        exclude_locally "$root" "/.mcp.json"
      fi

      cat <<EOF

    Next:
      Claude Code: start 'claude' here and approve the project MCP server
      Muse Code:   trust this workspace, then check /mcp lists basic-memory
    EOF
    }

    cmd_status() {
      local root name path
      root="$(repo_root)"
      if [[ -f "$root/.mcp.json" ]]; then
        name="$(jq -r '.mcpServers["basic-memory"].args[1] // empty' "$root/.mcp.json")"
      fi
      if [[ -z "''${name:-}" ]]; then
        echo "agent-memory: not set up in $root (run: agent-memory init)"
        exit 1
      fi
      path="$(project_path "$name")"
      echo "project: $name"
      echo "path:    ''${path:-<not registered on this machine>}"
      [[ -n "$path" ]] && echo "notes:   $(find "$path" -name '*.md' | wc -l | tr -d ' ')"
    }

    case "''${1:-}" in
      init) shift; cmd_init "$@" ;;
      status) shift; cmd_status ;;
      mcp)
        [[ -n "''${2:-}" ]] || { echo "usage: agent-memory mcp <project>" >&2; exit 2; }
        exec uvx --quiet "$BM_SPEC" mcp --transport stdio --project "$2"
        ;;
      bm) shift; exec uvx --quiet "$BM_SPEC" "$@" ;;
      -h | --help | help | "") usage ;;
      *) echo "agent-memory: unknown command '$1'" >&2; usage >&2; exit 2 ;;
    esac
  '';
}
