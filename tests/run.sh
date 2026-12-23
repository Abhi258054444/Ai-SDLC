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

JSON_FILES=(.claude-plugin/plugin.json .claude-plugin/marketplace.json .antigravity-plugin/plugin.json .codex-plugin/plugin.json .agents/plugins/marketplace.json package.json)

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
    for (const f of [".claude-plugin/plugin.json",".antigravity-plugin/plugin.json",".codex-plugin/plugin.json","package.json"]) {
      const j=r(f); a.strictEqual(j.name,"ai-sdlc",f); a.strictEqual(j.version,"1.9.9",f);
    }
    const m=r(".claude-plugin/marketplace.json");
    a.strictEqual(m.name,"ai-sdlc"); a.strictEqual(m.plugins.length,2);
    const own=m.plugins.find(p=>p.name==="ai-sdlc"), sp=m.plugins.find(p=>p.name==="superpowers");
    a.ok(own&&sp); a.strictEqual(own.source,"./");
    a.deepStrictEqual(sp.source,{source:"url",url:"https://github.com/obra/superpowers.git",ref:"v7.0.2",sha:"22f0b463e7a5e579904dd6211a520321035526f7"});
    const cm=r(".agents/plugins/marketplace.json");
    a.strictEqual(cm.name,"ai-sdlc"); a.strictEqual(cm.plugins.length,2);
    const cown=cm.plugins.find(p=>p.name==="ai-sdlc"), csp=cm.plugins.find(p=>p.name==="superpowers");
    a.ok(cown&&csp); a.deepStrictEqual(cown.source,{source:"url",url:"./"});
    a.deepStrictEqual(csp.source,{source:"url",url:"https://github.com/obra/superpowers.git",ref:"v7.0.2"});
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

LEAK_PATTERN='/Users/|obmac|Ai_Native_Dev|logowiz|LogoWiz|com\.bg\.logomaker|com\.nra\.logomaker|Medium_Phone|Medium_Tablet|5xuhj0ry|harness/|ob-harness|BusinessCardContentProvider|FakeLogoRepository|isPurchasedAdFree|Logo Maker|Logo%sMaker|Summer Sale|llSheetGenerate|Logo Generator|ic_tool_generate|is_come_from_brand_kit|IS_COME_FROM_BRAND_KIT|User Coding Rule'

check_leak_check() {
  local hits
  hits=$(cd "$REPO" && grep -rInE "$LEAK_PATTERN" . \
    --exclude-dir=docs --exclude-dir=.git --exclude-dir=.superpowers --exclude-dir=.idea --exclude-dir=node_modules 2>/dev/null \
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
  [ "$(head -1 "$f")" = "<!-- ai-sdlc lifecycle rules v1.9.9 -->" ] || { fail "stamp line"; ok=0; }
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    grep -qE "^$i\. \*\*[^*]+\*\*" "$f" || { fail "rule $i missing or not bold-titled"; ok=0; }
  done
  for w in 'Before design approval' '--untracked-files=no' 'git commit -- <paths>' 'backup/' '.ai-sdlc/qa/' 'Testable behaviours' 'qa-check.md' 'qa-results.jsonl' 'max **10**' 'debug-mode-prompt.md' 'qa-log.md' 'git reset --soft START' 'QA: complete' 'QA: paused' 'Smart Pause' 'still same issue'; do
    grep -qF -- "$w" "$f" || { fail "missing: $w"; ok=0; }
  done
  grep -qF "project's \`.ai-sdlc/\` (\`rules/*\`" "$f" && { fail "rule 10 still sends project rules to .ai-sdlc/rules/*"; ok=0; }
  [ "$ok" = 1 ] && pass
}

check_skill_modes() {
  local f="$REPO/skills/sdlc-lifecycle/SKILL.md" h ok=1
  [ -f "$f" ] || { fail "missing $f"; return; }
  for h in '## start' '## resume' '## init' '## doctor' '## learn' '## fix'; do
    grep -qx -- "$h.*" "$f" || { fail "missing heading $h"; ok=0; }
  done
  grep -qF 'git rev-parse --show-toplevel' "$f" || { fail "missing git rev-parse --show-toplevel"; ok=0; }
  grep -qF 'managed_rules_current' "$f" || { fail "SKILL.md does not mention managed_rules_current"; ok=0; }
  grep -qF 'overwrites `profile.md`, `test-environment.md`, `qa-cases.md` or `qa-log.md`' "$f" || { fail "SKILL.md init does not say what --update never overwrites"; ok=0; }
  grep -qF '`rules/figma-check.md` or `rules/qa-check.md`' "$f" || { fail "SKILL.md learn does not protect qa-check.md"; ok=0; }
  for h in 'qa-check.md' 'qa-log.md' 'QA: complete' 'QA: paused' 'qa-report.sh' 'TC-A'; do
    grep -qF -- "$h" "$f" || { fail "SKILL.md missing: $h"; ok=0; }
  done
  grep -qF 'since `init --update` skips' "$f" && { fail "SKILL.md still says init --update skips rules"; ok=0; }
  [ "$ok" = 1 ] && pass
}

check_tool_notes() {
  local f="$REPO/skills/sdlc-lifecycle/references/tool-notes.md" w ok=1
  [ -f "$f" ] || { fail "missing $f"; return; }
  for w in 'Claude Code' 'OpenCode' 'Antigravity' 'superpowers:<name>' 'task artifact' 'Device driving for QA' 'invoke_subagent'; do
    grep -qF -- "$w" "$f" || { fail "missing: $w"; ok=0; }
  done
  [ "$ok" = 1 ] && pass
}

check_qa_prompts() {
  local d="$REPO/skills/sdlc-lifecycle/references" f w ok=1 spec
  for spec in 'qa-author-prompt.md|Testable behaviours|never|implementer|coverage' \
              'qa-runner-prompt.md|qa-results.jsonl|QA-01|flows/|unblocked not-run' \
              'debug-mode-prompt.md|[SDLC_DIAG]|uiautomator dump|systematic-debugging|root cause'; do
    f="$d/${spec%%|*}"; spec="${spec#*|}"
    [ -f "$f" ] || { fail "missing $f"; ok=0; continue; }
    while [ -n "$spec" ]; do
      w="${spec%%|*}"
      grep -qF -- "$w" "$f" || { fail "$f missing: $w"; ok=0; }
      case "$spec" in *'|'*) spec="${spec#*|}" ;; *) spec="" ;; esac
    done
  done
  if [ "$ok" = 1 ]; then
    local head re
    head=$(grep -m1 '^### TC-' "$d/qa-author-prompt.md")
    re=$(grep -m1 '^const HEADING' "$REPO/scripts/qa-report.mjs")
    if node -e '
      const re = eval(process.argv[1].replace(/^const HEADING = /, "").replace(/;\s*$/, ""));
      process.exit(re.test(process.argv[2]) ? 0 : 1);' "$re" "$head"; then pass
    else fail "qa-author-prompt.md sample heading does not match qa-report.mjs HEADING"; fi
  fi
}

