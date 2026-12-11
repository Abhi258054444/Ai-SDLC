#!/usr/bin/env bash
# ai-sdlc self-test runner. Usage: tests/run.sh [--only <check>]
# Runs every check_* function in file order; prints PASS/FAIL <name>.
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FAILED=0
CURRENT=""

pass() { echo "PASS $CURRENT"; }
fail() { echo "FAIL $CURRENT${1:+: $1}"; FAILED=1; }
skip() { echo "SKIP $CURRENT${1:+: $1}"; }

# mkfixture <name>: temp git repo under $TMPDIR/ai-sdlc-tests/, echoes its path
mkfixture() {
  local dir="${TMPDIR:-/tmp}/ai-sdlc-tests/$1"
  rm -rf "$dir"; mkdir -p "$dir"
  git -C "$dir" init -q
  echo "$dir"
}

JSON_FILES=(.claude-plugin/plugin.json .claude-plugin/marketplace.json .antigravity-plugin/plugin.json package.json)

check_manifests_parse() {
  local f ok=1
  for f in "${JSON_FILES[@]}"; do
    node -e 'JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"))' "$REPO/$f" 2>/dev/null || { fail "$f does not parse"; ok=0; }
  done
  [ -f "$REPO/.opencode/plugins/ai-sdlc.js" ] || { fail "missing .opencode/plugins/ai-sdlc.js"; ok=0; }
  [ "$ok" = 1 ] && pass
}

