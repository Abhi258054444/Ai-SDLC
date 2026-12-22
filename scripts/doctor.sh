#!/usr/bin/env bash
# ai-sdlc doctor: checks that a project is set up for the lifecycle and that each installed AI tool has
# exactly one superpowers, pinned at 7.0.2, plus ai-sdlc. Read-only: changes nothing.
#
# Usage: doctor.sh [--project-only] [--tool <claude|opencode|antigravity|codex>] [dir]
#   dir             any folder inside the project (default: .); project = git rev-parse --show-toplevel
#   --project-only  skip the per-tool checks
#   --tool <name>   run the per-tool checks for that tool only (the tool the lifecycle runs in); other tools
#                   are not checked or printed. Without it, every tool found is checked.
# Output: one line per check, "PASS|FAIL|INFO <check>: <detail>". Exit 1 if any FAIL, 2 on a usage error.
#
# Project checks: git_repo, ai_sdlc_files, rules_stamp_current, managed_rules_current, agents_md_pointer,
# todo_user (INFO); plugin_older_than_project (INFO) when a project stamp is newer than this plugin.
# Tool checks (per tool found): superpowers_single_pinned, ai_sdlc_installed; node / adb / emulator (INFO).
#
# Tool CLIs: found on PATH (OpenCode also at /Applications/OpenCode.app/Contents/Resources/opencode-cli).
# Environment overrides (used instead of the lookup when set; a path that is not executable = tool absent):
#   AI_SDLC_CLAUDE_CLI    Claude Code CLI   (default: claude on PATH)
#   AI_SDLC_AGY_CLI       Antigravity CLI   (default: agy on PATH)
#   AI_SDLC_OPENCODE_CLI  OpenCode CLI      (default: opencode on PATH, else the OpenCode.app CLI)
#   AI_SDLC_CODEX_CLI     Codex CLI         (default: codex on PATH)
# A tool that is absent is skipped with an INFO line.

PLUGIN_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SP_VERSION="7.0.2"
SP_OPENCODE_SPEC="superpowers@git+https://github.com/obra/superpowers.git#v$SP_VERSION"
OPENCODE_APP_CLI="/Applications/OpenCode.app/Contents/Resources/opencode-cli"
PROJECT_FILES=(profile.md rules/code-practices.md rules/figma-check.md rules/qa-check.md rules/test-environment.md qa-cases.md qa-log.md lifecycle-rules.md)
MANAGED_FILES=(rules/code-practices.md rules/figma-check.md rules/qa-check.md)
# shellcheck source=version-lib.sh
. "$PLUGIN_DIR/scripts/version-lib.sh"
AGENTS_MARKER='<!-- ai-sdlc:start -->'

PROJECT_ONLY=0
TOOL=""
DIR="."
usage_error() { echo "FAIL usage: $1"; echo "usage: doctor.sh [--project-only] [--tool <claude|opencode|antigravity|codex>] [dir]"; exit 2; }
while [ "$#" -gt 0 ]; do
  case "$1" in
    --project-only) PROJECT_ONLY=1 ;;
    --tool)
      [ "$#" -ge 2 ] || usage_error "--tool needs a value"
      case "$2" in claude|opencode|antigravity|codex) TOOL="$2" ;; *) usage_error "unknown tool '$2'" ;; esac
      shift ;;
    -h|--help) sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) usage_error "unknown option $1" ;;
    *) DIR="$1" ;;
  esac
  shift
done

FAILED=0
report() { # report <PASS|FAIL|INFO> <check> <detail>
  echo "$1 $2: $3"
  [ "$1" = FAIL ] && FAILED=1
  return 0
}

