#!/usr/bin/env bash
# ai-sdlc install: sets up ai-sdlc and superpowers pinned at 7.0.2 in each AI tool (design section 5.5).
#
# Usage: install.sh [--dry-run] [--yes] <claude|opencode|antigravity|codex|all>
#   --dry-run  print every step's command ("+ <command>", one per line) as if nothing were installed;
#              runs no command that changes anything
#   --yes      do not ask; without it every change asks [y/N] on the terminal (no terminal: exit 2)
#   all        claude, then opencode, then antigravity, then codex; a tool whose CLI is not found is skipped
#
# Steps (each one checks first and prints "skip <step>: already done" when it is in place); tool commands run
# from $HOME:
#   claude       marketplace add Abhi258054444/Ai-SDLC; install ai-sdlc@ai-sdlc and superpowers@ai-sdlc
#                (user scope); disable superpowers@claude-plugins-official (replaces the official
#                superpowers for every project of this user)
#   opencode     plugin add superpowers@git+...superpowers.git#v7.0.2 and ai-sdlc@git+...Ai-SDLC.git#v<version>
#                (global config); obra/superpowers at another ref and ai-sdlc at another version are removed first
#   antigravity  clone superpowers v7.0.2 and ai-sdlc v<version> into ~/.ai-sdlc/vendor/, replace a marketplace
#                superpowers with the clone, install the ai-sdlc clone (another ai-sdlc version is replaced)
#   codex        plugin marketplace add Abhi258054444/Ai-SDLC; plugin add ai-sdlc@ai-sdlc and superpowers@ai-sdlc;
#                mcp add figma-bridge -- npx -y @gethopp/figma-mcp-bridge
# Removed automatically: only the entries named above. Any other superpowers (forks, other marketplaces, a local
# copy at another version, disabled duplicates) is reported as "FAIL <tool>: <entry> is installed; remove it
# yourself and rerun" and that tool is left unchanged; in Claude Code and Codex another enabled superpowers is a "note:".
# <version> is read from .claude-plugin/plugin.json. Afterwards `doctor.sh --tool <name>` should pass.
# Exit: 0 done, 1 a step failed, was declined or a requested tool is missing, 2 usage error / no terminal.
#
# Tool CLIs: found on PATH (OpenCode also at /Applications/OpenCode.app/Contents/Resources/opencode-cli).
# Environment overrides (used instead of the lookup when set; a path that is not executable = tool absent):
#   AI_SDLC_CLAUDE_CLI    Claude Code CLI   (default: claude on PATH)
#   AI_SDLC_AGY_CLI       Antigravity CLI   (default: agy on PATH)
#   AI_SDLC_OPENCODE_CLI  OpenCode CLI      (default: opencode on PATH, else the OpenCode.app CLI)
#   AI_SDLC_CODEX_CLI     Codex CLI         (default: codex on PATH)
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
usage_error() { echo "error: $1" >&2; echo "usage: install.sh [--dry-run] [--yes] <claude|opencode|antigravity|codex|all>" >&2; exit 2; }
while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --yes|-y) YES=1 ;;
    -h|--help) sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    claude|opencode|antigravity|codex|all) [ -z "$TARGET" ] || usage_error "only one tool"; TARGET="$1" ;;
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
  # from $HOME: a CLI that auto-detects scope from the working directory must not pick a project's settings
  if (cd "$HOME" && "$cli" "$@"); then return 0; fi
  echo "FAIL $name: command exited non-zero"
  FAILED=1
  return 1
}
skip() { echo "skip $1: already done"; }
# need_node <tool>: node reads the JSON plugin lists of Claude Code and Antigravity
need_node() {
  command -v node >/dev/null 2>&1 && return 0
  echo "FAIL $1: node not found (needed to read the plugin list JSON)"; FAILED=1; return 1
}
# foreign <tool> <entry>: an install this script does not own; reported, never touched
foreign() { echo "FAIL $1: $2 is installed; remove it yourself and rerun"; FAILED=1; }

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
    need_node claude || return 1
    # state lines: MKT yes|no; <id> absent|enabled|disabled|wrong <version> (user scope); OFFICIAL enabled|other;
    # NOTE <text> for any other enabled superpowers (any scope; the user-scope official one is disabled below)
    state=$(node -e '
      const parse = s => { try { const j = JSON.parse(s); return Array.isArray(j) ? j : null; } catch (e) { return null; } };
      const mkt = parse(process.argv[1]), list = parse(process.argv[2]), v = process.argv[3], av = process.argv[4].replace(/^v/, "");
      if (!mkt || !list) { console.log("ERR"); process.exit(0); }
      console.log("MKT " + (mkt.some(m => m.name === "ai-sdlc") ? "yes" : "no"));
      const id = p => p.id || p.name || "", scope = p => p.scope || "user";
      const on = p => p.enabled === true || p.projectEnabled === true;
      for (const [want, exp] of [["ai-sdlc@ai-sdlc", av], ["superpowers@ai-sdlc", v]]) {
        const p = list.find(p => id(p) === want && scope(p) === "user");
        if (p && String(p.version || "").replace(/^v/, "") !== exp) console.log(want + " wrong " + p.version);
        else console.log(want + " " + (!p ? "absent" : p.enabled === true ? "enabled" : "disabled"));
      }
      const isOfficialUser = p => id(p) === "superpowers@claude-plugins-official" && scope(p) === "user";
      const off = list.find(isOfficialUser);
      console.log("OFFICIAL " + (off && off.enabled === true ? "enabled" : "other"));
      for (const p of list) if (id(p).split("@")[0] === "superpowers" && id(p) !== "superpowers@ai-sdlc" && !isOfficialUser(p) && on(p))
        console.log("NOTE " + id(p) + " " + p.version + " is enabled at " + scope(p) + " scope"
          + (p.projectPath ? " in " + p.projectPath : "") + "; disable it there (two superpowers would be active)");
    ' "$mkt" "$list" "$SP_VERSION" "$AI_VERSION")
    [ "$state" != ERR ] || { echo "FAIL claude: plugin lists are not JSON lists"; FAILED=1; return 1; }
  else
    state=$'MKT no\nai-sdlc@ai-sdlc absent\nsuperpowers@ai-sdlc absent\nOFFICIAL enabled'
  fi
  if grep -qx 'MKT yes' <<<"$state"; then skip "claude marketplace add"; else
    step "claude marketplace add" "add the ai-sdlc marketplace (GitHub $AI_REPO) to your user settings" \
      claude "$cli" plugin marketplace add "$AI_REPO" || return 1
  fi
  local p want_ver
  for p in ai-sdlc@ai-sdlc superpowers@ai-sdlc; do
    want_ver="$SP_VERSION"
    [ "$p" = "ai-sdlc@ai-sdlc" ] && want_ver="$AI_VERSION"
    case "$(sed -n "s/^$p //p" <<<"$state")" in
      enabled) skip "claude install $p" ;;
      wrong\ *) echo "FAIL claude: $p $(sed -n "s/^$p wrong //p" <<<"$state") is installed, not $want_ver;" \
        "run: claude plugin marketplace update ai-sdlc && claude plugin update $p"; FAILED=1 ;;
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
  if grep -q '^NOTE ' <<<"$state"; then sed -n 's/^NOTE /note: /p' <<<"$state"; FAILED=1; fi
  return 0
}