TEMPLATE_FILES=(profile.md rules/code-practices.md rules/figma-check.md rules/qa-check.md rules/test-environment.md qa-cases.md qa-log.md)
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
    has_ids "$t/$set/.ai-sdlc/rules/code-practices.md" CP 24 || ok=0
    has_ids "$t/$set/.ai-sdlc/rules/figma-check.md" FC 18 || ok=0
    has_ids "$t/$set/.ai-sdlc/rules/test-environment.md" TE 10 || ok=0
    has_ids "$t/$set/.ai-sdlc/rules/qa-check.md" QA 18 || ok=0
    for f in rules/code-practices.md rules/figma-check.md rules/qa-check.md; do
      grep -qF 'Plugin-managed: change it in the Ai-SDLC repo (`sdlc-lifecycle learn`)' "$t/$set/.ai-sdlc/$f" \
        || { fail "$set/$f lacks the plugin-managed header"; ok=0; }
      grep -qE 'Edit this file when|next free number' "$t/$set/.ai-sdlc/$f" && { fail "$set/$f still says edit this file"; ok=0; }
    done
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
INIT="$REPO/scripts/init.sh"
PLUGIN_VER=$(sed -nE 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$REPO/.claude-plugin/plugin.json" | head -1)
MANAGED_RULES="rules/code-practices.md rules/figma-check.md rules/qa-check.md"

# managed_stamp <set> [version]: the line-1 stamp init.sh writes into a managed rule file
managed_stamp() {
  echo "<!-- ai-sdlc managed rules v${2:-$PLUGIN_VER} $1: generated from the ai-sdlc plugin, do not edit; change it in the Ai-SDLC repo -->"
}

# stamp_managed <dir> <set> [version]: rewrite the project's managed rule files as stamp + templates/<set> body
stamp_managed() {
  local f
  for f in $MANAGED_RULES; do
    { managed_stamp "$2" "${3:-}"; cat "$REPO/templates/$2/.ai-sdlc/$f"; } > "$1/.ai-sdlc/$f"
  done
}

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
  stamp_managed "$dir" android "${2:+${2#v}}"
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
  local dir out rc root
  dir=$(mkfixture doctor_from_subdir)
  bash "$INIT" --template generic "$dir" </dev/null >/dev/null 2>&1 || { fail "init failed"; return; }
  mkdir -p "$dir/src/main/deep"
  root=$(cd "$dir" && pwd -P)
  out=$(cd "$dir/src/main/deep" && bash "$DOCTOR" --project-only 2>&1); rc=$?
  if [ "$rc" = 0 ] && grep -qxF "PASS git_repo: $root" <<<"$out"; then pass; else fail "rc=$rc"; echo "$out"; fi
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
  out=$(AI_SDLC_CLAUDE_CLI=/nonexistent AI_SDLC_AGY_CLI=/nonexistent AI_SDLC_OPENCODE_CLI=/nonexistent AI_SDLC_CODEX_CLI=/nonexistent \
    bash "$DOCTOR" "$dir" 2>&1); rc=$?
  for t in claude antigravity opencode codex; do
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

check_version_cmp() {
  local a b want got ok=1
  while read -r a b want; do
    got=$( . "$REPO/scripts/version-lib.sh" 2>/dev/null && version_cmp "$a" "$b")
    [ "$got" = "$want" ] || { fail "version_cmp $a $b = '$got', want $want"; ok=0; }
  done <<'CASES'
1.2.1 1.2.1 0
v1.2.1 1.2.1 0
1.2.0 1.2.1 -1
1.10.0 1.9.9 1
2.0.0 1.99.99 1
v1.2.1-rc1 1.2.1 0
1.2.1 v1.9.9 -1
CASES
  [ "$ok" = 1 ] && pass
}

check_doctor_managed_rules_pass() {
  local dir out rc
  dir=$(mkinitfixture doctor_managed_rules_pass)
  out=$(bash "$DOCTOR" --project-only "$dir" 2>&1); rc=$?
  if [ "$rc" = 0 ] && grep -q '^PASS managed_rules_current' <<<"$out"; then pass; else fail "rc=$rc"; echo "$out"; fi
}

check_doctor_managed_rules_old() {
  local dir out rc line
  dir=$(mkinitfixture doctor_managed_rules_old)
  stamp_managed "$dir" android 0.9.0
  out=$(bash "$DOCTOR" --project-only "$dir" 2>&1); rc=$?
  line=$(grep '^FAIL managed_rules_current' <<<"$out")
  if [ "$rc" = 1 ] && grep -qF 'rules/code-practices.md' <<<"$line" && grep -qF 'init --update' <<<"$line"
  then pass; else fail "rc=$rc"; echo "$out"; fi
}

check_doctor_managed_rules_unstamped() {
  local dir out rc
  dir=$(mkinitfixture doctor_managed_rules_unstamped)
  cp "$REPO/templates/android/.ai-sdlc/rules/code-practices.md" "$REPO/templates/android/.ai-sdlc/rules/figma-check.md" \
    "$dir/.ai-sdlc/rules/"
  out=$(bash "$DOCTOR" --project-only "$dir" 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -q '^FAIL managed_rules_current' <<<"$out"; then pass; else fail "rc=$rc"; echo "$out"; fi
}

# project stamped by a newer plugin than this tool's: INFO, never FAIL
check_doctor_plugin_older() {
  local dir out rc n
  dir=$(mkinitfixture doctor_plugin_older v9.0.0)
  out=$(bash "$DOCTOR" --project-only "$dir" 2>&1); rc=$?
  n=$(grep -c '^INFO plugin_older_than_project' <<<"$out")
  if [ "$rc" = 0 ] && [ "$n" -ge 2 ] && grep -q 'lifecycle-rules.md' <<<"$out" && ! grep -q '^FAIL' <<<"$out"
  then pass; else fail "rc=$rc n=$n"; echo "$out"; fi
}

# fake CLIs: claude reports a correct pinned setup, agy fails; --tool claude must ignore agy
check_doctor_tool_filter() {
  local dir bin out rc
  dir=$(mkinitfixture doctor_tool_filter); bin="$dir.bin"
  rm -rf "$bin"; mkdir -p "$bin"
  cat > "$bin/claude" <<'FAKE'
#!/bin/bash
echo '[{"id":"superpowers@ai-sdlc","version":"7.0.2","scope":"user","enabled":true},{"id":"superpowers@claude-plugins-official","version":"7.0.2","scope":"user","enabled":false},{"id":"ai-sdlc@ai-sdlc","version":"1.9.9","scope":"user","enabled":true}]'
FAKE
  printf '#!/bin/bash\nexit 3\n' > "$bin/agy"
  chmod +x "$bin/claude" "$bin/agy"
  out=$(AI_SDLC_CLAUDE_CLI="$bin/claude" AI_SDLC_AGY_CLI="$bin/agy" AI_SDLC_OPENCODE_CLI=/nonexistent AI_SDLC_CODEX_CLI=/nonexistent \
    bash "$DOCTOR" --tool claude "$dir" 2>&1); rc=$?
  if [ "$rc" != 0 ] || grep -q 'antigravity\|opencode\|codex' <<<"$out" \
      || ! grep -q '^PASS superpowers_single_pinned: claude' <<<"$out"; then
    fail "--tool claude rc=$rc"; echo "$out"; return
  fi
  # sanity: without --tool the broken agy is reported
  AI_SDLC_CLAUDE_CLI="$bin/claude" AI_SDLC_AGY_CLI="$bin/agy" AI_SDLC_OPENCODE_CLI=/nonexistent AI_SDLC_CODEX_CLI=/nonexistent \
    bash "$DOCTOR" "$dir" 2>&1 | grep -q '^FAIL superpowers_single_pinned: antigravity' \
    || { fail "broken agy not reported without --tool"; return; }
  bash "$DOCTOR" --tool bogus "$dir" >/dev/null 2>&1; rc=$?
  if [ "$rc" = 2 ]; then pass; else fail "--tool bogus rc=$rc (want 2)"; fi
}

# doctor: OpenCode rejects prefix-matched tags (#v7.0.20, #v1.9.9-rc1), accepts my-superpowers@ boundary and
# delimited specs, and fails on duplicate/wrong ai-sdlc@ specs
check_doctor_opencode_edge_cases() {
  local dir bin out rc
  dir=$(mkinitfixture doctor_opencode_edge_cases); bin="$dir.bin"
  rm -rf "$bin"; mkdir -p "$bin"
  chmod +x "$bin" 2>/dev/null || true

  # 1. prefix/substring false match (#v7.0.20 and #v1.9.9-rc1)
  cat > "$bin/opencode" <<'FAKE'
#!/bin/bash
printf '%s\n' \
  'superpowers@git+https://github.com/obra/superpowers.git#v7.0.20' \
  'ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.9.9-rc1'
FAKE
  chmod +x "$bin/opencode"
  out=$(AI_SDLC_CLAUDE_CLI=/nonexistent AI_SDLC_AGY_CLI=/nonexistent AI_SDLC_OPENCODE_CLI="$bin/opencode" \
    bash "$DOCTOR" --tool opencode "$dir" 2>&1); rc=$?
  if [ "$rc" != 1 ] || ! grep -q '^FAIL superpowers_single_pinned: opencode:' <<<"$out" \
      || ! grep -q '^FAIL ai_sdlc_installed: opencode:' <<<"$out"; then
    fail "prefix tags should fail (rc=$rc)"; echo "$out"; return
  fi

  # 2. word boundary (my-superpowers@ ignored) and trailing delimiters (quotes/commas/parens)
  cat > "$bin/opencode" <<'FAKE'
#!/bin/bash
printf '%s\n' \
  '("my-superpowers@git+https://example.com/x.git", "superpowers@git+https://github.com/obra/superpowers.git#v7.0.2", "ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.9.9")'
FAKE
  chmod +x "$bin/opencode"
  out=$(AI_SDLC_CLAUDE_CLI=/nonexistent AI_SDLC_AGY_CLI=/nonexistent AI_SDLC_OPENCODE_CLI="$bin/opencode" \
    bash "$DOCTOR" --tool opencode "$dir" 2>&1); rc=$?
  if [ "$rc" != 0 ] || ! grep -q '^PASS superpowers_single_pinned: opencode:' <<<"$out" \
      || ! grep -q '^PASS ai_sdlc_installed: opencode:' <<<"$out"; then
    fail "boundary/delimited valid list failed (rc=$rc)"; echo "$out"; return
  fi

  # 3. extra wrong-version ai-sdlc@ spec alongside valid one
  cat > "$bin/opencode" <<'FAKE'
#!/bin/bash
printf '%s\n' \
  'superpowers@git+https://github.com/obra/superpowers.git#v7.0.2' \
  'ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.9.9' \
  'ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v0.9.0'
FAKE
  chmod +x "$bin/opencode"
  out=$(AI_SDLC_CLAUDE_CLI=/nonexistent AI_SDLC_AGY_CLI=/nonexistent AI_SDLC_OPENCODE_CLI="$bin/opencode" \
    bash "$DOCTOR" --tool opencode "$dir" 2>&1); rc=$?
  if [ "$rc" != 1 ] || ! grep -q '^FAIL ai_sdlc_installed: opencode:' <<<"$out"; then
    fail "extra ai-sdlc spec should fail (rc=$rc)"; echo "$out"; return
  fi

  # 4. duplicate identical ai-sdlc@ spec
  cat > "$bin/opencode" <<'FAKE'
#!/bin/bash
printf '%s\n' \
  'superpowers@git+https://github.com/obra/superpowers.git#v7.0.2' \
  'ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.9.9' \
  'ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.9.9'
FAKE
  chmod +x "$bin/opencode"
  out=$(AI_SDLC_CLAUDE_CLI=/nonexistent AI_SDLC_AGY_CLI=/nonexistent AI_SDLC_OPENCODE_CLI="$bin/opencode" \
    bash "$DOCTOR" --tool opencode "$dir" 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -q '^FAIL ai_sdlc_installed: opencode:' <<<"$out"; then pass
  else fail "duplicate ai-sdlc spec should fail (rc=$rc)"; echo "$out"; fi
}

# doctor: Claude & Antigravity check ai-sdlc version parity against plugin.json
check_doctor_ai_sdlc_version_mismatch() {
  local dir bin out rc
  dir=$(mkinitfixture doctor_ai_sdlc_version_mismatch); bin="$dir.bin"
  rm -rf "$bin"; mkdir -p "$bin"
  cat > "$bin/claude" <<'FAKE'
#!/bin/bash
echo '[{"id":"superpowers@ai-sdlc","version":"7.0.2","scope":"user","enabled":true},{"id":"ai-sdlc@ai-sdlc","version":"0.9.0","scope":"user","enabled":true}]'
FAKE
  cat > "$bin/agy" <<'FAKE'
#!/bin/bash
echo '[{"name":"superpowers","enabled":true,"version":"7.0.2","source":"local"},{"name":"ai-sdlc","enabled":true,"version":"0.9.0","source":"local"}]'
FAKE
  chmod +x "$bin/claude" "$bin/agy"

  out=$(AI_SDLC_CLAUDE_CLI="$bin/claude" AI_SDLC_AGY_CLI=/nonexistent AI_SDLC_OPENCODE_CLI=/nonexistent \
    bash "$DOCTOR" --tool claude "$dir" 2>&1); rc=$?
  if [ "$rc" != 1 ] || ! grep -q '^FAIL ai_sdlc_installed: claude:' <<<"$out"; then
    fail "claude ai-sdlc version mismatch should fail (rc=$rc)"; echo "$out"; return
  fi

  out=$(AI_SDLC_CLAUDE_CLI=/nonexistent AI_SDLC_AGY_CLI="$bin/agy" AI_SDLC_OPENCODE_CLI=/nonexistent \
    bash "$DOCTOR" --tool antigravity "$dir" 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -q '^FAIL ai_sdlc_installed: antigravity:' <<<"$out"; then pass
  else fail "antigravity ai-sdlc version mismatch should fail (rc=$rc)"; echo "$out"; fi
}

# doctor: Antigravity treats source "antigravity" (real agy local install) as local,
# while "antigravity-plugins-partners" still fails
check_doctor_agy_local_source() {
  local dir bin out rc
  dir=$(mkinitfixture doctor_agy_local_source); bin="$dir.bin"
  rm -rf "$bin"; mkdir -p "$bin"
  cat > "$bin/agy" <<'FAKE'
#!/bin/bash
echo '[{"name":"superpowers","enabled":true,"version":"7.0.2","source":"antigravity","path":"/tmp/sp"},{"name":"ai-sdlc","enabled":true,"version":"1.9.9","source":"antigravity","path":"/tmp/ai"}]'
FAKE
  chmod +x "$bin/agy"
  out=$(AI_SDLC_CLAUDE_CLI=/nonexistent AI_SDLC_AGY_CLI="$bin/agy" AI_SDLC_OPENCODE_CLI=/nonexistent \
    bash "$DOCTOR" --tool antigravity "$dir" 2>&1); rc=$?
  if [ "$rc" != 0 ] || ! grep -q '^PASS superpowers_single_pinned: antigravity:' <<<"$out" \
      || ! grep -q '^PASS ai_sdlc_installed: antigravity:' <<<"$out"; then
    fail "antigravity source should pass (rc=$rc)"; echo "$out"; return
  fi

  cat > "$bin/agy" <<'FAKE'
#!/bin/bash
echo '[{"name":"superpowers","enabled":true,"version":"7.0.2","source":"antigravity-plugins-partners"},{"name":"ai-sdlc","enabled":true,"version":"1.9.9","source":"antigravity"}]'
FAKE
  out=$(AI_SDLC_CLAUDE_CLI=/nonexistent AI_SDLC_AGY_CLI="$bin/agy" AI_SDLC_OPENCODE_CLI=/nonexistent \
    bash "$DOCTOR" --tool antigravity "$dir" 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -q '^FAIL superpowers_single_pinned: antigravity:' <<<"$out"; then pass
  else fail "antigravity-plugins-partners source should fail (rc=$rc)"; echo "$out"; fi
}

check_doctor_codex_cases() {
  local dir bin out rc
  dir=$(mkinitfixture doctor_codex_cases); bin="$dir.bin"
  rm -rf "$bin"; mkdir -p "$bin"
  cat > "$bin/codex" <<'FAKE'
#!/bin/bash
if [ "$1 $2 $3" = "mcp list --json" ]; then
  echo '[{"name":"figma-bridge","enabled":true}]'
else
  echo '{"installed":[{"pluginId":"superpowers@ai-sdlc","name":"superpowers","version":"7.0.2","installed":true,"enabled":true},{"pluginId":"ai-sdlc@ai-sdlc","name":"ai-sdlc","version":"1.9.9","installed":true,"enabled":true}]}'
fi
FAKE
  chmod +x "$bin/codex"
  out=$(AI_SDLC_CODEX_CLI="$bin/codex" bash "$DOCTOR" --tool codex "$dir" 2>&1); rc=$?
  if [ "$rc" != 0 ] || ! grep -q '^PASS superpowers_single_pinned: codex:' <<<"$out" \
      || ! grep -q '^PASS ai_sdlc_installed: codex:' <<<"$out" \
      || ! grep -q '^PASS figma_bridge_mcp: codex:' <<<"$out"; then
    fail "codex valid setup should pass (rc=$rc)"; echo "$out"; return
  fi

  cat > "$bin/codex" <<'FAKE'
#!/bin/bash
if [ "$1 $2 $3" = "mcp list --json" ]; then
  echo '[]'
else
  echo '{"installed":[{"pluginId":"superpowers@ai-sdlc","name":"superpowers","version":"7.0.2","installed":true,"enabled":true},{"pluginId":"superpowers@other","name":"superpowers","version":"7.0.0","installed":true,"enabled":true},{"pluginId":"ai-sdlc@ai-sdlc","name":"ai-sdlc","version":"0.9.0","installed":true,"enabled":true}]}'
fi
FAKE
  out=$(AI_SDLC_CODEX_CLI="$bin/codex" bash "$DOCTOR" --tool codex "$dir" 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -q '^FAIL superpowers_single_pinned: codex:' <<<"$out" \
      && grep -q '^FAIL ai_sdlc_installed: codex:' <<<"$out" \
      && grep -q '^FAIL figma_bridge_mcp: codex:' <<<"$out"; then pass
  else fail "codex duplicate superpowers / old ai-sdlc / missing figma-bridge should fail (rc=$rc)"; echo "$out"; fi
}

# ---- init ----
# mkandroidfixture <name>: git repo with settings.gradle and app/build.gradle (applicationId com.example.app,
# flavors V1 and V2); a fake emulator CLI listing one phone and one tablet AVD is at <dir>.bin/emulator
mkandroidfixture() {
  local dir; dir=$(mkfixture "$1")
  echo "include ':app'" > "$dir/settings.gradle"
  mkdir -p "$dir/app"
  cat > "$dir/app/build.gradle" <<'GRADLE'
android {
    defaultConfig {
        applicationId "com.example.app"
        applicationIdSuffix ".x"
        minSdkVersion 21
    }
    flavorDimensions "version"
    productFlavors {
        V1 {
            dimension "version"
            applicationId "com.example.app"
        }
        V2 {
            dimension "version"
            applicationId 'com.example.app.two'
        }
    }
}
GRADLE
  rm -rf "$dir.bin"; mkdir -p "$dir.bin"
  printf '#!/bin/bash\n[ "$1" = -list-avds ] || exit 9\necho Test_Phone_API_34\necho Test_Tablet_API_34\n' > "$dir.bin/emulator"
  chmod +x "$dir.bin/emulator"
  echo "$dir"
}

check_init_android_fixture() {
  local dir out rc te f ok=1
  dir=$(mkandroidfixture init_android_fixture)
  out=$(AI_SDLC_EMULATOR_CLI="$dir.bin/emulator" bash "$INIT" "$dir" </dev/null 2>&1); rc=$?
  [ "$rc" = 0 ] || { fail "init rc=$rc"; echo "$out"; return; }
  for f in "${TEMPLATE_FILES[@]}" lifecycle-rules.md; do
    [ -s "$dir/.ai-sdlc/$f" ] || { fail "missing .ai-sdlc/$f"; ok=0; }
  done
  te="$dir/.ai-sdlc/rules/test-environment.md"
  for w in 'com.example.app, com.example.app.two' 'assembleV1Debug' 'testV1DebugUnitTest' 'lintV1Debug' \
           'Flavors V1, V2' 'Test_Phone_API_34' 'Test_Tablet_API_34' '# Test environment (init_android_fixture)'; do
    grep -qF -- "$w" "$te" || { fail "test-environment lacks: $w"; ok=0; }
  done
  grep -qE '\{\{[A-Z_]+\}\}' "$dir/.ai-sdlc/"*.md "$dir/.ai-sdlc/rules/"*.md && { fail "placeholders left"; ok=0; }
  grep -qF '<!-- ai-sdlc:start -->' "$dir/AGENTS.md" || { fail "no AGENTS.md block"; ok=0; }
  grep -qF '.ai-sdlc/lifecycle-rules.md' "$dir/AGENTS.md" || { fail "block text"; ok=0; }
  out=$(bash "$DOCTOR" --project-only "$dir" 2>&1) || { fail "doctor rc=$?"; echo "$out"; ok=0; }
  [ "$ok" = 1 ] && pass
}

# Android repo whose directory path contains spaces still detects applicationId and productFlavors
check_init_android_path_with_spaces() {
  local dir out rc te ok=1
  dir=$(mkandroidfixture "init android spaces")
  out=$(AI_SDLC_EMULATOR_CLI="$dir.bin/emulator" bash "$INIT" "$dir" </dev/null 2>&1); rc=$?
  [ "$rc" = 0 ] || { fail "init rc=$rc"; echo "$out"; return; }
  te="$dir/.ai-sdlc/rules/test-environment.md"
  for w in 'com.example.app, com.example.app.two' 'assembleV1Debug' 'testV1DebugUnitTest' 'lintV1Debug' \
           'Flavors V1, V2' '# Test environment (init android spaces)'; do
    grep -qF -- "$w" "$te" || { fail "test-environment lacks: $w"; ok=0; }
  done
  grep -qF 'TODO(user): applicationId' "$te" && { fail "applicationId fell back to TODO(user)"; ok=0; }
  grep -qF 'TODO(user): product flavors' "$te" && { fail "flavors fell back to TODO(user)"; ok=0; }
  [ "$ok" = 1 ] || cat "$te"
  [ "$ok" = 1 ] && pass
}

# no emulator → AVD placeholders become TODO(user):
check_init_no_emulator() {
  local dir rc te
  dir=$(mkandroidfixture init_no_emulator)
  AI_SDLC_EMULATOR_CLI=/nonexistent bash "$INIT" "$dir" </dev/null >/dev/null 2>&1; rc=$?
  te="$dir/.ai-sdlc/rules/test-environment.md"
  if [ "$rc" = 0 ] && grep -qF 'TODO(user): phone AVD name' "$te" && grep -qF 'TODO(user): tablet AVD name' "$te"
  then pass; else fail "rc=$rc"; grep -n 'TE-05' "$te"; fi
}

check_init_idempotent() {
  local dir cp n ok=1
  dir=$(mkandroidfixture init_idempotent)
  AI_SDLC_EMULATOR_CLI=/nonexistent bash "$INIT" "$dir" </dev/null >/dev/null 2>&1 || { fail "first init"; return; }
  cp="$dir/.ai-sdlc/rules/code-practices.md"
  sed -i '' 's/\*\*CP-01\*\*/**CP-01** USER EDIT/' "$cp"
  echo 'outer text after the block' >> "$dir/AGENTS.md"
  AI_SDLC_EMULATOR_CLI=/nonexistent bash "$INIT" "$dir" </dev/null >/dev/null 2>&1 || { fail "second init"; return; }
  grep -qF '**CP-01** USER EDIT' "$cp" && { fail "edit to a plugin-managed file survived"; ok=0; }
  n=$(grep -cF '<!-- ai-sdlc:start -->' "$dir/AGENTS.md")
  [ "$n" = 1 ] || { fail "block count $n"; ok=0; }
  grep -qxF 'outer text after the block' "$dir/AGENTS.md" || { fail "outer text lost"; ok=0; }
  [ "$ok" = 1 ] && pass
}

check_init_update_refreshes_stamp() {
  local dir out rc
  dir=$(mkinitfixture init_update_refreshes_stamp v0.9.0)
  rm "$dir/.ai-sdlc/profile.md"
  bash "$INIT" --update "$dir" </dev/null >/dev/null 2>&1 || { fail "init --update rc=$?"; return; }
  [ -s "$dir/.ai-sdlc/profile.md" ] || { fail "--update did not create the missing profile.md"; return; }
  grep -qE '\{\{[A-Z_]+\}\}' "$dir/.ai-sdlc/profile.md" && { fail "profile.md placeholders left"; return; }
  out=$(bash "$DOCTOR" --project-only "$dir" 2>&1); rc=$?
  if [ "$rc" = 0 ] && grep -q '^PASS rules_stamp_current' <<<"$out" && grep -q '^PASS managed_rules_current' <<<"$out" \
      && [ "$(grep -cF '<!-- ai-sdlc:start -->' "$dir/AGENTS.md")" = 1 ]; then pass; else fail "rc=$rc"; echo "$out"; fi
}

# managed_is <dir> <set> <rel>: project file == stamp(<set>, plugin version) + templates/<set> body
managed_is() {
  cmp -s "$1/.ai-sdlc/$3" <({ managed_stamp "$2"; cat "$REPO/templates/$2/.ai-sdlc/$3"; })
}

# snapshot <dir>: checksums of every .ai-sdlc file (to prove nothing changed)
snapshot() { (cd "$1/.ai-sdlc" && find . -type f | sort | xargs cksum); }

check_init_managed_fresh() {
  local dir out f ok=1
  dir=$(mkandroidfixture init_managed_fresh_android)
  out=$(AI_SDLC_EMULATOR_CLI=/nonexistent bash "$INIT" "$dir" </dev/null 2>&1) || { fail "android init rc=$?"; echo "$out"; return; }
  for f in $MANAGED_RULES; do managed_is "$dir" android "$f" || { fail "android $f not stamp+template"; ok=0; }; done
  grep -qF 'created   .ai-sdlc/rules/code-practices.md' <<<"$out" || { fail "no created line"; ok=0; echo "$out"; }
  dir=$(mkfixture init_managed_fresh_generic)
  bash "$INIT" --template generic "$dir" </dev/null >/dev/null 2>&1 || { fail "generic init rc=$?"; return; }
  for f in $MANAGED_RULES; do managed_is "$dir" generic "$f" || { fail "generic $f not stamp+template"; ok=0; }; done
  [ "$ok" = 1 ] && pass
}

check_init_managed_update_old() {
  local dir out
  dir=$(mkinitfixture init_managed_update_old)
  stamp_managed "$dir" android 0.9.0
  out=$(bash "$INIT" --update "$dir" </dev/null 2>&1) || { fail "rc=$?"; echo "$out"; return; }
  if grep -qF "updated   .ai-sdlc/rules/code-practices.md (v0.9.0 → v$PLUGIN_VER)" <<<"$out" \
      && managed_is "$dir" android rules/code-practices.md && managed_is "$dir" android rules/figma-check.md
  then pass; else fail; echo "$out"; fi
}

check_init_managed_unchanged() {
  local dir out
  dir=$(mkinitfixture init_managed_unchanged)
  out=$(bash "$INIT" --update "$dir" </dev/null 2>&1) || { fail "rc=$?"; echo "$out"; return; }
  if grep -qF 'unchanged .ai-sdlc/rules/figma-check.md' <<<"$out"; then pass; else fail; echo "$out"; fi
}

# a project initialized before managed files existed: unstamped, locally edited → replaced and stamped
check_init_managed_unstamped() {
  local dir out cp
  dir=$(mkinitfixture init_managed_unstamped)
  cp="$dir/.ai-sdlc/rules/code-practices.md"
  cp "$REPO/templates/android/.ai-sdlc/rules/code-practices.md" "$cp"
  sed -i '' 's/\*\*CP-01\*\*/**CP-01** USER EDIT/' "$cp"
  out=$(bash "$INIT" --update "$dir" </dev/null 2>&1) || { fail "rc=$?"; echo "$out"; return; }
  if grep -qF 'updated   .ai-sdlc/rules/code-practices.md (stamped)' <<<"$out" && ! grep -qF 'USER EDIT' "$cp" \
      && managed_is "$dir" android rules/code-practices.md; then pass; else fail; echo "$out"; fi
}

check_init_managed_generic_kept() {
  local dir f ok=1
  dir=$(mkfixture init_managed_generic_kept)
  bash "$INIT" --template generic "$dir" </dev/null >/dev/null 2>&1 || { fail "init rc=$?"; return; }
  bash "$INIT" --update "$dir" </dev/null >/dev/null 2>&1 || { fail "update rc=$?"; return; }
  for f in $MANAGED_RULES; do managed_is "$dir" generic "$f" || { fail "$f is not generic after --update"; ok=0; }; done
  [ "$ok" = 1 ] && pass
}

check_init_managed_no_downgrade() {
  local dir out before
  dir=$(mkinitfixture init_managed_no_downgrade v9.0.0)
  before=$(snapshot "$dir")
  out=$(bash "$INIT" --update "$dir" </dev/null 2>&1) || { fail "rc=$?"; echo "$out"; return; }
  if grep -qF "kept      .ai-sdlc/rules/code-practices.md (project v9.0.0 is newer than plugin v$PLUGIN_VER: update the plugin in this tool)" <<<"$out" \
      && grep -qF "kept      .ai-sdlc/lifecycle-rules.md (project v9.0.0 is newer than plugin v$PLUGIN_VER" <<<"$out" \
      && [ "$(snapshot "$dir")" = "$before" ]; then pass; else fail; echo "$out"; fi
}

check_init_managed_mixed_sets() {
  local dir rc before
  dir=$(mkinitfixture init_managed_mixed_sets)
  { managed_stamp generic; cat "$REPO/templates/generic/.ai-sdlc/rules/figma-check.md"; } > "$dir/.ai-sdlc/rules/figma-check.md"
  before=$(snapshot "$dir")
  bash "$INIT" --update "$dir" </dev/null >/dev/null 2>"$dir.err"; rc=$?
  if [ "$rc" = 1 ] && grep -qF 'different template sets' "$dir.err" && [ "$(snapshot "$dir")" = "$before" ]
  then pass; else fail "rc=$rc"; cat "$dir.err"; fi
}

check_init_managed_empty_file() {
  local dir
  dir=$(mkinitfixture init_managed_empty_file)
  : > "$dir/.ai-sdlc/rules/code-practices.md"
  bash "$INIT" --update "$dir" </dev/null >/dev/null 2>&1 || { fail "rc=$?"; return; }
  if managed_is "$dir" android rules/code-practices.md; then pass; else fail; head -2 "$dir/.ai-sdlc/rules/code-practices.md"; fi
}

# --update on a project from before the QA stage: creates the QA files, leaves the project-owned ones alone
check_init_update_adds_qa_files() {
  local dir out sum_profile sum_te ok=1
  dir=$(mkinitfixture init_update_adds_qa_files)
  rm "$dir/.ai-sdlc/rules/qa-check.md" "$dir/.ai-sdlc/qa-cases.md" "$dir/.ai-sdlc/qa-log.md"
  sum_profile=$(cksum < "$dir/.ai-sdlc/profile.md"); sum_te=$(cksum < "$dir/.ai-sdlc/rules/test-environment.md")
  out=$(bash "$INIT" --update "$dir" </dev/null 2>&1) || { fail "rc=$?"; echo "$out"; return; }
  grep -qF "created   .ai-sdlc/rules/qa-check.md (android, plugin-managed v$PLUGIN_VER)" <<<"$out" || { fail "no created qa-check line"; ok=0; }
  grep -qF 'created   .ai-sdlc/qa-cases.md' <<<"$out" || { fail "no created qa-cases line"; ok=0; }
  grep -qF 'created   .ai-sdlc/qa-log.md' <<<"$out" || { fail "no created qa-log line"; ok=0; }
  managed_is "$dir" android rules/qa-check.md || { fail "qa-check.md not stamp+template"; ok=0; }
  [ "$sum_profile" = "$(cksum < "$dir/.ai-sdlc/profile.md")" ] || { fail "profile.md changed"; ok=0; }
  [ "$sum_te" = "$(cksum < "$dir/.ai-sdlc/rules/test-environment.md")" ] || { fail "test-environment.md changed"; ok=0; }
  [ "$ok" = 1 ] && pass || echo "$out"
}

# qa-log.md and qa-cases.md are project-owned: --update keeps their entries
check_init_keeps_qa_project_files() {
  local dir out before after
  dir=$(mkinitfixture init_keeps_qa_project_files)
  echo '### ESC-01 — test' >> "$dir/.ai-sdlc/qa-log.md"
  echo '### AR-01 — test' >> "$dir/.ai-sdlc/qa-cases.md"
  before=$(cd "$dir/.ai-sdlc" && cksum qa-log.md qa-cases.md)
  out=$(bash "$INIT" --update "$dir" </dev/null 2>&1) || { fail "rc=$?"; echo "$out"; return; }
  after=$(cd "$dir/.ai-sdlc" && cksum qa-log.md qa-cases.md)
  if [ "$before" = "$after" ] && grep -qF 'kept      .ai-sdlc/qa-log.md (already present)' <<<"$out"; then pass; else fail; echo "$out"; fi
}

check_doctor_missing_qa_files_hint() {
  local dir out rc ok=1
  dir=$(mkinitfixture doctor_missing_qa_files_hint)
  rm "$dir/.ai-sdlc/rules/qa-check.md"
  out=$(bash "$DOCTOR" --project-only "$dir" 2>&1); rc=$?
  { [ "$rc" = 1 ] && grep -qF 'FAIL ai_sdlc_files: missing .ai-sdlc/rules/qa-check.md (run sdlc-lifecycle init --update)' <<<"$out"; } \
    || { fail "update hint rc=$rc"; ok=0; echo "$out"; }
  dir=$(mkfixture doctor_missing_qa_files_hint_noinit)
  out=$(bash "$DOCTOR" --project-only "$dir" 2>&1)
  grep -qF '(run sdlc-lifecycle init)' <<<"$out" || { fail "init hint missing"; ok=0; echo "$out"; }
  [ "$ok" = 1 ] && pass
}

check_doctor_node_info() {
  local dir out ok=1
  dir=$(mkinitfixture doctor_node_info)
  out=$(bash "$DOCTOR" "$dir" 2>&1)
  grep -q '^INFO node:' <<<"$out" || { fail "no INFO node line"; ok=0; echo "$out"; }
  if ! PATH=/usr/bin:/bin command -v node >/dev/null 2>&1; then
    out=$(PATH=/usr/bin:/bin /bin/bash "$DOCTOR" "$dir" 2>&1)
    grep -qF 'INFO node: not found on PATH (needed only for the QA report)' <<<"$out" || { fail "no not-found text"; ok=0; echo "$out"; }
  fi
  [ "$ok" = 1 ] && pass
}

check_init_managed_one_stamped() {
  local dir
  dir=$(mkinitfixture init_managed_one_stamped)
  { managed_stamp generic; cat "$REPO/templates/generic/.ai-sdlc/rules/figma-check.md"; } > "$dir/.ai-sdlc/rules/figma-check.md"
  { managed_stamp generic; cat "$REPO/templates/generic/.ai-sdlc/rules/qa-check.md"; } > "$dir/.ai-sdlc/rules/qa-check.md"
  rm "$dir/.ai-sdlc/rules/code-practices.md"
  bash "$INIT" --update "$dir" </dev/null >/dev/null 2>&1 || { fail "rc=$?"; return; }
  if managed_is "$dir" generic rules/code-practices.md; then pass; else fail; fi
}

# pre-change android project whose module is not app/ (is_android fails): --update must keep android, read from
# the existing unstamped .ai-sdlc files, not fall back to generic
check_init_update_infers_android() {
  local dir f ok=1
  dir=$(mkfixture init_update_infers_android)
  echo "include ':mobile'" > "$dir/settings.gradle"; mkdir -p "$dir/mobile"; touch "$dir/mobile/build.gradle"
  cp -R "$REPO/templates/android/.ai-sdlc" "$dir/.ai-sdlc"
  cp "$REPO/skills/sdlc-lifecycle/references/lifecycle-rules.md" "$dir/.ai-sdlc/lifecycle-rules.md"
  bash "$INIT" --update "$dir" </dev/null >/dev/null 2>&1 || { fail "rc=$?"; return; }
  for f in $MANAGED_RULES; do managed_is "$dir" android "$f" || { fail "$f switched away from android"; ok=0; }; done
  [ "$ok" = 1 ] && pass
}

# spec 5.6: --update never overwrites the project-owned files, even when they were edited
check_init_update_keeps_project_files() {
  local dir ok=1
  dir=$(mkinitfixture init_update_keeps_project_files)
  echo 'PROFILE EDIT' >> "$dir/.ai-sdlc/profile.md"
  echo 'TE EDIT' >> "$dir/.ai-sdlc/rules/test-environment.md"
  bash "$INIT" --update "$dir" </dev/null >/dev/null 2>&1 || { fail "rc=$?"; return; }
  grep -qxF 'PROFILE EDIT' "$dir/.ai-sdlc/profile.md" || { fail "profile.md overwritten"; ok=0; }
  grep -qxF 'TE EDIT' "$dir/.ai-sdlc/rules/test-environment.md" || { fail "test-environment.md overwritten"; ok=0; }
  [ "$ok" = 1 ] && pass
}

check_init_template_flag_vs_stamp() {
  local dir rc
  dir=$(mkinitfixture init_template_flag_vs_stamp)
  bash "$INIT" --template generic "$dir" </dev/null >/dev/null 2>"$dir.err"; rc=$?
  if [ "$rc" = 0 ] && grep -qF 'using android from the existing stamp (ignoring --template generic)' "$dir.err" \
      && managed_is "$dir" android rules/code-practices.md; then pass; else fail "rc=$rc"; cat "$dir.err"; fi
}

check_init_no_plugin_version() {
  local plug dir rc
  plug="${TMPDIR:-/tmp}/ai-sdlc-tests/no_plugin_version_plugin"
  rm -rf "$plug"; mkdir -p "$plug"
  cp -R "$REPO/scripts" "$REPO/skills" "$REPO/templates" "$REPO/.claude-plugin" "$plug/"
  rm "$plug/.claude-plugin/plugin.json"
  dir=$(mkfixture init_no_plugin_version)
  bash "$plug/scripts/init.sh" --template generic "$dir" </dev/null >/dev/null 2>"$dir.err"; rc=$?
  if [ "$rc" = 1 ] && grep -qF 'plugin version unreadable' "$dir.err" && [ ! -e "$dir/.ai-sdlc" ]
  then pass; else fail "rc=$rc"; cat "$dir.err"; fi
}

check_init_claude_md_import() {
  local dir n
  dir=$(mkfixture init_claude_md_import)
  printf '# Claude notes\nsome text' > "$dir/CLAUDE.md"
  bash "$INIT" --template generic "$dir" </dev/null >/dev/null 2>&1 || { fail "first init"; return; }
  bash "$INIT" --template generic "$dir" </dev/null >/dev/null 2>&1 || { fail "second init"; return; }
  n=$(grep -cx '@AGENTS.md' "$dir/CLAUDE.md")
  if [ "$n" = 1 ] && grep -qx 'some text' "$dir/CLAUDE.md"; then pass; else fail "@AGENTS.md lines: $n"; cat "$dir/CLAUDE.md"; fi
}

# template not decidable without a terminal → exit 2 naming --template; --yes → generic
check_init_no_template() {
  local dir out rc
  dir=$(mkfixture init_no_template)
  out=$(bash "$INIT" "$dir" </dev/null 2>&1); rc=$?
  [ "$rc" = 2 ] && grep -qF -- '--template' <<<"$out" || { fail "rc=$rc"; echo "$out"; return; }
  [ -e "$dir/.ai-sdlc" ] && { fail "wrote files before exiting"; return; }
  bash "$INIT" --yes "$dir" </dev/null >/dev/null 2>&1; rc=$?
  if [ "$rc" = 0 ] && managed_is "$dir" generic rules/code-practices.md
  then pass; else fail "--yes rc=$rc"; fi
}

check_agents_block_text() {
  local dir
  dir=$(mkfixture agents_block_text)
  bash "$INIT" --template generic "$dir" </dev/null >/dev/null 2>&1 || { fail "init rc=$?"; return; }
  if grep -qF 'plugin-managed' "$dir/AGENTS.md" && grep -qF '`qa-check.md` are plugin-managed' "$dir/AGENTS.md"; then pass; else fail; cat "$dir/AGENTS.md"; fi
}

# CLAUDE.md symlinked to AGENTS.md → no self-import appended
check_init_claude_md_symlink() {
  local dir out rc
  dir=$(mkfixture init_claude_md_symlink)
  printf '# Agents\n' > "$dir/AGENTS.md"
  ln -s AGENTS.md "$dir/CLAUDE.md"
  out=$(bash "$INIT" --template generic "$dir" </dev/null 2>&1); rc=$?
  if [ "$rc" = 0 ] && [ -L "$dir/CLAUDE.md" ] && ! grep -q '@AGENTS.md' "$dir/AGENTS.md" \
      && grep -q '^kept *CLAUDE.md' <<<"$out"; then pass; else fail "rc=$rc"; echo "$out"; cat "$dir/AGENTS.md"; fi
}

# markers mentioned inside prose lines are not block boundaries; the real block is replaced, prose kept
check_init_agents_md_prose_markers() {
  local dir out rc n ok=1
  dir=$(mkfixture init_agents_md_prose_markers)
  cat > "$dir/AGENTS.md" <<'MD'
A
Docs: the block sits between <!-- ai-sdlc:start --> and <!-- ai-sdlc:end --> lines.
USER TEXT
  <!-- ai-sdlc:start -->
old block text
<!-- ai-sdlc:end -->  
B mentions <!-- ai-sdlc:start --> once
MD
  out=$(bash "$INIT" --template generic "$dir" </dev/null 2>&1); rc=$?
  [ "$rc" = 0 ] || { fail "rc=$rc"; echo "$out"; return; }
  for w in A 'USER TEXT' 'B mentions <!-- ai-sdlc:start --> once' \
           'Docs: the block sits between <!-- ai-sdlc:start --> and <!-- ai-sdlc:end --> lines.'; do
    grep -qxF -- "$w" "$dir/AGENTS.md" || { fail "lost: $w"; ok=0; }
  done
  grep -qF 'old block text' "$dir/AGENTS.md" && { fail "old block not replaced"; ok=0; }
  n=$(grep -cxF '<!-- ai-sdlc:start -->' "$dir/AGENTS.md")
  [ "$n" = 1 ] || { fail "whole-line start markers: $n"; ok=0; }
  grep -qF '.ai-sdlc/lifecycle-rules.md' "$dir/AGENTS.md" || { fail "no block text"; ok=0; }
  [ "$ok" = 1 ] || { cat "$dir/AGENTS.md"; return; }
  pass
}

# existing AGENTS.md without a block (only a prose mention) → block appended, earlier content kept
check_init_agents_md_append() {
  local dir rc
  dir=$(mkfixture init_agents_md_append)
  printf '# Team rules\nKeep this line.\nWe add <!-- ai-sdlc:start --> blocks via init.' > "$dir/AGENTS.md"
  bash "$INIT" --template generic "$dir" </dev/null >/dev/null 2>&1; rc=$?
  if [ "$rc" = 0 ] && [ "$(head -2 "$dir/AGENTS.md")" = "$(printf '# Team rules\nKeep this line.')" ] \
      && grep -qxF 'We add <!-- ai-sdlc:start --> blocks via init.' "$dir/AGENTS.md" \
      && [ "$(grep -cxF '<!-- ai-sdlc:start -->' "$dir/AGENTS.md")" = 1 ] \
      && [ "$(tail -1 "$dir/AGENTS.md")" = '<!-- ai-sdlc:end -->' ]; then pass
  else fail "rc=$rc"; cat "$dir/AGENTS.md"; fi
}

# --help prints the whole header, through the last line of the environment section
check_init_help() {
  local out
  out=$(bash "$INIT" --help 2>&1) || { fail "rc=$?"; return; }
  grep -qF 'a path that is not executable = emulator absent' <<<"$out" && grep -q '^Usage: init.sh' <<<"$out" \
    && ! grep -q 'PLUGIN_DIR' <<<"$out" && pass || { fail; echo "$out" | tail -3; }
}

# ---- install ----
INSTALL="$REPO/scripts/install.sh"

# mkinstallstubs <name> [claude-list-json] [agy-list-json] [opencode-list-text]: temp dir with a fake HOME
# (<dir>/home) and fake claude/agy/opencode CLIs in <dir>/bin. Each stub appends "<cli> <args>" to
# <dir>/calls.log and answers the read-only list commands with the given state (default: nothing installed).
mkinstallstubs() {
  local dir="${TMPDIR:-/tmp}/ai-sdlc-tests/$1" c
  rm -rf "$dir"; mkdir -p "$dir/bin" "$dir/home"
  printf '%s\n' "${2:-[]}" > "$dir/claude.json"
  printf '%s\n' "${3:-[]}" > "$dir/agy.json"
  printf '%s\n' "${4:-No plugins found}" > "$dir/opencode.txt"
  local codex_default='{"installed":[]}'
  printf '%s\n' "${5:-$codex_default}" > "$dir/codex.json"
  echo '[]' > "$dir/claude-mkt.json"
  echo '{"marketplaces":[]}' > "$dir/codex-mkt.json"
  echo '[]' > "$dir/codex-mcp.json"
  for c in claude agy opencode codex; do
    cat > "$dir/bin/$c" <<STUB
#!/bin/bash
echo "$c \$*" >> "$dir/calls.log"
echo "$c \$* @ \$(pwd -P)" >> "$dir/cwd.log"
case "$c \$*" in
  "claude plugin list --json") cat "$dir/claude.json" ;;
  "claude plugin marketplace list --json") cat "$dir/claude-mkt.json" ;;
  "agy plugin list --json") cat "$dir/agy.json" ;;
  "opencode plugin list") cat "$dir/opencode.txt" ;;
  "codex plugin list --marketplace ai-sdlc --json") cat "$dir/codex.json" ;;
  "codex plugin marketplace list --json") cat "$dir/codex-mkt.json" ;;
  "codex mcp list --json") cat "$dir/codex-mcp.json" ;;
