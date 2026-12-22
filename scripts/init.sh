#!/usr/bin/env bash
# ai-sdlc init: sets a project up for the lifecycle.
#
# Usage: init.sh [--template android|generic] [--update] [--yes] [dir]
#   dir         any folder inside the project (default: .); project = git rev-parse --show-toplevel
#   --template  template set to copy into <project>/.ai-sdlc/. Without it: android when the project has
#               settings.gradle* and app/build.gradle*; else asked on stdin when stdin is a terminal;
#               else generic with --yes; else exit 2.
#   --update    refresh lifecycle-rules.md, the AGENTS.md block and the plugin-managed rule files, and create
#               missing project files; never overwrites profile.md, rules/test-environment.md, qa-cases.md or
#               qa-log.md. The template set comes from the managed files' stamp (else android when the project or its .ai-sdlc files look like one, else generic)
#   --yes       never ask; an undecided template becomes generic
#
# What it writes:
#   .ai-sdlc/rules/code-practices.md,      plugin-managed: on every run, line 1 = stamp
#   .ai-sdlc/rules/figma-check.md,
#   .ai-sdlc/rules/qa-check.md             "<!-- ai-sdlc managed rules v<version> <set>: ... -->", then the template
#                                          body; replaced when different, never downgraded (a stamp newer than
#                                          the plugin is kept). The set in an existing stamp wins over --template
#   .ai-sdlc/profile.md,                   project-owned: copied from templates/<set>/ only where missing (never
#   .ai-sdlc/rules/test-environment.md,
#   .ai-sdlc/qa-cases.md,                  overwritten); placeholders in new files are filled from the project,
#   .ai-sdlc/qa-log.md                     the rest become "TODO(user): <what>"
#   .ai-sdlc/lifecycle-rules.md            the plugin's version-stamped rules, overwritten unless newer
#   AGENTS.md                              the block between <!-- ai-sdlc:start --> / <!-- ai-sdlc:end -->
#                                          (created, or replaced in place; other content is kept)
#   CLAUDE.md                              "@AGENTS.md" appended if the file exists without that line
# Prints one line per file: created | kept | updated | unchanged. Exit 1 on an error, 2 on a usage error.
#
# Android placeholders: {{APP_NAME}} project folder name; {{PACKAGES}} applicationId values in app/build.gradle*;
# {{FLAVORS}} productFlavors names (first flavor → assemble<F>Debug, test<F>DebugUnitTest, lint<F>Debug);
# {{PHONE_AVD}} / {{TABLET_AVD}} from `emulator -list-avds` (first name containing "Tablet" → tablet, first
# other → phone). The emulator is only listed, never started.
# Environment override:
#   AI_SDLC_EMULATOR_CLI  emulator CLI (default: emulator on PATH, else $ANDROID_HOME/emulator/emulator,
#                         $ANDROID_SDK_ROOT/emulator/emulator, $HOME/Library/Android/sdk/emulator/emulator);
#                         a path that is not executable = emulator absent

PLUGIN_DIR="$(cd "$(dirname "$0")/.." && pwd)"
RULES_SRC="$PLUGIN_DIR/skills/sdlc-lifecycle/references/lifecycle-rules.md"
START_MARKER='<!-- ai-sdlc:start -->'
END_MARKER='<!-- ai-sdlc:end -->'
BLOCK_TEXT='Ai-SDLC lifecycle rules: follow `.ai-sdlc/lifecycle-rules.md` and the rule files in `.ai-sdlc/rules/`. They take precedence over skills. `code-practices.md`, `figma-check.md` and `qa-check.md` are plugin-managed (refreshed by `init --update`); app facts live in `profile.md` and `rules/test-environment.md`, app regression cases in `qa-cases.md`, issues found after handoff in `qa-log.md`. Start or resume features with the `sdlc-lifecycle` skill.'