# ---- OpenCode ----
install_opencode() {
  local cli="" list="" spec all_specs="" remaining_specs=""
  local -a removed=()
  echo "== OpenCode"
  if [ "$DRY_RUN" = 0 ]; then
    cli=$(find_cli "${AI_SDLC_OPENCODE_CLI:-}" opencode "$OPENCODE_APP_CLI")
    [ -n "$cli" ] || { echo "OpenCode CLI not found"; return 2; }
    echo "(opencode = $cli)"
    list=$(cd "$HOME" && "$cli" plugin list 2>/dev/null) || { echo "FAIL opencode: plugin list failed"; FAILED=1; return 1; }
    # other specs of the same plugins would leave two superpowers / two ai-sdlc active. Removed here only:
    # obra/superpowers at another ref, and ai-sdlc at another version; anything else is reported, not touched.
    local specs remove="" bad=0
    all_specs=$(grep -oE '(^|[^[:alnum:]_-])(superpowers|ai-sdlc)@[^[:space:]"'\'',)]+' <<<"$list" | sed -E 's/^[^sa]//')
    specs=$(grep -vxF -e "$SP_OPENCODE_SPEC" -e "$AI_OPENCODE_SPEC" <<<"$all_specs" | grep . | sort -u)
    for spec in $specs; do
      if [[ "$spec" =~ ^superpowers@git\+https://github\.com/obra/superpowers(\.git)?(#.*)?$ ]] \
          || [[ "$spec" =~ ^ai-sdlc@git\+https://github\.com/Abhi258054444/Ai-SDLC(\.git)?(#.*)?$ ]]; then
        remove="$remove $spec"
      else
        foreign opencode "$spec"; bad=1
      fi
    done
    [ "$bad" = 0 ] || return 1
    for spec in $remove; do
      step "opencode remove $spec" "remove $spec from the global OpenCode config (replaced by the pinned spec)" \
        opencode "$cli" plugin remove "$spec" || return 1
      removed+=("$spec")
    done
    remaining_specs="$all_specs"
    if [ "${#removed[@]}" -gt 0 ]; then
      for spec in "${removed[@]}"; do
        remaining_specs=$(grep -vxF -- "$spec" <<<"$remaining_specs" || true)
      done
    fi
  fi
  for spec in "$SP_OPENCODE_SPEC" "$AI_OPENCODE_SPEC"; do
    if [ "$DRY_RUN" = 0 ] && grep -qxF -- "$spec" <<<"$remaining_specs"; then skip "opencode add ${spec%%@*}"; else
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
    need_node antigravity || return 1
    # SP pinned|market|absent (pinned = one enabled superpowers, version 7.0.2, local source — as doctor.sh;
    # market = only marketplace copies, which are replaced); AI current|other|absent; FOREIGN <entry> otherwise
    state=$(node -e '
      let list; try { list = JSON.parse(process.argv[1]); } catch (e) { list = null; }
      if (!Array.isArray(list)) { console.log("ERR"); process.exit(0); }
      const v = process.argv[2], av = process.argv[3], name = p => p.name || p.id || "";
      const isLocal = s => !s || s === "antigravity" || s === "local" || s.startsWith("local") || s.includes("/");
      const desc = p => name(p) + " " + p.version + " from " + (p.source || "local") + (p.enabled === false ? " (disabled)" : "");
      const sp = list.filter(p => name(p).split("@")[0] === "superpowers");
      const pinned = sp.filter(p => p.enabled !== false && String(p.version) === v && isLocal(p.source));
      const market = sp.filter(p => !isLocal(p.source));
      const foreign = sp.filter(p => isLocal(p.source) && !pinned.includes(p));
      if (pinned.length > 1) foreign.push(...pinned.slice(1));
      for (const p of foreign) console.log("FOREIGN " + desc(p));
      if (market.some(p => name(p) !== "superpowers")) for (const p of market) if (name(p) !== "superpowers") console.log("FOREIGN " + desc(p));
      console.log("SP " + (sp.length === 0 ? "absent" : pinned.length && !market.length ? "pinned" : market.length && !pinned.length ? "market" : "mixed"));
      const ai = list.filter(p => name(p) === "ai-sdlc");
      console.log("AI " + (ai.length === 0 ? "absent"
        : ai.length === 1 && ai[0].enabled !== false && String(ai[0].version) === av ? "current" : "other"));
    ' "$list" "$SP_VERSION" "$AI_VERSION")
    [ "$state" != ERR ] || { echo "FAIL antigravity: plugin list is not a JSON list"; FAILED=1; return 1; }
    if grep -q '^FOREIGN ' <<<"$state"; then
      local e; while IFS= read -r e; do foreign antigravity "$e"; done < <(sed -n 's/^FOREIGN //p' <<<"$state")
      return 1
    fi
  else
    state=$'SP market\nAI absent'
  fi
  vendor_clone superpowers "$SP_GIT" "$SP_TAG" "$SP_VENDOR" "$SP_SHA" || return 1
  case "$(sed -n 's/^SP //p' <<<"$state")" in
    pinned) skip "agy install superpowers" ;;
    market|mixed)
      # mixed = pinned local copy plus a marketplace copy under the same name: uninstall, then reinstall the clone
      step "agy uninstall superpowers" "remove the marketplace superpowers (replaced by the pinned $SP_VERSION clone)" \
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

# ---- Codex ----
install_codex() {
  local cli="" mkt="" list="" mcp_list="" state
  echo "== Codex"
  if [ "$DRY_RUN" = 0 ]; then
    cli=$(find_cli "${AI_SDLC_CODEX_CLI:-}" codex)
    [ -n "$cli" ] || { echo "Codex CLI not found"; return 2; }
    mkt=$(cd "$HOME" && "$cli" plugin marketplace list --json 2>/dev/null) \
      || { echo "FAIL codex: plugin marketplace list failed"; FAILED=1; return 1; }
    list=$(cd "$HOME" && "$cli" plugin list --marketplace ai-sdlc --json 2>/dev/null) \
      || { echo "FAIL codex: plugin list failed"; FAILED=1; return 1; }
    mcp_list=$(cd "$HOME" && "$cli" mcp list --json 2>/dev/null) \
      || { echo "FAIL codex: mcp list failed"; FAILED=1; return 1; }
    need_node codex || return 1
    state=$(node -e '
      const parseObj = (s, key) => { try { const j = JSON.parse(s); return j && Array.isArray(j[key]) ? j[key] : null; } catch (e) { return null; } };
      const parseArr = s => { try { const j = JSON.parse(s); return Array.isArray(j) ? j : null; } catch (e) { return null; } };
      const mkt = parseObj(process.argv[1], "marketplaces"), list = parseObj(process.argv[2], "installed"), mcp = parseArr(process.argv[3]);
      const v = process.argv[4], av = process.argv[5].replace(/^v/, "");
      if (!mkt || !list || !mcp) { console.log("ERR"); process.exit(0); }
      console.log("MKT " + (mkt.some(m => m.name === "ai-sdlc") ? "yes" : "no"));
      console.log("FIGMA_BRIDGE " + (mcp.some(s => s && s.name === "figma-bridge" && s.enabled !== false) ? "yes" : "no"));
      const id = p => p.pluginId || p.id || p.name || "";
      const on = p => p.installed !== false && p.enabled === true;
      for (const [want, exp] of [["ai-sdlc@ai-sdlc", av], ["superpowers@ai-sdlc", v]]) {
        const p = list.find(p => id(p) === want && p.installed !== false);
        if (p && String(p.version || "").replace(/^v/, "") !== exp) console.log(want + " wrong " + p.version);
        else console.log(want + " " + (!p ? "absent" : p.enabled === true ? "enabled" : "disabled"));
      }
      for (const p of list) {
        const name = (p.name || id(p).split("@")[0]);
        if (name === "superpowers" && id(p) !== "superpowers@ai-sdlc" && on(p))
          console.log("NOTE " + id(p) + " " + (p.version || "unknown") + " is enabled; remove it with codex plugin remove " + id(p));
      }
    ' "$mkt" "$list" "$mcp_list" "$SP_VERSION" "$AI_VERSION")
    [ "$state" != ERR ] || { echo "FAIL codex: plugin or MCP lists are not expected JSON"; FAILED=1; return 1; }
  else
    state=$'MKT no\nFIGMA_BRIDGE no\nai-sdlc@ai-sdlc absent\nsuperpowers@ai-sdlc absent'
  fi
  if grep -qx 'MKT yes' <<<"$state"; then skip "codex marketplace add"; else
    step "codex marketplace add" "add the ai-sdlc marketplace (GitHub $AI_REPO) to your Codex config" \
      codex "$cli" plugin marketplace add "$AI_REPO" || return 1
  fi
  local p want_ver
  for p in ai-sdlc@ai-sdlc superpowers@ai-sdlc; do
    want_ver="$SP_VERSION"
    [ "$p" = "ai-sdlc@ai-sdlc" ] && want_ver="$AI_VERSION"
    case "$(sed -n "s/^$p //p" <<<"$state")" in
      enabled) skip "codex install $p" ;;
      wrong\ *) echo "FAIL codex: $p $(sed -n "s/^$p wrong //p" <<<"$state") is installed, not $want_ver;" \
        "run: codex plugin marketplace upgrade ai-sdlc && codex plugin add $p"; FAILED=1 ;;
      *) step "codex install $p" "install $p from the ai-sdlc marketplace" codex "$cli" plugin add "$p" || return 1 ;;
    esac
  done
  if grep -qx 'FIGMA_BRIDGE yes' <<<"$state"; then skip "codex mcp add figma-bridge"; else
    step "codex mcp add figma-bridge" "add the figma-bridge MCP server to your Codex config" \
      codex "$cli" mcp add figma-bridge -- npx -y @gethopp/figma-mcp-bridge || return 1
  fi
  if grep -q '^NOTE ' <<<"$state"; then sed -n 's/^NOTE /note: /p' <<<"$state"; FAILED=1; fi
  return 0
}

install_cli() {
  local bin_dir="$HOME/.local/bin"
  local link_path="$bin_dir/ai-sdlc"
  local target="$PLUGIN_DIR/scripts/ai-sdlc"
  echo "== CLI shortcut"
  if [ "$DRY_RUN" = 0 ] && [ -L "$link_path" ] && [ "$(readlink "$link_path")" = "$target" ] && [ -x "$target" ]; then
    skip "cli shortcut ai-sdlc"
  else
    [ "$DRY_RUN" = 1 ] || mkdir -p "$bin_dir"
    step "cli shortcut ai-sdlc" "link short 'ai-sdlc' command at $link_path" ln ln -sf "$target" "$link_path" || {
      return 1
    }
  fi
  if [ "$DRY_RUN" = 0 ]; then
    case ":$PATH:" in
      *":$bin_dir:"*) ;;
      *) echo "note: add '$bin_dir' to your PATH to run 'ai-sdlc' from anywhere" ;;
    esac
  fi
  return 0
}

[ "$DRY_RUN" = 1 ] && echo "dry run: printing commands only, nothing is changed"
if [ "$TARGET" = all ]; then TOOLS="claude opencode antigravity codex"; else TOOLS="$TARGET"; fi
for t in $TOOLS; do
  "install_$t"; rc=$?
  if [ "$rc" = 2 ]; then
    if [ "$TARGET" = all ]; then echo "skip $t: CLI not found"; else FAILED=1; fi
  elif [ "$rc" != 0 ]; then
    echo "stopped $t: remaining steps for $t not run"
  fi
done
if [ "$FAILED" = 0 ]; then
  install_cli || true
fi
if [ "$FAILED" = 0 ]; then
  [ "$DRY_RUN" = 1 ] || echo "done; check with: $PLUGIN_DIR/scripts/doctor.sh --tool <name> (run inside a project)"
  exit 0
fi
echo "incomplete: see the lines above"
exit 1