esac
exit 0
STUB
    chmod +x "$dir/bin/$c"
  done
  : > "$dir/calls.log"
  echo "$dir"
}

# run_install <stubdir> <args...>: install.sh with the stub CLIs and the fake HOME; the superpowers sha is
# taken from <stubdir>/sp.sha when mkvendor wrote one (a local stand-in clone cannot have the real sha)
run_install() {
  local d="$1"; shift
  HOME="$d/home" AI_SDLC_CLAUDE_CLI="$d/bin/claude" AI_SDLC_AGY_CLI="$d/bin/agy" \
    AI_SDLC_OPENCODE_CLI="$d/bin/opencode" AI_SDLC_CODEX_CLI="$d/bin/codex" \
    AI_SDLC_SUPERPOWERS_SHA="$(cat "$d/sp.sha" 2>/dev/null)" bash "$INSTALL" "$@"
}

# fingerprint of the real user-level state: Claude settings, OpenCode global config, agy plugin list
real_tool_state() {
  local f
  for f in "$HOME/.claude/settings.json" "$HOME/.config/opencode/opencode.json" "$HOME/.config/opencode/opencode.jsonc"; do
    if [ -f "$f" ]; then echo "$f $(shasum "$f" | cut -d' ' -f1)"; else echo "$f absent"; fi
  done
  if command -v agy >/dev/null 2>&1; then agy plugin list --json 2>&1 | shasum; else echo "agy absent"; fi
}

