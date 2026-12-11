#!/usr/bin/env bash
# ai-sdlc install: sets up ai-sdlc and superpowers pinned at 7.0.2 in each AI tool (design section 5.5).
#
# Usage: install.sh [--dry-run] [--yes] <claude|opencode|antigravity|all>
#   --dry-run  print every step's command ("+ <command>", one per line) as if nothing were installed;
#              runs no command that changes anything
#   --yes      do not ask; without it every change asks [y/N] on the terminal (no terminal: exit 2)
#   all        claude, then opencode, then antigravity; a tool whose CLI is not found is skipped
#
# Steps (each one checks first and prints "skip <step>: already done" when it is in place):
#   claude       marketplace add Abhi258054444/Ai-SDLC; install ai-sdlc@ai-sdlc and superpowers@ai-sdlc
#                (user scope); disable superpowers@claude-plugins-official (replaces the official
#                superpowers for every project of this user)
#   opencode     plugin add superpowers@git+...superpowers.git#v7.0.2 and ai-sdlc@git+...Ai-SDLC.git#v<version>
#                (global config); other superpowers / ai-sdlc specs are removed first
#   antigravity  clone superpowers v7.0.2 and ai-sdlc v<version> into ~/.ai-sdlc/vendor/, replace any other
#                superpowers with the clone, install the ai-sdlc clone
# <version> is read from .claude-plugin/plugin.json. Afterwards `doctor.sh --tool <name>` should pass.
# Exit: 0 done, 1 a step failed, was declined or a requested tool is missing, 2 usage error / no terminal.
#
# Tool CLIs: found on PATH (OpenCode also at /Applications/OpenCode.app/Contents/Resources/opencode-cli).
# Environment overrides (used instead of the lookup when set; a path that is not executable = tool absent):
#   AI_SDLC_CLAUDE_CLI    Claude Code CLI   (default: claude on PATH)
#   AI_SDLC_AGY_CLI       Antigravity CLI   (default: agy on PATH)
#   AI_SDLC_OPENCODE_CLI  OpenCode CLI      (default: opencode on PATH, else the OpenCode.app CLI)
#   AI_SDLC_SUPERPOWERS_SHA  commit the superpowers clone must be at (default: the v7.0.2 commit; tests only)

PLUGIN_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SP_VERSION="7.0.2"
SP_TAG="v$SP_VERSION"
SP_SHA="${AI_SDLC_SUPERPOWERS_SHA:-22f0b463e7a5e579904dd6211a520321035526f7}"
SP_GIT="https://github.com/obra/superpowers.git"
AI_GIT="https://github.com/Abhi258054444/Ai-SDLC.git"
AI_REPO="Abhi258054444/Ai-SDLC"
SP_OPENCODE_SPEC="superpowers@git+$SP_GIT#$SP_TAG"
OPENCODE_APP_CLI="/Applications/OpenCode.app/Contents/Resources/opencode-cli"

DRY_RUN=0
YES=0
TARGET=""
usage_error() { echo "error: $1" >&2; echo "usage: install.sh [--dry-run] [--yes] <claude|opencode|antigravity|all>" >&2; exit 2; }
while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --yes|-y) YES=1 ;;
    -h|--help) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    claude|opencode|antigravity|all) [ -z "$TARGET" ] || usage_error "only one tool"; TARGET="$1" ;;
    -*) usage_error "unknown option $1" ;;
    *) usage_error "unknown tool '$1'" ;;
  esac
  shift
done
[ -n "$TARGET" ] || usage_error "name a tool"