TEMPLATE=""
UPDATE=0
YES=0
DIR="."
usage_error() {
  echo "init: $1" >&2
  echo "usage: init.sh [--template android|generic] [--update] [--yes] [dir]" >&2
  exit 2
}
while [ "$#" -gt 0 ]; do
  case "$1" in
    --template)
      [ "$#" -ge 2 ] || usage_error "--template needs a value"
      case "$2" in android|generic) TEMPLATE="$2" ;; *) usage_error "unknown template '$2' (android or generic)" ;; esac
      shift ;;
    --update) UPDATE=1 ;;
    --yes|-y) YES=1 ;;
    -h|--help) awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"; exit 0 ;;
    -*) usage_error "unknown option $1" ;;
    *) DIR="$1" ;;
  esac
  shift
done

die() { echo "init: $1" >&2; exit 1; }

PROJECT=$(git -C "$DIR" rev-parse --show-toplevel 2>/dev/null) || PROJECT=""
[ -n "$PROJECT" ] || die "$DIR is not inside a git repository"
[ -s "$RULES_SRC" ] || die "plugin file missing: $RULES_SRC"
PLUGIN_JSON="$PLUGIN_DIR/.claude-plugin/plugin.json"
PLUGIN_VERSION=$(sed -nE 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$PLUGIN_JSON" 2>/dev/null | head -1)
PLUGIN_VERSION="${PLUGIN_VERSION#v}"
[ -n "$PLUGIN_VERSION" ] || die "plugin version unreadable: $PLUGIN_JSON"
# shellcheck source=version-lib.sh
. "$PLUGIN_DIR/scripts/version-lib.sh"
AI="$PROJECT/.ai-sdlc"
MANAGED_FILES=(rules/code-practices.md rules/figma-check.md rules/qa-check.md)

is_managed() {
  local m
  for m in "${MANAGED_FILES[@]}"; do [ "$1" = "$m" ] && return 0; done
  return 1
}
# read_managed_stamp <file>: prints "<version> <set>" from line 1, or nothing
read_managed_stamp() {
  head -1 "$1" 2>/dev/null | sed -nE "s/$MANAGED_STAMP_RE.*/\1 \2/p"
}
managed_stamp_line() {
  echo "<!-- ai-sdlc managed rules v$PLUGIN_VERSION $1: generated from the ai-sdlc plugin, do not edit; change it in the Ai-SDLC repo -->"
}

# ---- template choice (before anything is written) ----
is_android() {
  ls "$PROJECT"/settings.gradle* >/dev/null 2>&1 && ls "$PROJECT"/app/build.gradle* >/dev/null 2>&1
}
STAMP_SET=""
for rel in "${MANAGED_FILES[@]}"; do
  set_found=$(read_managed_stamp "$AI/$rel"); set_found="${set_found#* }"
  [ -n "$set_found" ] || continue
  if [ -n "$STAMP_SET" ] && [ "$STAMP_SET" != "$set_found" ]; then
    die "managed rule files name different template sets (android/generic); fix .ai-sdlc/rules/ by hand"
  fi
  STAMP_SET="$set_found"
done
if [ -n "$STAMP_SET" ]; then
  [ -n "$TEMPLATE" ] && [ "$TEMPLATE" != "$STAMP_SET" ] \
    && echo "init: using $STAMP_SET from the existing stamp (ignoring --template $TEMPLATE)" >&2
  TEMPLATE="$STAMP_SET"
elif [ "$UPDATE" = 1 ] && [ -z "$TEMPLATE" ]; then
  # no stamp yet (project set up before managed files): every released android code-practices.md and
  # test-environment.md names ObLogger, the generic set never does (tests/run.sh check_templates_complete)
  if is_android || grep -qsF 'ObLogger' "$AI/rules/code-practices.md" "$AI/rules/test-environment.md"
  then TEMPLATE=android; else TEMPLATE=generic; fi
fi
if [ "$UPDATE" = 0 ] && [ -z "$TEMPLATE" ]; then
  if is_android; then
    TEMPLATE=android
  elif [ "$YES" = 1 ]; then
    TEMPLATE=generic
  elif [ -t 0 ]; then
    printf 'Template for %s (android/generic): ' "$(basename "$PROJECT")" >&2
    read -r answer
    case "$answer" in android|generic) TEMPLATE="$answer" ;; *) usage_error "answer '$answer' is not android or generic" ;; esac
  else
    usage_error "cannot tell the template (no settings.gradle + app/build.gradle); pass --template android|generic (or --yes for generic)"
  fi
fi