check_install_dry_run() {
  local d before after out rc want got v sp ai
  d=$(mkinstallstubs install_dry_run)
  before=$(real_tool_state)
  out=$(run_install "$d" --dry-run all </dev/null 2>&1); rc=$?
  after=$(real_tool_state)
  v=$(sed -nE 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$REPO/.claude-plugin/plugin.json" | head -1)
  sp="$d/home/.ai-sdlc/vendor/superpowers-7.0.2"; ai="$d/home/.ai-sdlc/vendor/ai-sdlc-$v"
  want=$(cat <<WANT
+ claude plugin marketplace add Abhi258054444/Ai-SDLC
+ claude plugin install ai-sdlc@ai-sdlc
+ claude plugin install superpowers@ai-sdlc
+ claude plugin disable superpowers@claude-plugins-official
+ opencode plugin add superpowers@git+https://github.com/obra/superpowers.git#v7.0.2
+ opencode plugin add ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v$v
+ git clone --branch v7.0.2 --depth 1 https://github.com/obra/superpowers.git $sp
+ agy plugin uninstall superpowers
+ agy plugin install $sp
+ git clone --branch v$v --depth 1 https://github.com/Abhi258054444/Ai-SDLC.git $ai
+ agy plugin install $ai
+ codex plugin marketplace add Abhi258054444/Ai-SDLC
+ codex plugin add ai-sdlc@ai-sdlc
+ codex plugin add superpowers@ai-sdlc
+ codex mcp add figma-bridge -- npx -y @gethopp/figma-mcp-bridge
+ ln -sf $REPO/scripts/ai-sdlc $d/home/.local/bin/ai-sdlc
WANT
)
  got=$(grep '^+ ' <<<"$out")
  [ "$rc" = 0 ] || { fail "rc=$rc"; echo "$out"; return; }
  [ "$v" = 1.9.9 ] || { fail "plugin version $v"; return; }
  [ "$got" = "$want" ] || { fail "printed commands differ"; diff <(echo "$want") <(echo "$got"); return; }
  [ "$before" = "$after" ] || { fail "real tool state changed"; diff <(echo "$before") <(echo "$after"); return; }
  grep -vE '^(claude plugin list --json|claude plugin marketplace list --json|agy plugin list --json|opencode plugin list|codex plugin list --marketplace ai-sdlc --json|codex plugin marketplace list --json|codex mcp list --json)$' \
    "$d/calls.log" | grep -q . && { fail "mutating CLI call in dry-run:"; cat "$d/calls.log"; return; }
  [ -e "$d/home/.ai-sdlc" ] && { fail "dry-run created ~/.ai-sdlc"; return; }
  pass
}

# a real run without --yes and without a terminal refuses before calling any CLI
check_install_needs_tty() {
  local d out rc
  d=$(mkinstallstubs install_needs_tty)
  out=$(run_install "$d" claude </dev/null 2>&1); rc=$?
  if [ "$rc" = 2 ] && grep -qF -- '--yes' <<<"$out" && [ ! -s "$d/calls.log" ]; then pass
  else fail "rc=$rc"; echo "$out"; cat "$d/calls.log"; fi
}

check_install_usage() {
  local d rc1 rc2
  d=$(mkinstallstubs install_usage)
  run_install "$d" --dry-run bogus >/dev/null 2>&1; rc1=$?
  run_install "$d" --dry-run >/dev/null 2>&1; rc2=$?
  if [ "$rc1" = 2 ] && [ "$rc2" = 2 ]; then pass; else fail "bogus rc=$rc1, no tool rc=$rc2"; fi
}

# mkvendor <dir> <tag>: a local git repo whose HEAD carries <tag> (stands in for a finished clone)
mkvendor() {
  mkdir -p "$1" && git -C "$1" init -q && git -C "$1" -c user.name=t -c user.email=t@t commit -q --allow-empty -m v \
    && git -C "$1" tag "$2"
}

# --yes against stubs: nothing installed in claude/opencode, agy has the unpinned partner superpowers;
# vendor clones already present → exactly the expected mutating calls, in order, and no git clone
check_install_yes_stubs() {
  local d out rc want got
  d=$(mkinstallstubs install_yes_stubs \
    '[{"id":"superpowers@claude-plugins-official","version":"7.0.2","scope":"user","enabled":true}]' \
    '[{"name":"superpowers","enabled":true,"version":"7.0.2-agy.x","source":"antigravity-plugins-partners"}]')
  mkvendor "$d/home/.ai-sdlc/vendor/superpowers-7.0.2" v7.0.2
  git -C "$d/home/.ai-sdlc/vendor/superpowers-7.0.2" rev-parse HEAD > "$d/sp.sha"
  mkvendor "$d/home/.ai-sdlc/vendor/ai-sdlc-1.9.9" v1.9.9
  out=$(run_install "$d" --yes all </dev/null 2>&1); rc=$?
  want=$(cat <<WANT
claude plugin marketplace add Abhi258054444/Ai-SDLC
claude plugin install ai-sdlc@ai-sdlc
claude plugin install superpowers@ai-sdlc
claude plugin disable superpowers@claude-plugins-official
opencode plugin add superpowers@git+https://github.com/obra/superpowers.git#v7.0.2
opencode plugin add ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.9.9
agy plugin uninstall superpowers
agy plugin install $d/home/.ai-sdlc/vendor/superpowers-7.0.2
agy plugin install $d/home/.ai-sdlc/vendor/ai-sdlc-1.9.9
codex plugin marketplace add Abhi258054444/Ai-SDLC
codex plugin add ai-sdlc@ai-sdlc
codex plugin add superpowers@ai-sdlc
codex mcp add figma-bridge -- npx -y @gethopp/figma-mcp-bridge
WANT
)
  got=$(grep -vE ' (list|marketplace list)( --marketplace ai-sdlc)?( --json)?$' "$d/calls.log")
  [ "$rc" = 0 ] || { fail "rc=$rc"; echo "$out"; return; }
  [ "$got" = "$want" ] || { fail "calls differ"; diff <(echo "$want") <(echo "$got"); return; }
  grep -qF 'skip git clone superpowers' <<<"$out" || { fail "vendor clone not skipped"; echo "$out"; return; }
  pass
}

# everything already in place → exactly one skip line per step (10), no mutating call
check_install_all_in_place() {
  local d out rc
  d=$(mkinstallstubs install_idempotent \
    '[{"id":"superpowers@ai-sdlc","version":"7.0.2","scope":"user","enabled":true},{"id":"superpowers@claude-plugins-official","version":"7.0.2","scope":"user","enabled":false},{"id":"ai-sdlc@ai-sdlc","version":"1.9.9","scope":"user","enabled":true}]' \
    '[{"name":"superpowers","enabled":true,"version":"7.0.2","source":"local"},{"name":"ai-sdlc","enabled":true,"version":"1.9.9","source":"local"}]' \
    "$(printf 'superpowers@git+https://github.com/obra/superpowers.git#v7.0.2\nai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.9.9')" \
    '{"installed":[{"pluginId":"superpowers@ai-sdlc","name":"superpowers","version":"7.0.2","installed":true,"enabled":true},{"pluginId":"ai-sdlc@ai-sdlc","name":"ai-sdlc","version":"1.9.9","installed":true,"enabled":true}]}')
  echo '[{"name":"ai-sdlc","source":"github","repo":"Abhi258054444/Ai-SDLC"}]' > "$d/claude-mkt.json"
  echo '{"marketplaces":[{"name":"ai-sdlc"}]}' > "$d/codex-mkt.json"
  echo '[{"name":"figma-bridge","enabled":true}]' > "$d/codex-mcp.json"
  mkvendor "$d/home/.ai-sdlc/vendor/superpowers-7.0.2" v7.0.2
  git -C "$d/home/.ai-sdlc/vendor/superpowers-7.0.2" rev-parse HEAD > "$d/sp.sha"
  mkvendor "$d/home/.ai-sdlc/vendor/ai-sdlc-1.9.9" v1.9.9
  mkdir -p "$d/home/.local/bin" && ln -sf "$REPO/scripts/ai-sdlc" "$d/home/.local/bin/ai-sdlc"
  out=$(run_install "$d" --yes all </dev/null 2>&1); rc=$?
  if [ "$rc" = 0 ] && ! grep -vE ' (list|marketplace list)( --marketplace ai-sdlc)?( --json)?$' "$d/calls.log" | grep -q . \
      && [ "$(grep -c '^skip ' <<<"$out")" = 15 ] && ! grep -q '^+ ' <<<"$out"; then pass
  else fail "rc=$rc"; echo "$out"; cat "$d/calls.log"; fi
}

# a vendor folder carrying the v7.0.2 tag on another commit than the pinned sha is not used
check_install_vendor_wrong_sha() {
  local d out rc
  d=$(mkinstallstubs install_vendor_wrong_sha)
  mkvendor "$d/home/.ai-sdlc/vendor/superpowers-7.0.2" v7.0.2
  out=$(run_install "$d" --yes antigravity </dev/null 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -qF 'is not a clone at v7.0.2 (22f0b463e7a5e579904dd6211a520321035526f7)' <<<"$out" \
      && ! grep -q 'agy plugin install' "$d/calls.log"; then pass
  else fail "rc=$rc"; echo "$out"; cat "$d/calls.log"; fi
}

# mutating calls (stub log minus the read-only list commands)
mutating_calls() { grep -vE ' (list|marketplace list)( --marketplace ai-sdlc)?( --json)?$' "$1/calls.log"; }

# vendor_ready <stubdir>: both vendor clones present (no network), superpowers sha accepted
vendor_ready() {
  mkvendor "$1/home/.ai-sdlc/vendor/superpowers-7.0.2" v7.0.2
  git -C "$1/home/.ai-sdlc/vendor/superpowers-7.0.2" rev-parse HEAD > "$1/sp.sha"
  mkvendor "$1/home/.ai-sdlc/vendor/ai-sdlc-1.9.9" v1.9.9
}

# Claude mutating commands run from $HOME, not from the project the user is in (else auto-detected scope
# can write the project's settings and leave the user-scope official superpowers enabled)
check_install_claude_cwd_home() {
  local d proj home out rc bad
  d=$(mkinstallstubs install_claude_cwd_home \
    '[{"id":"superpowers@claude-plugins-official","version":"7.0.2","scope":"user","enabled":true}]')
  proj="$d/project"; mkdir -p "$proj"; git -C "$proj" init -q
  home=$(cd "$d/home" && pwd -P)
  out=$(cd "$proj" && run_install "$d" --yes claude </dev/null 2>&1); rc=$?
  [ "$rc" = 0 ] || { fail "rc=$rc"; echo "$out"; return; }
  grep -qxF "claude plugin disable superpowers@claude-plugins-official @ $home" "$d/cwd.log" \
    || { fail "disable not run from \$HOME"; cat "$d/cwd.log"; return; }
  bad=$(grep -vF " @ $home" "$d/cwd.log")
  [ -z "$bad" ] && pass || { fail "calls not from \$HOME:"; echo "$bad"; }
}

# OpenCode: an obra/superpowers spec at another ref is replaced by the pinned one
check_install_opencode_unpinned_obra() {
  local d out rc want
  d=$(mkinstallstubs install_opencode_unpinned_obra '[]' '[]' \
    "$(printf 'superpowers@git+https://github.com/obra/superpowers.git#v6.0.0\nai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.9.9')")
  out=$(run_install "$d" --yes opencode </dev/null 2>&1); rc=$?
  want=$(printf '%s\n' 'opencode plugin remove superpowers@git+https://github.com/obra/superpowers.git#v6.0.0' \
    'opencode plugin add superpowers@git+https://github.com/obra/superpowers.git#v7.0.2')
  if [ "$rc" = 0 ] && [ "$(mutating_calls "$d")" = "$want" ]; then pass
  else fail "rc=$rc"; echo "$out"; mutating_calls "$d"; fi
}

# OpenCode: removing #v7.0.20 / #v1.9.9-rc1 / #v7.0.2-rc1 must NOT skip adding the pinned #v7.0.2 / #v1.9.9
check_install_opencode_prefix_tag() {
  local d out rc want
  d=$(mkinstallstubs install_opencode_prefix_tag '[]' '[]' \
    "$(printf 'superpowers@git+https://github.com/obra/superpowers.git#v7.0.20\nai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.9.9-rc1')")
  out=$(run_install "$d" --yes opencode </dev/null 2>&1); rc=$?
  want=$(printf '%s\n' \
    'opencode plugin remove ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.9.9-rc1' \
    'opencode plugin remove superpowers@git+https://github.com/obra/superpowers.git#v7.0.20' \
    'opencode plugin add superpowers@git+https://github.com/obra/superpowers.git#v7.0.2' \
    'opencode plugin add ai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.9.9')
  if [ "$rc" != 0 ] || [ "$(mutating_calls "$d")" != "$want" ]; then
    fail "#v7.0.20/#v1.9.9-rc1 rc=$rc"; echo "$out"; mutating_calls "$d"; return
  fi

  d=$(mkinstallstubs install_opencode_prefix_tag_rc '[]' '[]' \
    "$(printf 'superpowers@git+https://github.com/obra/superpowers.git#v7.0.2-rc1\nai-sdlc@git+https://github.com/Abhi258054444/Ai-SDLC.git#v1.9.9')")
  out=$(run_install "$d" --yes opencode </dev/null 2>&1); rc=$?
  want=$(printf '%s\n' \
    'opencode plugin remove superpowers@git+https://github.com/obra/superpowers.git#v7.0.2-rc1' \
    'opencode plugin add superpowers@git+https://github.com/obra/superpowers.git#v7.0.2')
  if [ "$rc" = 0 ] && [ "$(mutating_calls "$d")" = "$want" ]; then pass
  else fail "#v7.0.2-rc1 rc=$rc"; echo "$out"; mutating_calls "$d"; fi
}

# OpenCode: a fork's superpowers spec is left alone and reported; the other tools still run
check_install_opencode_fork() {
  local d out rc
  d=$(mkinstallstubs install_opencode_fork '[]' '[]' \
    "$(printf 'plugins:\n  my-superpowers@git+https://example.com/x.git\n  superpowers@git+https://github.com/someone/superpowers.git\n')")
  vendor_ready "$d"
  out=$(run_install "$d" --yes all </dev/null 2>&1); rc=$?
  [ "$rc" = 1 ] || { fail "rc=$rc"; echo "$out"; return; }
  grep -qxF 'FAIL opencode: superpowers@git+https://github.com/someone/superpowers.git is installed; remove it yourself and rerun' <<<"$out" \
    || { fail "no FAIL line for the fork"; echo "$out"; return; }
  grep -qF 'my-superpowers' <<<"$out" && { fail "word boundary: my-superpowers matched"; echo "$out"; return; }
  mutating_calls "$d" | grep -q '^opencode ' && { fail "opencode was changed"; mutating_calls "$d"; return; }
  mutating_calls "$d" | grep -q '^claude plugin install ai-sdlc@ai-sdlc$' || { fail "claude not run"; return; }
  mutating_calls "$d" | grep -q '^agy plugin install ' || { fail "antigravity not run"; return; }
  mutating_calls "$d" | grep -q '^codex plugin add ai-sdlc@ai-sdlc$' || { fail "codex not run"; return; }
  pass
}

check_install_codex_cases() {
  local d out rc
  d=$(mkinstallstubs install_codex_wrong_version '[]' '[]' '' \
    '{"installed":[{"pluginId":"superpowers@ai-sdlc","name":"superpowers","version":"7.0.1","installed":true,"enabled":true},{"pluginId":"ai-sdlc@ai-sdlc","name":"ai-sdlc","version":"1.6.0","installed":true,"enabled":true}]}')
  echo '{"marketplaces":[{"name":"ai-sdlc"}]}' > "$d/codex-mkt.json"
  out=$(run_install "$d" --yes codex </dev/null 2>&1); rc=$?
  if [ "$rc" != 1 ] || ! grep -q '^FAIL codex: ai-sdlc@ai-sdlc 1.6.0' <<<"$out" \
      || ! grep -q '^FAIL codex: superpowers@ai-sdlc 7.0.1' <<<"$out"; then
    fail "codex wrong versions should fail (rc=$rc)"; echo "$out"; return
  fi

  d=$(mkinstallstubs install_codex_other_sp '[]' '[]' '' \
    '{"installed":[{"pluginId":"superpowers@other","name":"superpowers","version":"7.0.0","installed":true,"enabled":true}]}')
  out=$(run_install "$d" --yes codex </dev/null 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -q '^note: superpowers@other ' <<<"$out" \
      && mutating_calls "$d" | grep -q '^codex plugin add superpowers@ai-sdlc$'; then pass
  else fail "codex other superpowers should note and rc 1 (rc=$rc)"; echo "$out"; fi
}

# Antigravity: a local superpowers at another version is left alone and reported
check_install_agy_local_other_version() {
  local d out rc
  d=$(mkinstallstubs install_agy_local_other_version '[]' \
    '[{"name":"superpowers","enabled":true,"version":"7.0.1","source":"local","path":"/somewhere/superpowers"}]')
  vendor_ready "$d"
  out=$(run_install "$d" --yes antigravity </dev/null 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -qxF 'FAIL antigravity: superpowers 7.0.1 from local is installed; remove it yourself and rerun' <<<"$out" \
      && ! mutating_calls "$d" | grep -q .; then pass
  else fail "rc=$rc"; echo "$out"; mutating_calls "$d"; fi
}

# Antigravity: real agy local install reports source "antigravity" — 7.0.2 skips, 7.0.1 is foreign
check_install_agy_local_source() {
  local d out rc
  d=$(mkinstallstubs install_agy_local_source_ok '[]' \
    '[{"name":"superpowers","enabled":true,"version":"7.0.2","source":"antigravity","path":"/tmp/sp"},{"name":"ai-sdlc","enabled":true,"version":"1.9.9","source":"antigravity","path":"/tmp/ai"}]')
  vendor_ready "$d"
  out=$(run_install "$d" --yes antigravity </dev/null 2>&1); rc=$?
  if [ "$rc" != 0 ] || ! grep -qxF 'skip agy install superpowers: already done' <<<"$out" \
      || ! grep -qxF 'skip agy install ai-sdlc: already done' <<<"$out" || mutating_calls "$d" | grep -q .; then
    fail "source antigravity 7.0.2 should skip (rc=$rc)"; echo "$out"; mutating_calls "$d"; return
  fi

  d=$(mkinstallstubs install_agy_local_source_foreign '[]' \
    '[{"name":"superpowers","enabled":true,"version":"7.0.1","source":"antigravity","path":"/tmp/sp"}]')
  vendor_ready "$d"
  out=$(run_install "$d" --yes antigravity </dev/null 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -qxF 'FAIL antigravity: superpowers 7.0.1 from antigravity is installed; remove it yourself and rerun' <<<"$out" \
      && ! mutating_calls "$d" | grep -q .; then pass
  else fail "source antigravity 7.0.1 should be foreign (rc=$rc)"; echo "$out"; mutating_calls "$d"; fi
}

# Claude: another enabled superpowers (any scope, not the official one) → note and rc 1
check_install_claude_other_superpowers() {
  local d out rc
  d=$(mkinstallstubs install_claude_other_superpowers \
    '[{"id":"superpowers@someone-mkt","version":"7.0.0","scope":"project","enabled":true,"projectPath":"/p"}]')
  out=$(run_install "$d" --yes claude </dev/null 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -q '^note: superpowers@someone-mkt ' <<<"$out" \
      && mutating_calls "$d" | grep -q '^claude plugin install superpowers@ai-sdlc$'; then pass
  else fail "rc=$rc"; echo "$out"; fi
}

# Claude: superpowers@ai-sdlc at another version → FAIL with the update hint, never a silent skip
check_install_claude_sp_wrong_version() {
  local d out rc
  d=$(mkinstallstubs install_claude_sp_wrong_version \
    '[{"id":"superpowers@ai-sdlc","version":"7.0.1","scope":"user","enabled":true},{"id":"ai-sdlc@ai-sdlc","version":"1.9.9","scope":"user","enabled":true}]')
  echo '[{"name":"ai-sdlc"}]' > "$d/claude-mkt.json"
  out=$(run_install "$d" --yes claude </dev/null 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -qF 'run: claude plugin marketplace update ai-sdlc && claude plugin update superpowers@ai-sdlc' <<<"$out" \
      && grep -q '^FAIL claude: superpowers@ai-sdlc 7.0.1' <<<"$out" && ! grep -q '^skip claude install superpowers' <<<"$out"
  then pass; else fail "rc=$rc"; echo "$out"; fi
}

# Claude: ai-sdlc@ai-sdlc at another version → FAIL with the update hint, never a silent skip
check_install_claude_ai_wrong_version() {
  local d out rc
  d=$(mkinstallstubs install_claude_ai_wrong_version \
    '[{"id":"superpowers@ai-sdlc","version":"7.0.2","scope":"user","enabled":true},{"id":"ai-sdlc@ai-sdlc","version":"0.9.0","scope":"user","enabled":true}]')
  echo '[{"name":"ai-sdlc"}]' > "$d/claude-mkt.json"
  out=$(run_install "$d" --yes claude </dev/null 2>&1); rc=$?
  if [ "$rc" = 1 ] && grep -qF 'run: claude plugin marketplace update ai-sdlc && claude plugin update ai-sdlc@ai-sdlc' <<<"$out" \
      && grep -q '^FAIL claude: ai-sdlc@ai-sdlc 0.9.0 is installed, not 1.9.9;' <<<"$out" \
      && ! grep -q '^skip claude install ai-sdlc' <<<"$out"
  then pass; else fail "rc=$rc"; echo "$out"; fi
}

# ---- qa report ----
qa_report_setup() {
  QA_TMP="${TMPDIR:-/tmp}/ai-sdlc-tests/qa-report-$1"
  rm -rf "$QA_TMP"; mkdir -p "$QA_TMP"
  cp -R "$REPO"/tests/fixtures/qa-report/. "$QA_TMP/"
}

qa_report_data() {
  node -e '
    const h=require("fs").readFileSync(process.argv[1],"utf8");
    const m=h.match(/<script id="qa-data" type="application\/json">([\s\S]*?)<\/script>/);
    process.stdout.write(m?m[1]:"");' "$1"
}

check_qa_report_builds() {
  qa_report_setup builds
  local out rc=0 id ok=1
  out=$(bash "$REPO/scripts/qa-report.sh" "$QA_TMP" 2>/dev/null) || rc=$?
  [ "$rc" = 0 ] || { fail "exit $rc"; return; }
  [ -f "$QA_TMP/qa-report.html" ] || { fail "no qa-report.html"; return; }
  for id in TC-01 TC-02 TC-03 TC-04 TC-05 TC-06; do
    grep -qF "$id" "$QA_TMP/qa-report.html" || { fail "missing $id"; ok=0; }
  done
  echo "$out" | grep -qE '^qa-report: .*qa-report\.html \([0-9]+ items\)$' || { fail "stdout: $out"; ok=0; }
  [ "$ok" = 1 ] && pass
}

check_qa_report_bad_line() {
  qa_report_setup badline
  local err rc=0 ok=1
  err=$(bash "$REPO/scripts/qa-report.sh" "$QA_TMP" 2>&1 >/dev/null) || rc=$?
  [ "$rc" = 0 ] || { fail "exit $rc"; ok=0; }
  echo "$err" | grep -q 'qa-report: skipped line 8:' || { fail "no skipped line 8"; ok=0; }
  echo "$err" | grep -q 'qa-report: skipped line 9:' || { fail "no skipped line 9"; ok=0; }
  echo "$err" | grep -q 'qa-report: skipped line 17: round not a number' || { fail "no skipped line 17"; ok=0; }
  [ "$ok" = 1 ] && pass
}

check_qa_report_escapes() {
  qa_report_setup escapes
  bash "$REPO/scripts/qa-report.sh" "$QA_TMP" >/dev/null 2>&1
  local h="$QA_TMP/qa-report.html"
  if [ -f "$h" ] && ! grep -qF '<b>&"' "$h" && { grep -qF '&lt;b&gt;&amp;&quot;' "$h" || grep -qF '\u003cb>' "$h"; }
  then pass; else fail "title not escaped"; fi
}

check_qa_report_reopened() {
  qa_report_setup reopened
  bash "$REPO/scripts/qa-report.sh" "$QA_TMP" >/dev/null 2>&1
  if qa_report_data "$QA_TMP/qa-report.html" | node -e '
    const a=require("assert");
    const d=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const f=id=>d.items.find(i=>i.id===id);
    a.ok(f("TC-03")); a.strictEqual(f("TC-03").reopened,2); a.strictEqual(f("TC-03").debugged,true);
    a.strictEqual(f("TC-02").reopened,0);
    a.ok(f("TC-06")); a.strictEqual(f("TC-06").reopened,2);
    a.strictEqual(f("TC-02").fixedInRound,true);
    a.strictEqual(f("TC-05").status,"not-run");
    a.strictEqual(f("TC-01").deviceStatus.tablet.status,"not-run");
    a.notStrictEqual(f("TC-01").status,"pass");
    a.strictEqual(f("TC-01").deviceStatus.phone.figmaImage,"figma/100-1.png");
    a.strictEqual(f("TC-02").deviceStatus.phone.figmaImage,"");
    a.strictEqual(f("TC-02").deviceStatus.phone.figma,"100:2");
  ' >/dev/null 2>&1; then pass; else fail "data block assertions"; fi
}

check_qa_report_no_results() {
  qa_report_setup noresults
  rm -f "$QA_TMP/qa-results.jsonl"
  local rc=0 rc2=0 ok=1
  bash "$REPO/scripts/qa-report.sh" "$QA_TMP" >/dev/null 2>&1 || rc=$?
  [ "$rc" = 0 ] || { fail "exit $rc"; ok=0; }
  qa_report_data "$QA_TMP/qa-report.html" | node -e '
    const a=require("assert");
    const d=JSON.parse(require("fs").readFileSync(0,"utf8"));
    a.ok(d.items.length>=5); a.ok(d.items.every(i=>i.status==="not-run"));' >/dev/null 2>&1 \
    || { fail "items not all not-run"; ok=0; }
  bash "$REPO/scripts/qa-report.sh" "$QA_TMP/missing-dir" >/dev/null 2>&1 || rc2=$?
  [ "$rc2" = 2 ] || { fail "missing dir exit $rc2"; ok=0; }
  [ "$ok" = 1 ] && pass
}

check_qa_report_media_and_figma_arrays() {
  qa_report_setup media_norm
  mkdir -p "$QA_TMP/videos" "$QA_TMP/shots" "$QA_TMP/logs"
  : > "$QA_TMP/videos/TC-01-phone-r1.mp4"
  : > "$QA_TMP/shots/TC-01-phone-r1.png"
  : > "$QA_TMP/logs/TC-01-phone-r1.log"
  cp "$QA_TMP/figma/100-1.png" "$QA_TMP/figma/100-2.png"
  cat > "$QA_TMP/qa-results.jsonl" <<'JSONL'
{"id":"TC-01","title":"Check array & path norm","device":"phone","round":1,"status":"pass","priority":"P1","video":"docs/superpowers/qa/feat/videos/TC-01-phone-r1.mp4","screenshot":"docs/superpowers/qa/feat/shots/TC-01-phone-r1.png","figma":["100:1","100:2"],"evidence":"ok","log":"docs/superpowers/qa/feat/logs/TC-01-phone-r1.log","fix_commit":null,"debug":null}
{"id":"TC-02","title":"Check missing media warn","device":"phone","round":1,"status":"pass","priority":"P1","video":"videos/does-not-exist.mp4","screenshot":"shots/TC-01-phone-r1.png","figma":"100:1","evidence":"ok","log":null,"fix_commit":null,"debug":null}
JSONL
  local err rc=0 ok=1
  err=$(bash "$REPO/scripts/qa-report.sh" "$QA_TMP" 2>&1 >/dev/null) || rc=$?
  [ "$rc" = 0 ] || { fail "exit $rc"; ok=0; }
  echo "$err" | grep -q 'qa-report: warning: missing media for TC-02' || { fail "missing warning in stderr: $err"; ok=0; }
  grep -qF 'compare-pair' "$QA_TMP/qa-report.html" || { fail "missing compare-pair in html"; ok=0; }
  qa_report_data "$QA_TMP/qa-report.html" | node -e '
    const a=require("assert");
    const d=JSON.parse(require("fs").readFileSync(0,"utf8"));
    const tc1=d.items.find(i=>i.id==="TC-01").deviceStatus.phone;
    a.strictEqual(tc1.video,"videos/TC-01-phone-r1.mp4");
    a.strictEqual(tc1.screenshot,"shots/TC-01-phone-r1.png");
    a.strictEqual(tc1.log,"logs/TC-01-phone-r1.log");
    a.strictEqual(tc1.figmaImage,"figma/100-1.png");
    a.strictEqual(tc1.figmaImages.length,2);
    a.strictEqual(d.missingFiles.length,1);
    a.strictEqual(d.missingFiles[0].id,"TC-02");
  ' >/dev/null 2>&1 || { fail "media/figma array assertions failed"; ok=0; }
  [ "$ok" = 1 ] && pass
}

# ---- docs ----
check_docs_present() {
  local r="$REPO/README.md" u="$REPO/UPGRADE.md" install_sec h w ok=1
  [ -s "$r" ] || { fail "missing $r"; ok=0; }
  [ -s "$u" ] || { fail "missing $u"; ok=0; }
  [ "$ok" = 1 ] || return
  for h in 'Install' 'Start a feature' 'Resume' 'Set up a project' 'QA and fix mode' 'New teammate' 'Where to change rules'; do
    grep -qxF "## $h" "$r" || { fail "README.md missing section: ## $h"; ok=0; }
  done
  for w in 'sdlc-lifecycle fix' 'qa-report.html'; do
    grep -qF -- "$w" "$r" || { fail "README.md missing: $w"; ok=0; }
  done
  for w in 'qa-check.md' 'qa-log.md'; do
    grep -qF -- "$w" "$u" || { fail "UPGRADE.md missing: $w"; ok=0; }
  done
  install_sec=$(awk '/^## Install$/{in_sec=1; next} /^## /{in_sec=0} in_sec{print}' "$r")
  for w in 'Claude Code' 'OpenCode' 'Antigravity'; do
    grep -qF -- "$w" <<<"$install_sec" || { fail "README.md Install section missing: $w"; ok=0; }
  done
  for w in 'v7.0.2' 'sha' 'marketplace.json' 'install.sh' 'lifecycle-rules.md' 'stamp' 'tag'; do
    grep -qF -- "$w" "$u" || { fail "UPGRADE.md missing: $w"; ok=0; }
  done
  grep -qF 'install.sh claude' "$u" && { fail "UPGRADE.md still has false 'install.sh claude' guidance"; ok=0; }
  grep -qF 'rules/code-practices.md' "$u" && grep -qF 'never overwrites' "$u" \
    || { fail "UPGRADE.md does not describe the new --update scope"; ok=0; }
  grep -qF 'leaving `.ai-sdlc/profile.md` and `.ai-sdlc/rules/*` untouched' "$u" && { fail "UPGRADE.md still says rules untouched"; ok=0; }
  grep -qF 'never overwrites files you edited' "$r" && { fail "README.md still says init never overwrites rule files"; ok=0; }
  [ "$ok" = 1 ] && pass
}

check_workflow_engine() {
  local wf_js="$REPO/scripts/workflow.mjs" cli="$REPO/scripts/ai-sdlc" dir ok=1
  [ -f "$wf_js" ] || { fail "missing $wf_js"; return; }
  [ -x "$cli" ] || { fail "missing executable $cli"; return; }
  node --check "$wf_js" || { fail "workflow.mjs syntax error"; return; }
  "$cli" help | grep -q 'dashboard' || { fail "ai-sdlc help missing dashboard"; ok=0; }
  "$cli" help | grep -q 'attach' || { fail "ai-sdlc help missing attach"; ok=0; }
  "$cli" list --project "$REPO" | grep -q '"full-feature"' || { fail "ai-sdlc list missing full-feature"; ok=0; }

  dir=$(mkfixture workflow-engine)
  # Verify all three built-in starter workflows.
  for wf in full-feature quick-fix qa-only; do
    node "$wf_js" verify "$wf" --project "$dir" >/dev/null 2>&1 || { fail "verify failed for $wf"; ok=0; }
  done

  # Create a project-custom workflow with required file + retry loop.
  mkdir -p "$dir/.ai-sdlc/workflows"
  cat >"$dir/.ai-sdlc/workflows/custom-test.json" <<'JSON'
{
  "name": "custom-test",
  "description": "Custom test workflow",
  "steps": [
    {
      "id": "step-one",
      "title": "Create output file",
      "requireFiles": ["out/{feature}.txt"],
      "instructions": "Write out/{feature}.txt"
    },
    {
      "id": "compact-step",
      "type": "compact",
      "title": "Compact context",
      "dependsOn": ["step-one"],
      "keep": ["Keep out/{feature}.txt path"],
      "requireFiles": [".ai-sdlc/runs/{run}/handoff.md"],
      "instructions": "Save handoff note"
    },
    {
      "id": "step-two",
      "title": "Loop check",
      "dependsOn": ["compact-step"],
      "maxRounds": 2,
      "instructions": "Verify result"
    }
  ]
}
JSON

  node "$wf_js" list --project "$dir" | grep -q '"custom-test"' || { fail "list missing custom-test"; ok=0; }
  node "$wf_js" verify custom-test --project "$dir" >/dev/null 2>&1 || { fail "verify failed for custom-test"; ok=0; }
  AI_SDLC_NO_DASHBOARD=1 node "$wf_js" init custom-test --name run1 --feature demo --project "$dir" >/dev/null 2>&1 || { fail "init failed"; ok=0; }

  # First next hands out step-one.
  node "$wf_js" next --run run1 --project "$dir" | grep -q '"stepId": "step-one"' || { fail "next did not return step-one"; ok=0; }
  # Skipping ahead to step-two must fail.
  if node "$wf_js" done step-two --run run1 --project "$dir" >/dev/null 2>&1; then
    fail "done allowed skipping step-one"; ok=0
  fi
  # Completing step-one without required file must fail.
  if node "$wf_js" done step-one --run run1 --project "$dir" >/dev/null 2>&1; then
    fail "done allowed missing required file"; ok=0
  fi
  # Create required file -> done passes.
  mkdir -p "$dir/out" && echo "ok" >"$dir/out/demo.txt"
  node "$wf_js" done step-one --run run1 --summary "Created file" --project "$dir" >/dev/null 2>&1 || { fail "done failed after file created"; ok=0; }

  # compact-step returns kind=compact with keep list and requires handoff note.
  local compact_out
  compact_out=$(node "$wf_js" next --run run1 --project "$dir")
  grep -q '"kind": "compact"' <<<"$compact_out" || { fail "next did not return kind compact"; ok=0; }
  grep -q 'Keep out/demo.txt path' <<<"$compact_out" || { fail "compact step did not expand keep"; ok=0; }
  mkdir -p "$dir/.ai-sdlc/runs/run1" && echo "handoff" >"$dir/.ai-sdlc/runs/run1/handoff.md"
  node "$wf_js" done compact-step --run run1 --summary "Saved handoff" --project "$dir" >/dev/null 2>&1 || { fail "compact done failed"; ok=0; }

  # step-two round 1 fails -> round 2 retries -> round 2 passes -> finished.
  node "$wf_js" next --run run1 --project "$dir" | grep -q '"stepId": "step-two"' || { fail "next did not return step-two"; ok=0; }
  node "$wf_js" done step-two --run run1 --status fail --summary "Retry needed" --project "$dir" | grep -q '"willRetry": true' || { fail "fail round 1 did not trigger retry"; ok=0; }
  node "$wf_js" next --run run1 --project "$dir" | grep -q '"round": 2' || { fail "next did not advance to round 2"; ok=0; }
  node "$wf_js" done step-two --run run1 --status pass --summary "Fixed" --project "$dir" >/dev/null 2>&1 || { fail "done pass failed on round 2"; ok=0; }
  node "$wf_js" next --run run1 --project "$dir" | grep -q '"kind": "finished"' || { fail "next did not return finished"; ok=0; }
  node "$wf_js" status --run run1 --project "$dir" | grep -q '✓ step-one' || { fail "status missing checkmark"; ok=0; }
  [ -f "$dir/.ai-sdlc/runs/run1/events.jsonl" ] || { fail "events.jsonl not created under .ai-sdlc/runs/"; ok=0; }
  [ ! -d "$dir/.superpowers" ] || { fail "unexpected .superpowers dir created"; ok=0; }
  [ ! -d "$dir/docs" ] || { fail "unexpected docs dir created"; ok=0; }

  # Test --worktree isolation and cleanup inside .ai-sdlc/worktrees/.
  local wt_dir wt_out wt_init
  wt_dir=$(mkfixture workflow-worktree)
  git -C "$wt_dir" config user.email "test@example.com"
  git -C "$wt_dir" config user.name "Test"
  echo "init" >"$wt_dir/README.md"
  git -C "$wt_dir" add README.md
  git -C "$wt_dir" commit -qm "initial"
  wt_init=$(AI_SDLC_NO_DASHBOARD=1 node "$wf_js" init quick-fix --name wt-run --feature my-fix --worktree --project "$wt_dir" 2>&1) || { fail "worktree init failed: $wt_init"; ok=0; }
  [ -d "$wt_dir/.ai-sdlc/worktrees/wt-run" ] || { fail "worktree directory missing"; ok=0; }
  wt_out=$(node "$wf_js" next --run wt-run --project "$wt_dir")
  grep -q 'worktrees/wt-run' <<<"$wt_out" || { fail "next missing worktreePath"; ok=0; }
  grep -q 'feature/my-fix' <<<"$wt_out" || { fail "next missing branch"; ok=0; }
  node "$wf_js" status --run wt-run --project "$wt_dir" | grep -q 'Worktree:' || { fail "status missing worktree line"; ok=0; }
  node "$wf_js" cleanup --run wt-run --project "$wt_dir" >/dev/null 2>&1 || { fail "worktree cleanup failed"; ok=0; }
  [ ! -d "$wt_dir/.ai-sdlc/worktrees/wt-run" ] || { fail "worktree not removed by cleanup"; ok=0; }

  [ "$ok" = 1 ] && pass
}

check_dashboard() {
  local dash_js="$REPO/scripts/dashboard.mjs" dash_sh="$REPO/scripts/dashboard.sh" wf_js="$REPO/scripts/workflow.mjs" dir ok=1
  [ -f "$dash_js" ] && [ -f "$dash_sh" ] || { fail "missing dashboard scripts"; return; }
  node --check "$dash_js" || { fail "dashboard.mjs syntax error"; return; }

  dir=$(mkfixture dashboard-test)
  node "$wf_js" init quick-fix --name dash-run --feature dash-feat --project "$dir" >/dev/null 2>&1 || { fail "init dash-run failed"; return; }
  node "$wf_js" next --run dash-run --project "$dir" >/dev/null 2>&1
  sleep 1
  node "$wf_js" done start-checks --run dash-run --summary "Checked" --project "$dir" >/dev/null 2>&1
  mkdir -p "$dir/.ai-sdlc/specs" && echo "# Design Doc" >"$dir/.ai-sdlc/specs/dash-feat-design.md"
  echo "secret" >"$dir/outside.txt"

  if ! node -e '
    const { spawn } = require("node:child_process");
    const assert = require("node:assert");
    const proc = spawn("node", [process.argv[1], "--port", "0", "--project", process.argv[2]], { stdio: ["ignore", "pipe", "pipe"] });
    let buf = "";
    const timer = setTimeout(() => { proc.kill(); process.exit(1); }, 8000);
    proc.stdout.on("data", async (chunk) => {
      buf += chunk.toString();
      const m = buf.match(/http:\/\/127\.0\.0\.1:(\d+)/);
      if (!m) return;
      const base = m[0];
      try {
        const htmlRes = await fetch(base + "/");
        assert.strictEqual(htmlRes.status, 200);
        const html = await htmlRes.text();
        assert.ok(html.includes("Ai-SDLC Dashboard"));

        const apiRes = await fetch(base + "/api/runs");
        assert.strictEqual(apiRes.status, 200);
        const data = await apiRes.json();
        assert.strictEqual(data.runs.length, 1);
        assert.strictEqual(data.runs[0].run, "dash-run");
        assert.ok(data.runs[0].totalDurationMs >= 500, "expected stage duration >= 500ms");
        assert.ok(data.runs[0].artifacts.some(a => a.path === "specs/dash-feat-design.md"), "missing design artifact");

        const artRes = await fetch(base + "/api/artifact?path=" + encodeURIComponent("specs/dash-feat-design.md"));
        assert.strictEqual(artRes.status, 200);
        assert.ok((await artRes.text()).includes("# Design Doc"));

        // Path traversal outside .ai-sdlc/ must be blocked.
        const badRes = await fetch(base + "/api/artifact?path=" + encodeURIComponent("../outside.txt"));
        assert.strictEqual(badRes.status, 404);

        // Vendor xterm assets load locally.
        const xtermJs = await fetch(base + "/vendor/xterm.js");
        assert.strictEqual(xtermJs.status, 200);
        const xtermCss = await fetch(base + "/vendor/xterm.css");
        assert.strictEqual(xtermCss.status, 200);

        const sessRes = await fetch(base + "/api/sessions");
        assert.strictEqual(sessRes.status, 200);
        const sessList = await sessRes.json();
        assert.ok(Array.isArray(sessList));

        // Wait -> Decision Needed -> Decide flow.
        const { execSync } = require("node:child_process");
        const wfJs = require("node:path").join(require("node:path").dirname(process.argv[1]), "workflow.mjs");
        execSync(`node "${wfJs}" next --run dash-run --project "${process.argv[2]}"`);
        execSync(`node "${wfJs}" wait diagnose --run dash-run --question "Approve root cause?" --options "Approve,Reject" --artifact "specs/dash-feat-design.md" --project "${process.argv[2]}"`);
        const waitRes = await (await fetch(base + "/api/runs")).json();
        assert.strictEqual(waitRes.waitingCount, 1);
        assert.strictEqual(waitRes.runs[0].status, "waiting");
        assert.strictEqual(waitRes.runs[0].waiting.question, "Approve root cause?");

        const decRes = await fetch(base + "/api/decide", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ run: "dash-run", stepId: "diagnose", decision: "Approve", sendToTerminal: false })
        });
        assert.strictEqual(decRes.status, 200);
        const afterDec = await (await fetch(base + "/api/runs")).json();
        assert.strictEqual(afterDec.waitingCount, 0);
        assert.strictEqual(afterDec.runs[0].status, "running");
        assert.strictEqual(typeof afterDec.runs[0].tmuxAlive, "boolean");

        // Dashboard serves ?run= query param cleanly.
        const runPage = await fetch(base + "/?run=dash-run");
        assert.strictEqual(runPage.status, 200);
        const runPageHtml = await runPage.text();
        assert.ok(runPageHtml.includes("attachTmuxSession"));

        // If tmux is available, verify attach + deduplication + safe close (keeps tmux alive).
        let hasTmuxLocal = false;
        try { execSync("tmux -V", { stdio: "ignore" }); hasTmuxLocal = true; } catch {}
        if (hasTmuxLocal) {
          const tmpSess = "ai-sdlc-dash-test-" + process.pid;
          try {
            execSync(`tmux new-session -d -s "${tmpSess}" "sleep 30"`);
            const a1 = await fetch(base + "/api/terminals", {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify({ tool: "codex", run: "dash-run", tmuxSession: tmpSess }),
            });
            assert.strictEqual(a1.status, 200);
            const t1 = await a1.json();
            assert.strictEqual(t1.tmuxSession, tmpSess);
            const a2 = await fetch(base + "/api/terminals", {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify({ tool: "codex", run: "dash-run", tmuxSession: tmpSess }),
            });
            const t2 = await a2.json();
            assert.strictEqual(t2.id, t1.id, "duplicate tmux attach should reuse existing PTY");
            await fetch(base + "/api/terminals?id=" + encodeURIComponent(t1.id), { method: "DELETE" });
            execSync(`tmux has-session -t "${tmpSess}"`);
          } finally {
            try { execSync(`tmux kill-session -t "${tmpSess}"`, { stdio: "ignore" }); } catch {}
          }
        }

        // Interactive PTY terminal spawn + real WebSocket echo + sendToTerminal + delete.
        const termCreate = await fetch(base + "/api/terminals", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ tool: "zsh", run: "dash-run" })
        });
        assert.strictEqual(termCreate.status, 200);
        const termMeta = await termCreate.json();
        assert.ok(termMeta.id && termMeta.alive);

        const portNum = Number(m[1]);
        const net = require("node:net");
        const crypto = require("node:crypto");
        await new Promise((resolve, reject) => {
          const sock = net.createConnection(portNum, "127.0.0.1");
          const wsKey = crypto.randomBytes(16).toString("base64");
          let handshakeDone = false;
          let wsBuf = Buffer.alloc(0);
          let collected = "";
          let sentDecide = false;
          const sendWsText = (obj) => {
            const data = Buffer.from(JSON.stringify(obj), "utf8");
            const mask = crypto.randomBytes(4);
            const hdr = data.length < 126
              ? Buffer.from([0x81, 0x80 | data.length])
              : Buffer.from([0x81, 0x80 | 126, (data.length >> 8) & 0xff, data.length & 0xff]);
            const masked = Buffer.from(data);
            for (let i = 0; i < masked.length; i += 1) masked[i] ^= mask[i % 4];
            sock.write(Buffer.concat([hdr, mask, masked]));
          };
          sock.on("connect", () => {
            sock.write(
              `GET /ws/terminal?id=${encodeURIComponent(termMeta.id)} HTTP/1.1\r\n` +
              `Host: 127.0.0.1:${portNum}\r\n` +
              `Upgrade: websocket\r\nConnection: Upgrade\r\n` +
              `Sec-WebSocket-Key: ${wsKey}\r\nSec-WebSocket-Version: 13\r\n\r\n`
            );
          });
          sock.on("data", async (chunk) => {
            wsBuf = Buffer.concat([wsBuf, chunk]);
            if (!handshakeDone) {
              const idx = wsBuf.indexOf("\r\n\r\n");
              if (idx === -1) return;
              const hdrStr = wsBuf.subarray(0, idx).toString("utf8");
              if (!hdrStr.includes("101 Switching Protocols")) return reject(new Error("WS upgrade failed: " + hdrStr));
              handshakeDone = true;
              wsBuf = wsBuf.subarray(idx + 4);
              sendWsText({ type: "input", data: "echo WS_PTY_E2E_OK\r" });
            }
            while (wsBuf.length >= 2) {
              let len = wsBuf[1] & 0x7f;
              let off = 2;
              if (len === 126) { if (wsBuf.length < 4) break; len = wsBuf.readUInt16BE(2); off = 4; }
              if (wsBuf.length < off + len) break;
              const payload = wsBuf.subarray(off, off + len).toString("utf8");
              wsBuf = wsBuf.subarray(off + len);
              try {
                const msg = JSON.parse(payload);
                if (msg.type === "data") collected += msg.data;
              } catch {}
            }
            if (collected.includes("WS_PTY_E2E_OK") && !sentDecide) {
              sentDecide = true;
              await fetch(base + "/api/decide", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ run: "dash-run", stepId: "diagnose", decision: "Approve_WS_E2E", sendToTerminal: true, terminalId: termMeta.id })
              });
            }
            if (collected.includes("Approve_WS_E2E")) {
              sock.end();
              resolve();
            }
          });
          sock.on("error", reject);
          setTimeout(() => reject(new Error("WS PTY E2E timeout; got: " + collected.slice(-200))), 5000);
        });

        const termDel = await fetch(base + "/api/terminals?id=" + encodeURIComponent(termMeta.id), { method: "DELETE" });
        assert.strictEqual(termDel.status, 200);

        clearTimeout(timer);
        proc.kill();
        process.exit(0);
      } catch (e) {
        console.error(e);
        clearTimeout(timer);
        proc.kill();
        process.exit(1);
      }
    });
  ' "$dash_js" "$dir"; then
    fail "dashboard HTTP checks failed"; ok=0
  fi

  # Doctor reports workflow_dashboard_ready.
  bash "$REPO/scripts/doctor.sh" --project-only | grep -q 'workflow_dashboard_ready' || { fail "doctor missing workflow_dashboard_ready"; ok=0; }

  [ "$ok" = 1 ] && pass
}