AI_VERSION=$(sed -nE 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' \
  "$PLUGIN_DIR/.claude-plugin/plugin.json" 2>/dev/null | head -1)
AI_VERSION="${AI_VERSION#v}"
[ -n "$AI_VERSION" ] || { echo "error: cannot read version from $PLUGIN_DIR/.claude-plugin/plugin.json" >&2; exit 1; }
AI_TAG="v$AI_VERSION"
AI_OPENCODE_SPEC="ai-sdlc@git+$AI_GIT#$AI_TAG"
VENDOR="$HOME/.ai-sdlc/vendor"
SP_VENDOR="$VENDOR/superpowers-$SP_VERSION"
AI_VENDOR="$VENDOR/ai-sdlc-$AI_VERSION"

if [ "$DRY_RUN" = 0 ] && [ "$YES" = 0 ] && [ ! -t 0 ]; then
  echo "error: stdin is not a terminal, so steps cannot be confirmed; rerun with --yes or --dry-run" >&2
  exit 2
fi
if [ "$DRY_RUN" = 0 ] && ! command -v node >/dev/null 2>&1; then
  echo "error: node not found (needed to read the tools' plugin lists)" >&2
  exit 1
fi

FAILED=0
# find_cli <override-value> <name> [fallback-path]: prints the CLI path, or nothing when absent (as doctor.sh)
find_cli() {
  if [ -n "$1" ]; then
    [ -x "$1" ] && echo "$1"
    return 0
  fi
  local p; p=$(command -v "$2" 2>/dev/null)
  if [ -n "$p" ]; then echo "$p"; elif [ -n "${3:-}" ] && [ -x "$3" ]; then echo "$3"; fi
  return 0
}

# step <name> <why> <display-word> <cli> <args...>: prints the change and "+ <display-word> <args>", asks unless
# --yes, runs "<cli> <args>". Returns 1 (and marks the run failed) when declined or the command fails.
step() {
  local name="$1" why="$2" word="$3" cli="$4"; shift 4
  local shown="$word" a
  for a in "$@"; do
    # plain words as-is ("#" inside a word is not a comment); anything else single-quoted
    if [[ "$a" =~ ^[A-Za-z0-9@%+=:,./_#~-]+$ ]]; then shown="$shown $a"
    else shown="$shown '$(printf '%s' "$a" | sed "s/'/'\\\\''/g")'"; fi
  done
  echo "$name: $why"
  echo "+ $shown"
  [ "$DRY_RUN" = 1 ] && return 0
  if [ "$YES" = 0 ]; then
    local answer=""
    printf 'Run this? [y/N] '
    read -r answer
    case "$answer" in
      y|Y|yes|YES) ;;
      *) echo "declined $name"; FAILED=1; return 1 ;;
    esac
  fi
  if "$cli" "$@"; then return 0; fi
  echo "FAIL $name: command exited non-zero"
  FAILED=1
  return 1
}
skip() { echo "skip $1: already done"; }

# ---- Claude Code ----
install_claude() {
  local cli="" mkt="" list="" state
  echo "== Claude Code"
  if [ "$DRY_RUN" = 0 ]; then
    cli=$(find_cli "${AI_SDLC_CLAUDE_CLI:-}" claude)
    [ -n "$cli" ] || { echo "Claude Code CLI not found"; return 2; }
    # run from $HOME so a project's own settings do not change what "enabled" means
    mkt=$(cd "$HOME" && "$cli" plugin marketplace list --json 2>/dev/null) \
      || { echo "FAIL claude: plugin marketplace list failed"; FAILED=1; return 1; }
    list=$(cd "$HOME" && "$cli" plugin list --json 2>/dev/null) \
      || { echo "FAIL claude: plugin list failed"; FAILED=1; return 1; }
    # state lines: MKT yes|no; <id> absent|enabled|disabled (user scope); OFFICIAL enabled|other
    state=$(node -e '
      const parse = s => { try { const j = JSON.parse(s); return Array.isArray(j) ? j : null; } catch (e) { return null; } };
      const mkt = parse(process.argv[1]), list = parse(process.argv[2]);
      if (!mkt || !list) { console.log("ERR"); process.exit(0); }
      console.log("MKT " + (mkt.some(m => m.name === "ai-sdlc") ? "yes" : "no"));
      const id = p => p.id || p.name || "";
      for (const want of ["ai-sdlc@ai-sdlc", "superpowers@ai-sdlc"]) {
        const p = list.find(p => id(p) === want && (p.scope || "user") === "user");
        console.log(want + " " + (!p ? "absent" : p.enabled === true ? "enabled" : "disabled"));
      }
      const off = list.find(p => id(p) === "superpowers@claude-plugins-official" && (p.scope || "user") === "user");
      console.log("OFFICIAL " + (off && off.enabled === true ? "enabled" : "other"));
      for (const p of list) if (id(p).split("@")[0] === "superpowers" && id(p) !== "superpowers@ai-sdlc"
          && p.scope && p.scope !== "user" && p.enabled === true)
        console.log("NOTE " + id(p) + " is enabled at " + p.scope + " scope" + (p.projectPath ? " in " + p.projectPath : "") + "; disable it there");
    ' "$mkt" "$list")
    [ "$state" != ERR ] || { echo "FAIL claude: plugin lists are not JSON lists"; FAILED=1; return 1; }
  else
    state=$'MKT no\nai-sdlc@ai-sdlc absent\nsuperpowers@ai-sdlc absent\nOFFICIAL enabled'
  fi
  if grep -qx 'MKT yes' <<<"$state"; then skip "claude marketplace add"; else
    step "claude marketplace add" "add the ai-sdlc marketplace (GitHub $AI_REPO) to your user settings" \
      claude "$cli" plugin marketplace add "$AI_REPO" || return 1
  fi
  local p
  for p in ai-sdlc@ai-sdlc superpowers@ai-sdlc; do
    case "$(sed -n "s/^$p //p" <<<"$state")" in
      enabled) skip "claude install $p" ;;
      disabled) step "claude enable $p" "enable $p at user scope" claude "$cli" plugin enable --scope user "$p" || return 1 ;;
      *) step "claude install $p" "install $p at user scope" claude "$cli" plugin install "$p" || return 1 ;;
    esac
  done
  if grep -qx 'OFFICIAL enabled' <<<"$state"; then
    step "claude disable official superpowers" \
      "replaces the official superpowers with the pinned $SP_VERSION for every project of this user" \
      claude "$cli" plugin disable superpowers@claude-plugins-official || return 1
  else
    skip "claude disable official superpowers"
  fi
  sed -n 's/^NOTE /note: /p' <<<"$state"
  return 0
}