# ---- placeholder values (android) ----
gradle_files() {
  local f
  for f in "$PROJECT/app/build.gradle" "$PROJECT/app/build.gradle.kts"; do
    [ -f "$f" ] && printf '%s\n' "$f"
  done
}

# applicationId "x" / applicationId = "x" / applicationId 'x' (not applicationIdSuffix); unique, in file order
read_packages() {
  local files=() f
  while IFS= read -r f; do
    [ -n "$f" ] && files+=("$f")
  done < <(gradle_files)
  [ "${#files[@]}" -gt 0 ] || return 0
  sed -E 's://.*$::' "${files[@]}" \
    | grep -oE "applicationId[[:space:]]*=?[[:space:]]*[\"'][^\"']+[\"']" \
    | sed -E "s/^applicationId[[:space:]]*=?[[:space:]]*[\"']([^\"']+)[\"']$/\1/" \
    | awk '!seen[$0]++' | paste -sd, - | sed 's/,/, /g'
}

# names of the blocks directly inside productFlavors { } (Groovy `V1 {`, Kotlin `create("V1") {`)
read_flavors() {
  local files=() f
  while IFS= read -r f; do
    [ -n "$f" ] && files+=("$f")
  done < <(gradle_files)
  [ "${#files[@]}" -gt 0 ] || return 0
  awk '
    { line = $0; sub(/\/\/.*/, "", line) }
    !inpf && line ~ /productFlavors[[:space:]]*\{/ { inpf = 1; depth = 0 }
    inpf {
      if (depth == 1 && line ~ /^[[:space:]]*((create|register|maybeCreate)[[:space:]]*\()?["'"'"']?[A-Za-z_][A-Za-z0-9_]*["'"'"']?\)?[[:space:]]*\{/) {
        name = line; sub(/\{.*/, "", name); sub(/(create|register|maybeCreate)[[:space:]]*\(/, "", name)
        gsub(/["'"'"'() \t]/, "", name); print name
      }
      n = split(line, ch, "")
      for (i = 1; i <= n; i++) {
        if (ch[i] == "{") depth++
        else if (ch[i] == "}") { depth--; if (depth == 0) { inpf = 0; break } }
      }
    }
  ' "${files[@]}" | awk '!seen[$0]++'
}

has_flavors_block() {
  local files=() f
  while IFS= read -r f; do
    [ -n "$f" ] && files+=("$f")
  done < <(gradle_files)
  [ "${#files[@]}" -gt 0 ] && grep -q 'productFlavors' "${files[@]}"
}

find_emulator() {
  if [ -n "${AI_SDLC_EMULATOR_CLI:-}" ]; then
    [ -x "$AI_SDLC_EMULATOR_CLI" ] && echo "$AI_SDLC_EMULATOR_CLI"
    return 0
  fi
  local p; p=$(command -v emulator 2>/dev/null)
  if [ -n "$p" ]; then echo "$p"; return 0; fi
  for p in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$HOME/Library/Android/sdk"; do
    [ -n "$p" ] && [ -x "$p/emulator/emulator" ] && { echo "$p/emulator/emulator"; return 0; }
  done
  return 0
}

fill_values() {
  V_APP_NAME=$(basename "$PROJECT")
  V_PACKAGES=$(read_packages)
  [ -n "$V_PACKAGES" ] || V_PACKAGES="TODO(user): applicationId values (app/build.gradle)"

  local flavors first cap
  flavors=$(read_flavors)
  if [ -n "$flavors" ]; then
    V_FLAVORS=$(paste -sd, - <<<"$flavors" | sed 's/,/, /g')
    first=$(head -1 <<<"$flavors")
    cap="$(printf %s "${first:0:1}" | tr '[:lower:]' '[:upper:]')${first:1}"
    V_ASSEMBLE_TASK="assemble${cap}Debug"; V_UNIT_TEST_TASK="test${cap}DebugUnitTest"; V_LINT_TASK="lint${cap}Debug"
  elif [ -n "$(gradle_files)" ] && ! has_flavors_block; then
    V_FLAVORS="none (no productFlavors)"
    V_ASSEMBLE_TASK="assembleDebug"; V_UNIT_TEST_TASK="testDebugUnitTest"; V_LINT_TASK="lintDebug"
  else
    V_FLAVORS="TODO(user): product flavors"
    V_ASSEMBLE_TASK="TODO(user): assemble task"; V_UNIT_TEST_TASK="TODO(user): unit test task"
    V_LINT_TASK="TODO(user): lint task"
  fi

  V_PHONE_AVD=""; V_TABLET_AVD=""
  local emu avds
  emu=$(find_emulator)
  if [ -n "$emu" ]; then
    avds=$("$emu" -list-avds 2>/dev/null | grep -E '^[A-Za-z0-9._-]+$')
    V_TABLET_AVD=$(grep -F 'Tablet' <<<"$avds" | head -1)
    V_PHONE_AVD=$(grep -vF 'Tablet' <<<"$avds" | head -1)
  fi
  [ -n "$V_PHONE_AVD" ] || V_PHONE_AVD="TODO(user): phone AVD name"
  [ -n "$V_TABLET_AVD" ] || V_TABLET_AVD="TODO(user): tablet AVD name"
  export V_APP_NAME V_PACKAGES V_FLAVORS V_ASSEMBLE_TASK V_UNIT_TEST_TASK V_LINT_TASK V_PHONE_AVD V_TABLET_AVD
}

fill_file() {
  perl -pi -e 's/\{\{(APP_NAME|PACKAGES|FLAVORS|ASSEMBLE_TASK|UNIT_TEST_TASK|LINT_TASK|PHONE_AVD|TABLET_AVD)\}\}/$ENV{"V_$1"}/g' "$1"
}

# ---- project-owned template files (only where missing) ----
SRC="$PLUGIN_DIR/templates/$TEMPLATE/.ai-sdlc"
[ -d "$SRC" ] || die "template missing: $SRC"
VALUES_FILLED=0
while IFS= read -r rel; do
  rel="${rel#./}"
  is_managed "$rel" && continue
  if [ -e "$AI/$rel" ]; then
    echo "kept      .ai-sdlc/$rel (already present)"
  else
    mkdir -p "$(dirname "$AI/$rel")" || die "cannot create $(dirname "$AI/$rel")"
    cp "$SRC/$rel" "$AI/$rel" || die "cannot write .ai-sdlc/$rel"
    if [ "$TEMPLATE" = android ]; then
      [ "$VALUES_FILLED" = 1 ] || { fill_values; VALUES_FILLED=1; }
      fill_file "$AI/$rel"
    fi
    echo "created   .ai-sdlc/$rel ($TEMPLATE template)"
  fi
done < <(cd "$SRC" && find . -type f | sort)

# ---- plugin-managed rule files (every run) ----
for rel in "${MANAGED_FILES[@]}"; do
  [ -s "$SRC/$rel" ] || die "template missing: $SRC/$rel"
  dst="$AI/$rel"
  new=$(mktemp "${TMPDIR:-/tmp}/ai-sdlc-managed.XXXXXX") || die "mktemp failed"
  { managed_stamp_line "$TEMPLATE"; cat "$SRC/$rel"; } > "$new" || { rm -f "$new"; die "cannot build .ai-sdlc/$rel"; }
  if [ ! -e "$dst" ]; then
    mkdir -p "$(dirname "$dst")" && cat "$new" > "$dst" || { rm -f "$new"; die "cannot write .ai-sdlc/$rel"; }
    echo "created   .ai-sdlc/$rel ($TEMPLATE, plugin-managed v$PLUGIN_VERSION)"
  elif cmp -s "$new" "$dst"; then
    echo "unchanged .ai-sdlc/$rel"
  else
    old=$(read_managed_stamp "$dst"); old="${old%% *}"
    if [ -n "$old" ] && [ "$(version_cmp "$old" "$PLUGIN_VERSION")" = 1 ]; then
      echo "kept      .ai-sdlc/$rel (project v$old is newer than plugin v$PLUGIN_VERSION: update the plugin in this tool)"
    else
      cat "$new" > "$dst" || { rm -f "$new"; die "cannot write .ai-sdlc/$rel"; }
      if [ -n "$old" ]; then
        echo "updated   .ai-sdlc/$rel (v$old → v$PLUGIN_VERSION)"
      else
        echo "updated   .ai-sdlc/$rel (stamped)"
      fi
    fi
  fi
  rm -f "$new"
done

# ---- lifecycle-rules.md (always the plugin's copy) ----
mkdir -p "$AI" "$AI/workflows" "$AI/runs" "$AI/specs" "$AI/plans" "$AI/qa" || die "cannot create $AI subdirectories"

# ---- config.json (project-owned; created once, never overwritten, and skipped if project is newer than plugin) ----
CONFIG_FILE="$AI/config.json"
PROJECT_NEWER=0
if [ -e "$AI/lifecycle-rules.md" ]; then
  _lver=$(head -1 "$AI/lifecycle-rules.md" | sed -nE 's/^<!-- ai-sdlc lifecycle rules v?([0-9][^ ]*) -->$/\1/p')
  if [ -n "$_lver" ] && [ "$(version_cmp "$_lver" "$PLUGIN_VERSION")" = 1 ]; then
    PROJECT_NEWER=1
  fi
fi
if [ ! -e "$CONFIG_FILE" ] && [ "$PROJECT_NEWER" = 1 ]; then
  echo "kept      .ai-sdlc/config.json (skipped: project v$_lver is newer than plugin v$PLUGIN_VERSION)"
elif [ ! -e "$CONFIG_FILE" ]; then
  def_base=$(git -C "$PROJECT" rev-parse --abbrev-ref HEAD 2>/dev/null || true)
  if [ -z "$def_base" ] || [ "$def_base" = "HEAD" ]; then def_base="main"; fi
  def_prefix="feature/"
  def_wt="false"
  def_wf="full-feature"
  def_port="4321"

  if [ "$YES" = 0 ] && [ -t 0 ]; then
    echo "Configuring .ai-sdlc/config.json (press Enter for defaults):"
    printf "  Base branch for new branches / worktrees [%s]: " "$def_base"
    read -r ans; [ -n "$ans" ] && def_base="$ans"
    printf "  Branch prefix [%s]: " "$def_prefix"
    read -r ans; [ -n "$ans" ] && def_prefix="$ans"
    printf "  Use isolated git worktrees by default? [y/N]: "
    read -r ans
    case "$ans" in [yY]|[yY][eE][sS]) def_wt="true" ;; *) def_wt="false" ;; esac
    printf "  Default workflow (full-feature | quick-fix | qa-only) [%s]: " "$def_wf"
    read -r ans; [ -n "$ans" ] && def_wf="$ans"
    printf "  Dashboard port [%s]: " "$def_port"
    read -r ans; [ -n "$ans" ] && def_port="$ans"
  fi

  CFG_BASE="$def_base" CFG_PREFIX="$def_prefix" CFG_WT="$def_wt" CFG_WF="$def_wf" CFG_PORT="$def_port" \
    node -e '
      const fs = require("node:fs");
      const port = Number(process.env.CFG_PORT);
      const cfg = {
        baseBranch: process.env.CFG_BASE || "main",
        branchPrefix: process.env.CFG_PREFIX || "feature/",
        useWorktree: process.env.CFG_WT === "true",
        defaultWorkflow: process.env.CFG_WF || "full-feature",
        dashboardPort: Number.isInteger(port) && port > 0 && port <= 65535 ? port : 4321,
      };
      fs.writeFileSync(process.argv[1], JSON.stringify(cfg, null, 2) + "\n", "utf8");
    ' "$CONFIG_FILE" || die "cannot write .ai-sdlc/config.json"
  echo "created   .ai-sdlc/config.json"
else
  echo "kept      .ai-sdlc/config.json (project-owned)"
fi
if [ ! -e "$AI/lifecycle-rules.md" ]; then
  cp "$RULES_SRC" "$AI/lifecycle-rules.md" || die "cannot write .ai-sdlc/lifecycle-rules.md"
  echo "created   .ai-sdlc/lifecycle-rules.md ($(head -1 "$RULES_SRC"))"
elif cmp -s "$RULES_SRC" "$AI/lifecycle-rules.md"; then
  echo "unchanged .ai-sdlc/lifecycle-rules.md"
elif lver=$(head -1 "$AI/lifecycle-rules.md" | sed -nE 's/^<!-- ai-sdlc lifecycle rules v?([0-9][^ ]*) -->$/\1/p') \
    && [ -n "$lver" ] && [ "$(version_cmp "$lver" "$PLUGIN_VERSION")" = 1 ]; then
  echo "kept      .ai-sdlc/lifecycle-rules.md (project v$lver is newer than plugin v$PLUGIN_VERSION: update the plugin in this tool)"
else
  cp "$RULES_SRC" "$AI/lifecycle-rules.md" || die "cannot write .ai-sdlc/lifecycle-rules.md"
  echo "updated   .ai-sdlc/lifecycle-rules.md ($(head -1 "$RULES_SRC"))"
fi

# ---- AGENTS.md block ----
# markers count only as whole lines (surrounding whitespace allowed); a marker mentioned in prose is plain text
AWK_TRIM='function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }'
AGENTS="$PROJECT/AGENTS.md"
BLOCK="$START_MARKER
$BLOCK_TEXT
$END_MARKER"
if [ ! -e "$AGENTS" ]; then
  printf '%s\n' "$BLOCK" > "$AGENTS" || die "cannot write AGENTS.md"
  echo "created   AGENTS.md (ai-sdlc block)"
elif ! S="$START_MARKER" awk "$AWK_TRIM"' trim($0) == ENVIRON["S"] { found = 1; exit } END { exit !found }' "$AGENTS"; then
  { [ -s "$AGENTS" ] && [ -n "$(tail -c1 "$AGENTS")" ] && echo; [ -s "$AGENTS" ] && echo; printf '%s\n' "$BLOCK"; } >> "$AGENTS" \
    || die "cannot write AGENTS.md"
  echo "updated   AGENTS.md (ai-sdlc block appended)"
else
  # replace the first block in place, drop any later duplicates; refuse an unterminated block
  tmp=$(mktemp "${TMPDIR:-/tmp}/ai-sdlc-agents.XXXXXX") || die "mktemp failed"
  if ! BLOCK="$BLOCK" S="$START_MARKER" E="$END_MARKER" awk "$AWK_TRIM"'
      trim($0) == ENVIRON["S"] { if (!done) { print ENVIRON["BLOCK"]; done = 1 } skip = 1; next }
      skip && trim($0) == ENVIRON["E"] { skip = 0; next }
      !skip { print }
      END { if (skip) exit 3 }' "$AGENTS" > "$tmp"; then
    rm -f "$tmp"
    die "AGENTS.md has $START_MARKER without $END_MARKER after it; fix it by hand and re-run"
  fi
  if cmp -s "$tmp" "$AGENTS"; then
    rm -f "$tmp"; echo "unchanged AGENTS.md (ai-sdlc block)"
  else
    cat "$tmp" > "$AGENTS" && rm -f "$tmp" || die "cannot write AGENTS.md; the new content is in $tmp"
    echo "updated   AGENTS.md (ai-sdlc block replaced)"
  fi
fi

# ---- CLAUDE.md import ----
if [ "$UPDATE" = 0 ] && [ -f "$PROJECT/CLAUDE.md" ]; then
  if [ "$PROJECT/CLAUDE.md" -ef "$AGENTS" ]; then
    echo "kept      CLAUDE.md (same file as AGENTS.md)"
  elif grep -qE '^[[:space:]]*@AGENTS\.md[[:space:]]*$' "$PROJECT/CLAUDE.md"; then
    echo "kept      CLAUDE.md (already imports @AGENTS.md)"
  else
    { [ -s "$PROJECT/CLAUDE.md" ] && [ -n "$(tail -c1 "$PROJECT/CLAUDE.md")" ] && echo; echo; echo '@AGENTS.md'; } \
      >> "$PROJECT/CLAUDE.md" || die "cannot write CLAUDE.md"
    echo "updated   CLAUDE.md (@AGENTS.md appended)"
  fi
fi

# ---- open items ----
todo=$(grep -rnF 'TODO(user):' "$AI" 2>/dev/null)
if [ -n "$todo" ]; then
  echo "TODO(user): $(wc -l <<<"$todo" | tr -d ' ') line(s) to fill in:"
  sed "s|^$AI/|  .ai-sdlc/|" <<<"$todo"
fi
exit 0