check_config_file() {
  local dir ok=1 wf_js="$REPO/scripts/workflow.mjs"
  dir=$(mkfixture config-test)
  git -C "$dir" config user.email "test@example.com"
  git -C "$dir" config user.name "Test"
  echo "init" >"$dir/README.md"
  git -C "$dir" add README.md
  git -C "$dir" commit -qm "initial"
  git -C "$dir" branch -M develop

  (cd "$dir" && bash "$REPO/scripts/init.sh" --yes --template generic >/dev/null 2>&1) || { fail "init.sh failed"; return; }
  [ -f "$dir/.ai-sdlc/config.json" ] || { fail "config.json not created"; return; }
  grep -q '"baseBranch": "develop"' "$dir/.ai-sdlc/config.json" || { fail "config.json did not detect develop branch"; ok=0; }
  grep -q '"useWorktree": true' "$dir/.ai-sdlc/config.json" || { fail "config.json did not default useWorktree to true"; ok=0; }

  # Customize config.json and ensure init --update preserves it.
  cat >"$dir/.ai-sdlc/config.json" <<'JSON'
{
  "baseBranch": "develop",
  "branchPrefix": "task/",
  "useWorktree": true,
  "defaultWorkflow": "quick-fix",
  "dashboardPort": 4567
}
JSON
  (cd "$dir" && bash "$REPO/scripts/init.sh" --update --yes >/dev/null 2>&1) || { fail "init --update failed"; ok=0; }
  grep -q '"branchPrefix": "task/"' "$dir/.ai-sdlc/config.json" || { fail "init --update overwrote config.json"; ok=0; }

  # workflow.mjs reads defaultWorkflow, useWorktree, baseBranch, and branchPrefix automatically.
  local out
  out=$(AI_SDLC_NO_DASHBOARD=1 node "$wf_js" init --name cfg-run --feature fix-x --project "$dir" 2>&1) || { fail "workflow init using config failed: $out"; ok=0; }
  grep -q '"workflow": "quick-fix"' <<<"$out" || { fail "did not use defaultWorkflow from config"; ok=0; }
  grep -q '"branch": "task/fix-x"' <<<"$out" || { fail "did not use branchPrefix from config"; ok=0; }
  grep -q '"baseBranch": "develop"' <<<"$out" || { fail "did not use baseBranch from config"; ok=0; }
  [ -d "$dir/.ai-sdlc/worktrees/cfg-run" ] || { fail "did not create worktree from config.useWorktree"; ok=0; }

  # doctor reports PASS config_present.
  (cd "$dir" && bash "$REPO/scripts/doctor.sh" --project-only) | grep -q 'PASS config_present' || { fail "doctor missing PASS config_present"; ok=0; }

  node "$wf_js" cleanup --run cfg-run --project "$dir" >/dev/null 2>&1 || true
  [ "$ok" = 1 ] && pass
}