# ---- OpenCode ----
install_opencode() {
  local cli="" list="" spec
  echo "== OpenCode"
  if [ "$DRY_RUN" = 0 ]; then
    cli=$(find_cli "${AI_SDLC_OPENCODE_CLI:-}" opencode "$OPENCODE_APP_CLI")
    [ -n "$cli" ] || { echo "OpenCode CLI not found"; return 2; }
    echo "(opencode = $cli)"
    list=$(cd "$HOME" && "$cli" plugin list 2>/dev/null) || { echo "FAIL opencode: plugin list failed"; FAILED=1; return 1; }
    # other pins of the same plugins would leave two superpowers / two ai-sdlc active: remove them first
    for spec in $(grep -oE '(superpowers|ai-sdlc)@[^[:space:]]+' <<<"$list" \
        | grep -vxF -e "$SP_OPENCODE_SPEC" -e "$AI_OPENCODE_SPEC" | sort -u); do
      step "opencode remove $spec" "remove $spec from the global OpenCode config (replaced by the pinned spec)" \
        opencode "$cli" plugin remove "$spec" || return 1
    done
  fi
  for spec in "$SP_OPENCODE_SPEC" "$AI_OPENCODE_SPEC"; do
    if [ "$DRY_RUN" = 0 ] && grep -qF -- "$spec" <<<"$list"; then skip "opencode add ${spec%%@*}"; else
      step "opencode add ${spec%%@*}" "install $spec and add it to the global OpenCode config" \
        opencode "$cli" plugin add "$spec" || return 1
    fi
  done
  return 0
}

# ---- Antigravity ----
# vendor_state <dir> <tag> [sha]: ok (a clone whose HEAD carries <tag>, and is <sha> when given), absent, or other
vendor_state() {
  [ -e "$1" ] || { echo absent; return; }
  if git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1 && git -C "$1" tag --points-at HEAD | grep -qxF "$2" \
      && { [ -z "${3:-}" ] || [ "$(git -C "$1" rev-parse HEAD)" = "$3" ]; }
  then echo ok; else echo other; fi
}

# vendor_clone <label> <url> <tag> <dir> [sha]
vendor_clone() {
  local label="$1" url="$2" tag="$3" dir="$4" sha="${5:-}" s=absent
  [ "$DRY_RUN" = 1 ] || s=$(vendor_state "$dir" "$tag" "$sha")
  case "$s" in
    ok) skip "git clone $label" ;;
    other) echo "FAIL git clone $label: $dir exists but is not a clone at $tag${sha:+ ($sha)}; move it away and rerun"
      FAILED=1; return 1 ;;
    *) step "git clone $label" "clone $label $tag into $dir" git git clone --branch "$tag" --depth 1 "$url" "$dir" || return 1
      if [ "$DRY_RUN" = 0 ] && [ "$(vendor_state "$dir" "$tag" "$sha")" != ok ]; then
        echo "FAIL git clone $label: $dir is not at $tag${sha:+ ($sha)} after cloning (tag moved?)"; FAILED=1; return 1
      fi ;;
  esac
}