PLUGIN_VERSION=$(sed -nE 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' \
  "$PLUGIN_DIR/.claude-plugin/plugin.json" 2>/dev/null | head -1)

# ---- project checks ----
PROJECT=$(git -C "$DIR" rev-parse --show-toplevel 2>/dev/null)
if [ -z "$PROJECT" ]; then
  report FAIL git_repo "$DIR is not inside a git repository"
  exit 1
fi
report PASS git_repo "$PROJECT"
AI="$PROJECT/.ai-sdlc"

missing=()
for f in "${PROJECT_FILES[@]}"; do
  [ -s "$AI/$f" ] || missing+=(".ai-sdlc/$f")
done
if [ "${#missing[@]}" = 0 ]; then
  report PASS ai_sdlc_files "all ${#PROJECT_FILES[@]} files present"
else
  if [ -s "$AI/lifecycle-rules.md" ]; then hint="init --update"; else hint="init"; fi
  report FAIL ai_sdlc_files "missing ${missing[*]} (run sdlc-lifecycle $hint)"
fi

if [ ! -s "$AI/lifecycle-rules.md" ]; then
  report INFO rules_stamp_current "skipped: .ai-sdlc/lifecycle-rules.md missing"
elif [ -z "$PLUGIN_VERSION" ]; then
  report FAIL rules_stamp_current "cannot read version from $PLUGIN_DIR/.claude-plugin/plugin.json"
else
  stamp=$(head -1 "$AI/lifecycle-rules.md" | sed -nE 's/^<!-- ai-sdlc lifecycle rules (v?[0-9][^ ]*) -->$/\1/p')
  if [ -z "$stamp" ]; then
    report FAIL rules_stamp_current "first line of .ai-sdlc/lifecycle-rules.md is not an ai-sdlc stamp (run sdlc-lifecycle init --update)"
  else
    case "$(version_cmp "$stamp" "$PLUGIN_VERSION")" in
      0) report PASS rules_stamp_current "$stamp == plugin $PLUGIN_VERSION" ;;
      1) report INFO plugin_older_than_project \
           ".ai-sdlc/lifecycle-rules.md $stamp is newer than plugin $PLUGIN_VERSION (update the ai-sdlc plugin in this tool)" ;;
      *) report FAIL rules_stamp_current "project rules $stamp, plugin $PLUGIN_VERSION (run sdlc-lifecycle init --update)" ;;
    esac
  fi
fi

# managed rule files: line-1 stamp must carry the plugin version (missing files are reported by ai_sdlc_files)
present=0; behind=()
for f in "${MANAGED_FILES[@]}"; do
  [ -s "$AI/$f" ] || continue
  present=$((present + 1))
  mver=$(head -1 "$AI/$f" | sed -nE "s/$MANAGED_STAMP_RE.*/\\1/p")
  if [ -z "$mver" ]; then
    behind+=(".ai-sdlc/$f is not stamped")
  elif [ -n "$PLUGIN_VERSION" ]; then
    case "$(version_cmp "$mver" "$PLUGIN_VERSION")" in
      -1) behind+=(".ai-sdlc/$f is v$mver") ;;
      1) report INFO plugin_older_than_project \
           ".ai-sdlc/$f v$mver is newer than plugin $PLUGIN_VERSION (update the ai-sdlc plugin in this tool)" ;;
    esac
  fi
done
if [ "$present" = 0 ]; then
  report INFO managed_rules_current "skipped: files missing"
elif [ -z "$PLUGIN_VERSION" ]; then
  report FAIL managed_rules_current "cannot read version from $PLUGIN_DIR/.claude-plugin/plugin.json"
elif [ "${#behind[@]}" -gt 0 ]; then
  report FAIL managed_rules_current "$(printf '%s; ' "${behind[@]}")plugin $PLUGIN_VERSION (run sdlc-lifecycle init --update)"
else
  report PASS managed_rules_current "$present file(s) checked against plugin $PLUGIN_VERSION"
fi

if [ -f "$PROJECT/AGENTS.md" ] && grep -qF -- "$AGENTS_MARKER" "$PROJECT/AGENTS.md"; then
  report PASS agents_md_pointer "AGENTS.md has the ai-sdlc block"
else
  report FAIL agents_md_pointer "AGENTS.md lacks $AGENTS_MARKER (run sdlc-lifecycle init)"
fi

todo=0
[ -d "$AI" ] && todo=$(grep -rhoF 'TODO(user):' "$AI" 2>/dev/null | wc -l | tr -d ' ')
report INFO todo_user "$todo TODO(user): line(s) in .ai-sdlc/"