check_manifest_names() {
  if (cd "$REPO" && node -e '
    const r=f=>JSON.parse(require("fs").readFileSync(f,"utf8"));
    const a=require("assert");
    for (const f of [".claude-plugin/plugin.json",".antigravity-plugin/plugin.json","package.json"]) {
      const j=r(f); a.strictEqual(j.name,"ai-sdlc",f); a.strictEqual(j.version,"1.0.0",f);
    }
    const m=r(".claude-plugin/marketplace.json");
    a.strictEqual(m.name,"ai-sdlc"); a.strictEqual(m.plugins.length,2);
    const own=m.plugins.find(p=>p.name==="ai-sdlc"), sp=m.plugins.find(p=>p.name==="superpowers");
    a.ok(own&&sp); a.strictEqual(own.source,"./");
    a.deepStrictEqual(sp.source,{source:"url",url:"https://github.com/obra/superpowers.git",ref:"v7.0.2",sha:"22f0b463e7a5e579904dd6211a520321035526f7"});
  ' >/dev/null 2>&1); then pass; else fail; fi
}

check_claude_validate() {
  if (cd "$REPO" && claude plugin validate . >/dev/null 2>&1); then pass; else fail "claude plugin validate ."; fi
}

check_agy_validate() {
  if (cd "$REPO" && agy plugin validate . >/dev/null 2>&1); then pass; else fail "agy plugin validate ."; fi
}

check_opencode_js() {
  if (cd "$REPO" && node --check index.js && node --check .opencode/plugins/ai-sdlc.js \
      && node --input-type=module -e 'import m from "./index.js"; if(!m||!m.id||typeof m.setup!=="function") process.exit(1)') >/dev/null 2>&1
  then pass; else fail; fi
}

check_only_unknown_fails() {
  if bash "$REPO/tests/run.sh" --only nope >/dev/null 2>&1; then fail "unknown --only exited 0"; else pass; fi
}

LEAK_PATTERN='/Users/|obmac|Ai_Native_Dev|logowiz|LogoWiz|com\.bg\.logomaker|com\.nra\.logomaker|Medium_Phone|Medium_Tablet|5xuhj0ry|harness/|ob-harness'

check_leak_check() {
  local hits
  hits=$(cd "$REPO" && grep -rInE "$LEAK_PATTERN" . \
    --exclude-dir=docs --exclude-dir=.git --exclude-dir=.superpowers --exclude-dir=node_modules 2>/dev/null \
    | grep -v '^\./tests/run\.sh:')
  if [ -z "$hits" ]; then pass; else fail "forbidden strings found:"; echo "$hits" | head -20; fi
}

check_skill_frontmatter() {
  local d name ok=1 n=0
  for d in "$REPO"/skills/*/; do
    [ -f "$d/SKILL.md" ] || continue
    n=$((n+1)); name=$(basename "$d")
    grep -qx "name: $name" "$d/SKILL.md" || { fail "$name: name: does not match folder"; ok=0; }
    grep -qE '^description: .+' "$d/SKILL.md" || { fail "$name: missing description:"; ok=0; }
  done
  [ "$n" -gt 0 ] || { fail "no skills/*/SKILL.md"; ok=0; }
  [ "$ok" = 1 ] && pass
}

check_rules_complete() {
  local f="$REPO/skills/sdlc-lifecycle/references/lifecycle-rules.md" i w ok=1
  [ -f "$f" ] || { fail "missing $f"; return; }
  [ "$(head -1 "$f")" = "<!-- ai-sdlc lifecycle rules v1.0.0 -->" ] || { fail "stamp line"; ok=0; }
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
    grep -qE "^$i\. \*\*[^*]+\*\*" "$f" || { fail "rule $i missing or not bold-titled"; ok=0; }
  done
  for w in 'Before design approval' '--untracked-files=no' 'git commit -- <paths>' 'backup/' 'docs/superpowers/'; do
    grep -qF -- "$w" "$f" || { fail "missing: $w"; ok=0; }
  done
  [ "$ok" = 1 ] && pass
}

check_skill_modes() {
  local f="$REPO/skills/sdlc-lifecycle/SKILL.md" h ok=1
  [ -f "$f" ] || { fail "missing $f"; return; }
  for h in '## start' '## resume' '## init' '## doctor'; do
    grep -qx -- "$h.*" "$f" || { fail "missing heading $h"; ok=0; }
  done
  grep -qF 'git rev-parse --show-toplevel' "$f" || { fail "missing git rev-parse --show-toplevel"; ok=0; }
  [ "$ok" = 1 ] && pass
}

check_tool_notes() {
  local f="$REPO/skills/sdlc-lifecycle/references/tool-notes.md" w ok=1
  [ -f "$f" ] || { fail "missing $f"; return; }
  for w in 'Claude Code' 'OpenCode' 'Antigravity' 'superpowers:<name>' 'task artifact'; do
    grep -qF -- "$w" "$f" || { fail "missing: $w"; ok=0; }
  done
  [ "$ok" = 1 ] && pass
}

TEMPLATE_FILES=(profile.md rules/code-practices.md rules/figma-check.md rules/test-environment.md)
TEMPLATE_PLACEHOLDERS='APP_NAME PACKAGES FLAVORS ASSEMBLE_TASK UNIT_TEST_TASK LINT_TASK PHONE_AVD TABLET_AVD'

# has_ids <file> <prefix> <last>: every <prefix>-01..<last> is defined exactly once as **<prefix>-nn**
has_ids() {
  local f="$1" p="$2" last="$3" i id n
  for i in $(seq -w 1 "$last"); do
    id="$p-$i"; n=$(grep -cF "**$id**" "$f")
    [ "$n" = 1 ] || { fail "$f: $id defined $n times"; return 1; }
  done
}

check_templates_complete() {
  local t="$REPO/templates" set f ph hits ok=1
  for set in android generic; do
    for f in "${TEMPLATE_FILES[@]}"; do
      [ -s "$t/$set/.ai-sdlc/$f" ] || { fail "missing templates/$set/.ai-sdlc/$f"; ok=0; }
    done
  done
  [ "$ok" = 1 ] || return
  for set in android generic; do
    has_ids "$t/$set/.ai-sdlc/rules/code-practices.md" CP 23 || ok=0
    has_ids "$t/$set/.ai-sdlc/rules/figma-check.md" FC 18 || ok=0
    has_ids "$t/$set/.ai-sdlc/rules/test-environment.md" TE 10 || ok=0
  done
  hits=$(grep -rlF '~/AGENTS.md' "$t") && { fail "~/AGENTS.md pointer in: $hits"; ok=0; }
  for ph in $TEMPLATE_PLACEHOLDERS; do
    grep -qF "{{$ph}}" "$t/android/.ai-sdlc/rules/test-environment.md" \
      || { fail "android test-environment lacks {{$ph}}"; ok=0; }
  done
  # only the known placeholders may appear (Task 5 fills exactly these)
  hits=$(grep -rhoE '\{\{[A-Z_]+\}\}' "$t/android" | tr -d '{}' | sort -u \
    | grep -vxF -f <(tr ' ' '\n' <<<"$TEMPLATE_PLACEHOLDERS"))
  [ -z "$hits" ] || { fail "unknown placeholders: $hits"; ok=0; }
  grep -rqF '{{' "$t/generic" && { fail "generic set has {{placeholders}} (android only)"; ok=0; }
  hits=$(grep -rliE 'ObLogger|Extras|Gradle' "$t/generic") && { fail "Android words in generic: $hits"; ok=0; }
  grep -qF 'TODO(user):' "$t/generic/.ai-sdlc/rules/test-environment.md" || { fail "generic TE has no TODO(user):"; ok=0; }
  [ "$ok" = 1 ] && pass
}

DOCTOR="$REPO/scripts/doctor.sh"

# mkinitfixture <name> [stamp]: fixture with a complete .ai-sdlc/ (android templates + lifecycle-rules.md
# whose stamp line is <stamp>, default the shipped one) and an AGENTS.md with the ai-sdlc marker
mkinitfixture() {
  local dir; dir=$(mkfixture "$1")
  cp -R "$REPO/templates/android/.ai-sdlc" "$dir/.ai-sdlc"
  cp "$REPO/skills/sdlc-lifecycle/references/lifecycle-rules.md" "$dir/.ai-sdlc/lifecycle-rules.md"
  if [ -n "${2:-}" ]; then
    { echo "<!-- ai-sdlc lifecycle rules $2 -->"; tail -n +2 "$REPO/skills/sdlc-lifecycle/references/lifecycle-rules.md"; } \
      > "$dir/.ai-sdlc/lifecycle-rules.md"
  fi
  printf '# Agents\n\n<!-- ai-sdlc:start -->\nai-sdlc block\n<!-- ai-sdlc:end -->\n' > "$dir/AGENTS.md"
  echo "$dir"
}

check_doctor_fails_without_init() {
  local dir out rc
  dir=$(mkfixture doctor_fails_without_init)
  out=$(bash "$DOCTOR" --project-only "$dir" 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -q '^FAIL ai_sdlc_files' <<<"$out"; then pass; else fail "rc=$rc"; echo "$out"; fi
}

check_doctor_stale_stamp() {
  local dir out rc
  dir=$(mkinitfixture doctor_stale_stamp v0.9.0)
  out=$(bash "$DOCTOR" --project-only "$dir" 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -q '^FAIL rules_stamp_current' <<<"$out" && grep -q '^PASS ai_sdlc_files' <<<"$out"
  then pass; else fail "rc=$rc"; echo "$out"; fi
}

check_doctor_from_subdir() {
  skip "needs init (Task 5)"
}

check_doctor_not_git() {
  local dir="${TMPDIR:-/tmp}/ai-sdlc-tests/doctor_not_git" out rc
  rm -rf "$dir"; mkdir -p "$dir"
  out=$(bash "$DOCTOR" --project-only "$dir" 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -q '^FAIL git_repo' <<<"$out"; then pass; else fail "rc=$rc"; echo "$out"; fi
}

# tool CLIs overridden to a missing path → per-tool checks are skipped with INFO, no FAIL
check_doctor_tool_absent() {
  local dir out rc t
  dir=$(mkinitfixture doctor_tool_absent)
  out=$(AI_SDLC_CLAUDE_CLI=/nonexistent AI_SDLC_AGY_CLI=/nonexistent AI_SDLC_OPENCODE_CLI=/nonexistent \
    bash "$DOCTOR" "$dir" 2>&1); rc=$?
  for t in claude antigravity opencode; do
    grep -q "^INFO superpowers_single_pinned: $t: " <<<"$out" || { fail "no INFO skip for $t"; echo "$out"; return; }
  done
  if [ "$rc" = 0 ] && ! grep -q '^FAIL' <<<"$out"; then pass; else fail "rc=$rc"; echo "$out"; fi
}

check_doctor_stamp_match() {
  local dir out rc
  dir=$(mkinitfixture doctor_stamp_match)
  out=$(bash "$DOCTOR" --project-only "$dir" 2>&1); rc=$?
  if [ "$rc" = 0 ] && grep -q '^PASS rules_stamp_current' <<<"$out"; then pass; else fail "rc=$rc"; echo "$out"; fi
}

# fake CLIs: claude reports a correct pinned setup, agy fails; --tool claude must ignore agy
check_doctor_tool_filter() {
  local dir bin out rc
  dir=$(mkinitfixture doctor_tool_filter); bin="$dir.bin"
  rm -rf "$bin"; mkdir -p "$bin"
  cat > "$bin/claude" <<'FAKE'
#!/bin/bash
echo '[{"id":"superpowers@ai-sdlc","version":"7.0.2","scope":"user","enabled":true},{"id":"superpowers@claude-plugins-official","version":"7.0.2","scope":"user","enabled":false},{"id":"ai-sdlc@ai-sdlc","version":"1.0.0","scope":"user","enabled":true}]'
FAKE
  printf '#!/bin/bash\nexit 3\n' > "$bin/agy"
  chmod +x "$bin/claude" "$bin/agy"
  out=$(AI_SDLC_CLAUDE_CLI="$bin/claude" AI_SDLC_AGY_CLI="$bin/agy" AI_SDLC_OPENCODE_CLI=/nonexistent \
    bash "$DOCTOR" --tool claude "$dir" 2>&1); rc=$?
  if [ "$rc" != 0 ] || grep -q 'antigravity\|opencode' <<<"$out" \
      || ! grep -q '^PASS superpowers_single_pinned: claude' <<<"$out"; then
    fail "--tool claude rc=$rc"; echo "$out"; return
  fi
  # sanity: without --tool the broken agy is reported
  AI_SDLC_CLAUDE_CLI="$bin/claude" AI_SDLC_AGY_CLI="$bin/agy" AI_SDLC_OPENCODE_CLI=/nonexistent \
    bash "$DOCTOR" "$dir" 2>&1 | grep -q '^FAIL superpowers_single_pinned: antigravity' \
    || { fail "broken agy not reported without --tool"; return; }
  bash "$DOCTOR" --tool bogus "$dir" >/dev/null 2>&1; rc=$?
  if [ "$rc" = 2 ]; then pass; else fail "--tool bogus rc=$rc (want 2)"; fi
}

# ---- runner (keep last) ----
ONLY=""
if [ "${1:-}" = "--only" ]; then ONLY="${2:-}"; fi
CHECKS=$(grep -E '^check_[a-z0-9_]+\(\)' "${BASH_SOURCE[0]}" | sed -E 's/\(\).*//')
if [ -n "$ONLY" ]; then
  if ! echo "$CHECKS" | grep -qx "check_$ONLY"; then
    echo "FAIL unknown check: $ONLY"; exit 1
  fi
  CHECKS="check_$ONLY"
fi
for c in $CHECKS; do CURRENT="${c#check_}"; "$c"; done
[ "$FAILED" = 0 ] || exit 1