install_antigravity() {
  local cli="" list="" state
  echo "== Antigravity"
  if [ "$DRY_RUN" = 0 ]; then
    cli=$(find_cli "${AI_SDLC_AGY_CLI:-}" agy)
    [ -n "$cli" ] || { echo "agy CLI not found"; return 2; }
    list=$(cd "$HOME" && "$cli" plugin list --json 2>/dev/null) || { echo "FAIL antigravity: plugin list failed"; FAILED=1; return 1; }
    # SP pinned|other|absent (pinned = one enabled superpowers, version 7.0.2, local source — as doctor.sh);
    # AI current|other|absent
    state=$(node -e '
      let list; try { list = JSON.parse(process.argv[1]); } catch (e) { list = null; }
      if (!Array.isArray(list)) { console.log("ERR"); process.exit(0); }
      const v = process.argv[2], av = process.argv[3], name = p => p.name || p.id || "";
      const isLocal = s => !s || s === "local" || s.startsWith("local") || s.includes("/");
      const sp = list.filter(p => name(p).split("@")[0] === "superpowers");
      const on = sp.filter(p => p.enabled !== false);
      console.log("SP " + (sp.length === 0 ? "absent"
        : sp.length === 1 && on.length === 1 && String(on[0].version) === v && isLocal(on[0].source) ? "pinned" : "other"));
      const ai = list.filter(p => name(p) === "ai-sdlc");
      console.log("AI " + (ai.length === 0 ? "absent"
        : ai.length === 1 && ai[0].enabled !== false && String(ai[0].version) === av ? "current" : "other"));
    ' "$list" "$SP_VERSION" "$AI_VERSION")
    [ "$state" != ERR ] || { echo "FAIL antigravity: plugin list is not a JSON list"; FAILED=1; return 1; }
  else
    state=$'SP other\nAI absent'
  fi
  if [ "$DRY_RUN" = 0 ] && [ ! -d "$VENDOR" ]; then mkdir -p "$VENDOR" || { FAILED=1; return 1; }; fi
  vendor_clone superpowers "$SP_GIT" "$SP_TAG" "$SP_VENDOR" "$SP_SHA" || return 1
  case "$(sed -n 's/^SP //p' <<<"$state")" in
    pinned) skip "agy install superpowers" ;;
    other)
      step "agy uninstall superpowers" "remove the installed superpowers (not the pinned $SP_VERSION clone)" \
        agy "$cli" plugin uninstall superpowers || return 1
      step "agy install superpowers" "install superpowers $SP_VERSION from $SP_VENDOR" \
        agy "$cli" plugin install "$SP_VENDOR" || return 1 ;;
    *) step "agy install superpowers" "install superpowers $SP_VERSION from $SP_VENDOR" \
        agy "$cli" plugin install "$SP_VENDOR" || return 1 ;;
  esac
  vendor_clone ai-sdlc "$AI_GIT" "$AI_TAG" "$AI_VENDOR" || return 1
  case "$(sed -n 's/^AI //p' <<<"$state")" in
    current) skip "agy install ai-sdlc" ;;
    other)
      step "agy uninstall ai-sdlc" "remove the installed ai-sdlc (not $AI_VERSION)" agy "$cli" plugin uninstall ai-sdlc || return 1
      step "agy install ai-sdlc" "install ai-sdlc $AI_VERSION from $AI_VENDOR" agy "$cli" plugin install "$AI_VENDOR" || return 1 ;;
    *) step "agy install ai-sdlc" "install ai-sdlc $AI_VERSION from $AI_VENDOR" agy "$cli" plugin install "$AI_VENDOR" || return 1 ;;
  esac
  return 0
}

[ "$DRY_RUN" = 1 ] && echo "dry run: printing commands only, nothing is changed"
if [ "$TARGET" = all ]; then TOOLS="claude opencode antigravity"; else TOOLS="$TARGET"; fi
for t in $TOOLS; do
  "install_$t"; rc=$?
  if [ "$rc" = 2 ]; then
    if [ "$TARGET" = all ]; then echo "skip $t: CLI not found"; else FAILED=1; fi
  elif [ "$rc" != 0 ]; then
    echo "stopped $t: remaining steps for $t not run"
  fi
done
if [ "$FAILED" = 0 ]; then
  [ "$DRY_RUN" = 1 ] || echo "done; check with: $PLUGIN_DIR/scripts/doctor.sh --tool <name> (run inside a project)"
  exit 0
fi
echo "incomplete: see the lines above"
exit 1