check_phase_boundary() {
  local dir ok=1 wf_js="$REPO/scripts/workflow.mjs"
  dir=$(mkfixture phase-boundary-test)
  mkdir -p "$dir/.ai-sdlc/workflows"
  cat >"$dir/.ai-sdlc/workflows/boundary.json" <<'JSON'
{
  "name": "boundary",
  "description": "Test compact phase boundary metadata",
  "steps": [
    { "id": "plan", "title": "Plan", "instructions": "Plan it." },
    {
      "id": "compact-after-plan",
      "type": "compact",
      "title": "Compact after plan",
      "dependsOn": ["plan"],
      "requireFiles": [".ai-sdlc/runs/{run}/handoff-after-plan.md"],
      "instructions": "Save handoff and stop."
    },
    { "id": "build", "title": "Build", "dependsOn": ["compact-after-plan"], "instructions": "Build it." },
    {
      "id": "compact-final",
      "type": "compact",
      "title": "Final compact",
      "dependsOn": ["build"],
      "requireFiles": [".ai-sdlc/runs/{run}/handoff-final.md"],
      "instructions": "Final handoff."
    }
  ]
}
JSON

  AI_SDLC_NO_DASHBOARD=1 node "$wf_js" init "$dir/.ai-sdlc/workflows/boundary.json" --name pb-run --project "$dir" >/dev/null || { fail "init failed"; return; }
  node "$wf_js" next --run pb-run --project "$dir" >/dev/null || { fail "next plan failed"; return; }
  local plan_out
  plan_out=$(node "$wf_js" done plan --run pb-run --project "$dir" --summary "planned") || { fail "done plan failed"; return; }
  if grep -q '"phaseBoundary"' <<<"$plan_out"; then
    fail "normal step should not emit phaseBoundary: $plan_out"; ok=0
  fi

  node "$wf_js" next --run pb-run --project "$dir" >/dev/null || { fail "next compact failed"; return; }
  mkdir -p "$dir/.ai-sdlc/runs/pb-run"
  echo "# handoff" >"$dir/.ai-sdlc/runs/pb-run/handoff-after-plan.md"
  local c1_out
  c1_out=$(node "$wf_js" done compact-after-plan --run pb-run --project "$dir" --summary "handoff saved") || { fail "done compact-after-plan failed"; return; }
  node -e '
    const d = JSON.parse(process.argv[1]);
    if (d.phaseBoundary !== true) throw new Error("expected phaseBoundary:true");
    if (d.handoffFile !== ".ai-sdlc/runs/pb-run/handoff-after-plan.md") throw new Error("bad handoffFile: " + d.handoffFile);
    if (d.nextStepId !== "build") throw new Error("bad nextStepId: " + d.nextStepId);
    if (typeof d.resumePrompt !== "string" || !d.resumePrompt.includes("build") || !d.resumePrompt.includes("handoff-after-plan.md")) {
      throw new Error("bad resumePrompt: " + d.resumePrompt);
    }
  ' "$c1_out" || { fail "compact-after-plan metadata invalid: $c1_out"; ok=0; }

  node "$wf_js" next --run pb-run --project "$dir" >/dev/null || { fail "next build failed"; return; }
  node "$wf_js" done build --run pb-run --project "$dir" --summary "built" >/dev/null || { fail "done build failed"; return; }
  node "$wf_js" next --run pb-run --project "$dir" >/dev/null || { fail "next compact-final failed"; return; }
  echo "# final" >"$dir/.ai-sdlc/runs/pb-run/handoff-final.md"
  local c2_out
  c2_out=$(node "$wf_js" done compact-final --run pb-run --project "$dir" --summary "done") || { fail "done compact-final failed"; return; }
  node -e '
    const d = JSON.parse(process.argv[1]);
    if (d.phaseBoundary !== true) throw new Error("expected phaseBoundary:true on final compact");
    if (d.nextStepId !== null) throw new Error("expected nextStepId:null, got " + d.nextStepId);
    if (d.resumePrompt !== null) throw new Error("expected resumePrompt:null, got " + d.resumePrompt);
  ' "$c2_out" || { fail "compact-final metadata invalid: $c2_out"; ok=0; }

  [ "$ok" = 1 ] && pass
}