if [ -f "$AI/config.json" ]; then
  if command -v node >/dev/null 2>&1; then
    cfg_summary=$(node -e '
      const fs = require("node:fs");
      const c = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
      console.log(`base=${c.baseBranch || "?"} worktree=${Boolean(c.useWorktree)} workflow=${c.defaultWorkflow || "?"} port=${c.dashboardPort || 4321}`);
    ' "$AI/config.json" 2>/dev/null || true)
    if [ -n "$cfg_summary" ]; then
      report PASS config_present "$cfg_summary"
    else
      report FAIL config_present ".ai-sdlc/config.json is invalid JSON"
    fi
  else
    report INFO config_present ".ai-sdlc/config.json present (install node to validate)"
  fi
else
  report INFO config_present ".ai-sdlc/config.json not found (run sdlc-lifecycle init to create)"
fi

if [ -f "$PLUGIN_DIR/scripts/workflow.mjs" ] && [ -f "$PLUGIN_DIR/scripts/dashboard.mjs" ] && [ -f "$PLUGIN_DIR/scripts/dashboard.sh" ]; then
  if command -v node >/dev/null 2>&1; then
    report PASS workflow_dashboard_ready "workflow tracker and dashboard ready (run ai-sdlc dashboard)"
  else
    report INFO workflow_dashboard_ready "scripts present, install node to run workflow tracker and dashboard"
  fi
else
  report FAIL workflow_dashboard_ready "missing workflow.mjs, dashboard.mjs, or dashboard.sh in $PLUGIN_DIR/scripts"
fi

if command -v ai-sdlc >/dev/null 2>&1; then
  report PASS ai_sdlc_cli "$(command -v ai-sdlc)"
elif [ -x "$HOME/.local/bin/ai-sdlc" ]; then
  report INFO ai_sdlc_cli "installed at $HOME/.local/bin/ai-sdlc (add ~/.local/bin to PATH)"
else
  report INFO ai_sdlc_cli "not installed yet (run scripts/install.sh to add the short 'ai-sdlc' command)"
fi

if [ "$PROJECT_ONLY" = 1 ]; then
  exit "$FAILED"
fi

# ---- tool checks ----
# find_cli <override-value> <name> [fallback-path]: prints the CLI path, or nothing when absent
find_cli() {
  if [ -n "$1" ]; then
    [ -x "$1" ] && echo "$1"
    return 0
  fi
  local p; p=$(command -v "$2" 2>/dev/null)
  if [ -n "$p" ]; then echo "$p"; elif [ -n "${3:-}" ] && [ -x "$3" ]; then echo "$3"; fi
  return 0
}

# emit <check> <tool> <lines "STATUS|detail">
emit() {
  local check="$1" tool="$2" line
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    case "$line" in
      PASS\|*) report PASS "$check" "$tool: ${line#PASS|}" ;;
      ERR\|*)  report FAIL "$check" "$tool: ${line#ERR|}" ;;
      *)       report FAIL "$check" "$tool: ${line#FAIL|}" ;;
    esac
  done <<<"$3"
}

HAVE_NODE=1
command -v node >/dev/null 2>&1 || HAVE_NODE=0

