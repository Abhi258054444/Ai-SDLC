#!/usr/bin/env bash
# ai-sdlc self-test runner. Usage: tests/run.sh [--only <check>]
# Runs every check_* function in file order; prints PASS/FAIL <name>.
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FAILED=0
CURRENT=""

pass() { echo "PASS $CURRENT"; }
fail() { echo "FAIL $CURRENT${1:+: $1}"; FAILED=1; }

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