check_token_stats() {
  local ok=1 dash_js="$REPO/scripts/dashboard.mjs"
  node -e '
    const fs = require("fs");
    const src = fs.readFileSync(process.argv[1], "utf8");
    const m = src.match(/function readSessionTokenStats\([\s\S]*?\n\}/);
    if (!m) throw new Error("readSessionTokenStats not found in dashboard.mjs");
    const fn = new Function(m[0] + "; return readSessionTokenStats;")();

    const codexRaw = [
      "not json",
      JSON.stringify({ type: "response_item", payload: { type: "function_call", name: "wait_agent" } }),
      JSON.stringify({ type: "response_item", payload: { type: "function_call", name: "wait_agent" } }),
      JSON.stringify({ type: "event_msg", payload: { type: "token_count", info: { total_token_usage: { input_tokens: 1000, cached_input_tokens: 800, output_tokens: 50, total_tokens: 1050 } } } }),
      JSON.stringify({ type: "event_msg", payload: { type: "token_count", info: { total_token_usage: { input_tokens: 2500, cached_input_tokens: 2100, output_tokens: 120, total_tokens: 2620 } } } }),
    ].join("\n");
    const cs = fn(codexRaw, "codex");
    if (!cs || cs.total !== 2620 || cs.cached !== 2100 || cs.uncached !== 400 || cs.output !== 120 || cs.polls !== 2) {
      throw new Error("bad codex stats: " + JSON.stringify(cs));
    }

    const claudeRaw = [
      JSON.stringify({ type: "assistant", message: { usage: { input_tokens: 100, cache_read_input_tokens: 400, output_tokens: 30 } } }),
      JSON.stringify({ type: "assistant", message: { usage: { input_tokens: 50, cache_read_input_tokens: 200, output_tokens: 20 } } }),
    ].join("\n");
    const ls = fn(claudeRaw, "claude");
    if (!ls || ls.uncached !== 150 || ls.cached !== 600 || ls.output !== 50 || ls.total !== 800 || ls.polls !== 0) {
      throw new Error("bad claude stats: " + JSON.stringify(ls));
    }

    if (fn("", "codex") !== null) throw new Error("empty codex should be null");
    if (fn("{broken", "claude") !== null) throw new Error("malformed claude should be null");
  ' "$dash_js" || { fail "readSessionTokenStats checks failed"; ok=0; }

  grep -q 'tokenStats' "$dash_js" || { fail "dashboard.mjs does not attach/render tokenStats"; ok=0; }
  [ "$ok" = 1 ] && pass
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