check_claude() {
  local cli out res
  cli=$(find_cli "${AI_SDLC_CLAUDE_CLI:-}" claude)
  if [ -z "$cli" ]; then
    report INFO superpowers_single_pinned "claude: Claude Code CLI not found, skipped"
    report INFO ai_sdlc_installed "claude: Claude Code CLI not found, skipped"
    return
  fi
  # `enabled` in this list is resolved for the working directory, so run it from the project
  if ! out=$(cd "$PROJECT" && "$cli" plugin list --json 2>/dev/null); then
    report FAIL superpowers_single_pinned "claude: '$cli plugin list --json' failed"
    report FAIL ai_sdlc_installed "claude: '$cli plugin list --json' failed"
    return
  fi
  if [ "$HAVE_NODE" = 0 ]; then
    report FAIL superpowers_single_pinned "claude: node not found (needed to read plugin list JSON)"
    report FAIL ai_sdlc_installed "claude: node not found (needed to read plugin list JSON)"
    return
  fi
  res=$(node -e '
    let list; try { list = JSON.parse(require("fs").readFileSync(0, "utf8")); } catch (e) { list = null; }
    if (!Array.isArray(list)) { console.log("SP|ERR|plugin list output is not a JSON list"); console.log("AI|ERR|plugin list output is not a JSON list"); process.exit(0); }
    const v = process.argv[1], av = (process.argv[2] || "").replace(/^v/, ""), id = p => p.id || p.name || "";
    const sp = list.filter(p => id(p).split("@")[0] === "superpowers");
    const pinned = sp.find(p => id(p) === "superpowers@ai-sdlc" && p.enabled === true && p.version === v);
    const others = sp.filter(p => id(p) !== "superpowers@ai-sdlc" && p.enabled === true);
    const desc = p => id(p) + " " + p.version + " (" + p.scope + ")";
    if (pinned && others.length === 0) console.log("SP|PASS|superpowers@ai-sdlc " + v + " enabled, no other superpowers enabled");
    else {
      const why = [];
      if (!pinned) why.push("superpowers@ai-sdlc " + v + " not enabled" + (sp.length ? " (installed: " + sp.map(desc).join(", ") + ")" : ""));
      if (others.length) why.push("also enabled: " + others.map(desc).join(", "));
      console.log("SP|FAIL|" + why.join("; ") + " (reinstall with scripts/install.sh claude)");
    }
    const ai = list.find(p => id(p) === "ai-sdlc@ai-sdlc" && p.enabled === true);
    const aiVer = ai ? String(ai.version || "").replace(/^v/, "") : "";
    if (!ai) console.log("AI|FAIL|ai-sdlc@ai-sdlc not enabled (install with scripts/install.sh claude)");
    else if (!av || aiVer !== av) console.log("AI|FAIL|ai-sdlc@ai-sdlc " + (ai.version || "unknown") + " enabled, expected " + (av || "unknown") + " (run: claude plugin marketplace update ai-sdlc && claude plugin update ai-sdlc@ai-sdlc)");
    else console.log("AI|PASS|ai-sdlc@ai-sdlc " + ai.version + " enabled");
  ' "$SP_VERSION" "${PLUGIN_VERSION#v}" <<<"$out")
  emit superpowers_single_pinned claude "$(sed -n 's/^SP|//p' <<<"$res")"
  emit ai_sdlc_installed claude "$(sed -n 's/^AI|//p' <<<"$res")"
}

check_antigravity() {
  local cli out res
  cli=$(find_cli "${AI_SDLC_AGY_CLI:-}" agy)
  if [ -z "$cli" ]; then
    report INFO superpowers_single_pinned "antigravity: agy CLI not found, skipped"
    report INFO ai_sdlc_installed "antigravity: agy CLI not found, skipped"
    return
  fi
  if ! out=$(cd "$PROJECT" && "$cli" plugin list --json 2>/dev/null); then
    report FAIL superpowers_single_pinned "antigravity: '$cli plugin list --json' failed"
    report FAIL ai_sdlc_installed "antigravity: '$cli plugin list --json' failed"
    return
  fi
  if [ "$HAVE_NODE" = 0 ]; then
    report FAIL superpowers_single_pinned "antigravity: node not found (needed to read plugin list JSON)"
    report FAIL ai_sdlc_installed "antigravity: node not found (needed to read plugin list JSON)"
    return
  fi
  # pinned = the one superpowers is enabled, version 7.0.2 and not installed from a marketplace
  # (local-path installs come from install.sh's clone of the v7.0.2 tag)
  res=$(node -e '
    let list; try { list = JSON.parse(require("fs").readFileSync(0, "utf8")); } catch (e) { list = null; }
    if (!Array.isArray(list)) { console.log("SP|ERR|plugin list output is not a JSON list"); console.log("AI|ERR|plugin list output is not a JSON list"); process.exit(0); }
    const v = process.argv[1], av = (process.argv[2] || "").replace(/^v/, ""), name = p => p.name || p.id || "";
    const isLocal = s => !s || s === "antigravity" || s === "local" || s.startsWith("local") || s.includes("/");
    const sp = list.filter(p => name(p).split("@")[0] === "superpowers" && p.enabled !== false);
    const desc = p => name(p) + " " + p.version + " from " + (p.source || "local");
    if (sp.length === 1 && String(sp[0].version) === v && isLocal(sp[0].source))
      console.log("SP|PASS|superpowers " + v + " from a local path (" + (sp[0].path || sp[0].source || "") + ")");
    else if (sp.length === 0) console.log("SP|FAIL|no enabled superpowers (install with scripts/install.sh antigravity)");
    else console.log("SP|FAIL|expected one superpowers " + v + " from a local path, found: " + sp.map(desc).join(", ") + " (reinstall with scripts/install.sh antigravity)");
    const ai = list.find(p => name(p) === "ai-sdlc" && p.enabled !== false);
    const aiVer = ai ? String(ai.version || "").replace(/^v/, "") : "";
    if (!ai) console.log("AI|FAIL|ai-sdlc not installed (install with scripts/install.sh antigravity)");
    else if (!av || aiVer !== av) console.log("AI|FAIL|ai-sdlc " + (ai.version || "unknown") + " enabled, expected " + (av || "unknown") + " (reinstall with scripts/install.sh antigravity)");
    else console.log("AI|PASS|ai-sdlc " + ai.version + " enabled");
  ' "$SP_VERSION" "${PLUGIN_VERSION#v}" <<<"$out")
  emit superpowers_single_pinned antigravity "$(sed -n 's/^SP|//p' <<<"$res")"
  emit ai_sdlc_installed antigravity "$(sed -n 's/^AI|//p' <<<"$res")"
}

check_opencode_spec() {
  local check="$1" name="$2" want="$3" out="$4" specs count match others
  specs=$(grep -oE "(^|[^[:alnum:]_-])${name}@[^[:space:]\"',)]+" <<<"$out" | sed -E "s/^[^${name:0:1}]//")
  count=$(grep -c . <<<"$specs" || true)
  match=$(grep -cxF -- "$want" <<<"$specs" || true)
  others=$(grep -vxF -- "$want" <<<"$specs" | grep . | sort -u | tr '\n' ' ')
  if [ "$count" = 1 ] && [ "$match" = 1 ]; then
    report PASS "$check" "opencode: $want"
  elif [ -n "$others" ]; then
    report FAIL "$check" "opencode: other $name specs: ${others% } (reinstall with scripts/install.sh opencode)"
  elif [ "$count" -gt 1 ]; then
    report FAIL "$check" "opencode: expected 1 $want, found $count (reinstall with scripts/install.sh opencode)"
  else
    report FAIL "$check" "opencode: $want not in plugin list (install with scripts/install.sh opencode)"
  fi
}

check_opencode() {
  local cli out ai_spec
  cli=$(find_cli "${AI_SDLC_OPENCODE_CLI:-}" opencode "$OPENCODE_APP_CLI")
  if [ -z "$cli" ]; then
    report INFO superpowers_single_pinned "opencode: OpenCode CLI not found, skipped"
    report INFO ai_sdlc_installed "opencode: OpenCode CLI not found, skipped"
    return
  fi
  if ! out=$(cd "$PROJECT" && "$cli" plugin list 2>/dev/null); then
    report FAIL superpowers_single_pinned "opencode: '$cli plugin list' failed"
    report FAIL ai_sdlc_installed "opencode: '$cli plugin list' failed"
    return
  fi
  check_opencode_spec superpowers_single_pinned superpowers "$SP_OPENCODE_SPEC" "$out"
  ai_spec="ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v${PLUGIN_VERSION#v}"
  check_opencode_spec ai_sdlc_installed ai-sdlc "$ai_spec" "$out"
}

check_codex() {
  local cli out mcp_out res cfg="$HOME/.codex/config.toml"
  cli=$(find_cli "${AI_SDLC_CODEX_CLI:-}" codex)
  if [ -z "$cli" ]; then
    report INFO superpowers_single_pinned "codex: Codex CLI not found, skipped"
    report INFO ai_sdlc_installed "codex: Codex CLI not found, skipped"
    report INFO figma_bridge_mcp "codex: Codex CLI not found, skipped"
    return
  fi
  if ! out=$(cd "$PROJECT" && "$cli" plugin list --marketplace ai-sdlc --json 2>/dev/null); then
    report FAIL superpowers_single_pinned "codex: '$cli plugin list --marketplace ai-sdlc --json' failed"
    report FAIL ai_sdlc_installed "codex: '$cli plugin list --marketplace ai-sdlc --json' failed"
    return
  fi
  if [ "$HAVE_NODE" = 0 ]; then
    report FAIL superpowers_single_pinned "codex: node not found (needed to read plugin list JSON)"
    report FAIL ai_sdlc_installed "codex: node not found (needed to read plugin list JSON)"
    return
  fi
  res=$(node -e '
    let parsed; try { parsed = JSON.parse(require("fs").readFileSync(0, "utf8")); } catch (e) { parsed = null; }
    const list = parsed && Array.isArray(parsed.installed) ? parsed.installed : null;
    if (!list) { console.log("SP|ERR|plugin list output is not a JSON object with installed[]"); console.log("AI|ERR|plugin list output is not a JSON object with installed[]"); process.exit(0); }
    const v = process.argv[1], av = (process.argv[2] || "").replace(/^v/, "");
    const id = p => p.pluginId || p.id || p.name || "";
    const name = p => p.name || id(p).split("@")[0];
    const on = p => p.installed !== false && p.enabled === true;
    const sp = list.filter(p => name(p) === "superpowers");
    const pinned = sp.find(p => id(p) === "superpowers@ai-sdlc" && on(p) && String(p.version || "").replace(/^v/, "") === v);
    const others = sp.filter(p => id(p) !== "superpowers@ai-sdlc" && on(p));
    const desc = p => id(p) + " " + (p.version || "unknown");
    if (pinned && others.length === 0) console.log("SP|PASS|superpowers@ai-sdlc " + v + " enabled, no other superpowers enabled");
    else {
      const why = [];
      if (!pinned) why.push("superpowers@ai-sdlc " + v + " not enabled" + (sp.length ? " (installed: " + sp.map(desc).join(", ") + ")" : ""));
      if (others.length) why.push("also enabled: " + others.map(desc).join(", "));
      console.log("SP|FAIL|" + why.join("; ") + " (reinstall with scripts/install.sh codex)");
    }
    const ai = list.find(p => id(p) === "ai-sdlc@ai-sdlc" && on(p));
    const aiVer = ai ? String(ai.version || "").replace(/^v/, "") : "";
    if (!ai) console.log("AI|FAIL|ai-sdlc@ai-sdlc not enabled (install with scripts/install.sh codex)");
    else if (!av || aiVer !== av) console.log("AI|FAIL|ai-sdlc@ai-sdlc " + (ai.version || "unknown") + " enabled, expected " + (av || "unknown") + " (run: codex plugin marketplace upgrade ai-sdlc && codex plugin add ai-sdlc@ai-sdlc)");
    else console.log("AI|PASS|ai-sdlc@ai-sdlc " + ai.version + " enabled");
  ' "$SP_VERSION" "${PLUGIN_VERSION#v}" <<<"$out")
  emit superpowers_single_pinned codex "$(sed -n 's/^SP|//p' <<<"$res")"
  emit ai_sdlc_installed codex "$(sed -n 's/^AI|//p' <<<"$res")"
  if ! mcp_out=$(cd "$PROJECT" && "$cli" mcp list --json 2>/dev/null); then
    report FAIL figma_bridge_mcp "codex: '$cli mcp list --json' failed"
  else
    res=$(node -e '
      let list; try { list = JSON.parse(require("fs").readFileSync(0, "utf8")); } catch (e) { list = null; }
      if (!Array.isArray(list)) { console.log("ERR|mcp list output is not a JSON array"); process.exit(0); }
      const fb = list.find(s => s && s.name === "figma-bridge" && s.enabled !== false);
      if (fb) console.log("PASS|figma-bridge enabled");
      else console.log("FAIL|figma-bridge MCP not enabled (run scripts/install.sh codex)");
    ' <<<"$mcp_out")
    emit figma_bridge_mcp codex "$res"
  fi
  if [ -f "$cfg" ] && grep -qE '^[[:space:]]*multi_agent[[:space:]]*=[[:space:]]*true' "$cfg"; then
    report INFO codex_multi_agent "multi_agent = true in $cfg"
  else
    report INFO codex_multi_agent "multi_agent = true not set in $cfg (add [features] multi_agent = true for subagent dispatch)"
  fi
}

for t in claude antigravity opencode codex; do
  if [ -z "$TOOL" ] || [ "$TOOL" = "$t" ]; then "check_$t"; fi
done

for t in node adb emulator; do
  p=$(command -v "$t" 2>/dev/null)
  if [ "$t" = node ]; then need="the QA report, workflow tracker, and dashboard"; else need="Android device checks"; fi
  if [ -n "$p" ]; then report INFO "$t" "$p"; else report INFO "$t" "not found on PATH (needed only for $need)"; fi
done

exit "$FAILED"
