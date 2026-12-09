#!/usr/bin/env bash
# Regression harness for the supply-chain remediation.
# Runs inside the `regression` service of scripts/security/compose.yml.
#
#   1. Clean install from the lockfile (npm ci) and registry signature/provenance check
#   2. Lockfile integrity lint (https registry only, integrity hashes present)
#   3. Type-check, compared against the known pre-existing error baseline
#   4. Production build
#   5. Production-mode smoke test (Express + static bundle + API via Go backend)
#   6. Development-mode smoke test + denied-request resilience check
#
# Exit code is non-zero if any gate fails. A Markdown report is written to $REPORT_DIR.
set -uo pipefail

REPORT_DIR="${REPORT_DIR:-/reports}"
LABEL="${LABEL:-current}"
REPORT="$REPORT_DIR/regression-$LABEL.md"
mkdir -p "$REPORT_DIR" /work
FAILED=0

log()  { printf '%s\n' "$*" | tee -a "$REPORT"; }
gate() { # gate <name> <status 0|1> <detail>
  if [ "$2" -eq 0 ]; then log "| $1 | PASS | $3 |"; else log "| $1 | **FAIL** | $3 |"; FAILED=1; fi
}

: > "$REPORT"
log "# Regression report: $LABEL"
log ""
log "- Node: $(node -v), npm: $(npm -v)"
log "- Date (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
log ""
log "| Gate | Result | Detail |"
log "|---|---|---|"

# Work on a copy so the mounted repository is never modified.
tar -C /src --exclude=.git --exclude=node_modules --exclude=dist -cf - . | tar -C /work -xf -
cd /work

# 1. Clean install
npm ci --no-audit --no-fund > /tmp/npm-ci.log 2>&1
gate "npm ci (lockfile install)" $? "$(grep -E '^added' /tmp/npm-ci.log | tail -1)"

npm audit signatures > /tmp/sig.log 2>&1
SIG_RC=$?
gate "npm audit signatures" $SIG_RC "$(grep -E 'verified|missing|invalid' /tmp/sig.log | tr '\n' ' ' | head -c 200)"

# 2. Lockfile integrity
node - <<'EOF' > /tmp/lockcheck.log 2>&1
const lock = require('/work/package-lock.json');
let bad = [], noInt = [], n = 0;
for (const [k, v] of Object.entries(lock.packages || {})) {
  if (!k || v.link) continue;
  n++;
  if (v.resolved && !v.resolved.startsWith('https://registry.npmjs.org/')) bad.push(k + ' -> ' + v.resolved);
  if (v.resolved && !(v.integrity || '').startsWith('sha512-')) noInt.push(k);
}
console.log(`${n} packages; non-registry/insecure resolved: ${bad.length}; missing sha512 integrity: ${noInt.length}`);
bad.concat(noInt).forEach(x => console.log('  ' + x));
process.exit(bad.length + noInt.length ? 1 : 0);
EOF
gate "Lockfile integrity" $? "$(head -1 /tmp/lockcheck.log)"

# 3. Type-check vs pre-existing baseline (errors that exist on main before this change)
npx tsc --pretty false 2>/dev/null | grep -E 'error TS' | sed -E 's/\([0-9]+,[0-9]+\)//' | sort -u > /tmp/tsc-now.txt
sort -u /src/scripts/security/tsc-baseline.txt > /tmp/tsc-base.txt
NEW=$(comm -13 /tmp/tsc-base.txt /tmp/tsc-now.txt | wc -l)
FIXED=$(comm -23 /tmp/tsc-base.txt /tmp/tsc-now.txt | wc -l)
comm -13 /tmp/tsc-base.txt /tmp/tsc-now.txt > "$REPORT_DIR/tsc-new-errors-$LABEL.txt"
[ "$NEW" -eq 0 ]; gate "Type-check (no new errors)" $? "$(wc -l < /tmp/tsc-now.txt) errors; new vs baseline: $NEW; resolved vs baseline: $FIXED"

# 4. Production build
npm run build > /tmp/build.log 2>&1
BUILD_RC=$?
JS_KB=$(du -k dist/public/assets/*.js 2>/dev/null | awk '{s+=$1} END {print s}')
gate "Production build" $BUILD_RC "client JS ${JS_KB:-?} KiB; server bundle $(du -k dist/index.js 2>/dev/null | cut -f1) KiB"

# Helper: wait for HTTP 200
wait_for() { for _ in $(seq 1 60); do curl -fs -o /dev/null "$1" && return 0; sleep 1; done; return 1; }

# Helper: API assertions shared by prod and dev modes
api_checks() {
  local mode=$1 base=$2
  local ok=0
  curl -fs "$base/" | grep -q '<div id="root">' || ok=1
  gate "[$mode] GET / serves app shell" $ok ""
  T=$(curl -fs "$base/api/terrain")
  echo "$T" | node -e 'const d=JSON.parse(require("fs").readFileSync(0));process.exit(Array.isArray(d.layers)&&d.layers.length>0?0:1)'
  gate "[$mode] GET /api/terrain" $? "$(echo "$T" | node -e 'try{const d=JSON.parse(require("fs").readFileSync(0));console.log((d.name||"")+", layers="+d.layers.length)}catch{console.log("invalid JSON")}')"
  I=$(curl -fs "$base/api/insights")
  echo "$I" | node -e 'const d=JSON.parse(require("fs").readFileSync(0));process.exit(Array.isArray(d)&&d.length>0?0:1)'
  gate "[$mode] GET /api/insights" $? "items=$(echo "$I" | node -e 'try{console.log(JSON.parse(require("fs").readFileSync(0)).length)}catch{console.log(0)}')"
  A=$(curl -fs -X POST -H 'Content-Type: application/json' -d '{}' "$base/api/insights/analyze")
  echo "$A" | grep -q '"status":"success"'
  gate "[$mode] POST /api/insights/analyze" $? "$(echo "$A" | head -c 90)"
  # Body-parser hardening sanity: malformed JSON must yield 4xx, not crash the process
  C=$(curl -s -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' -d '{"a":' "$base/api/insights/analyze")
  curl -fs -o /dev/null "$base/api/terrain"; ALIVE=$?
  [ "${C:0:1}" = "4" ] && [ $ALIVE -eq 0 ]
  gate "[$mode] Malformed JSON -> 4xx, server survives" $? "status=$C"
}

# Go backend availability (shares this network namespace via compose)
if curl -fs http://localhost:8080/api/test > /tmp/go.json; then
  log "| Go backend reachable on :8080 | INFO | $(head -c 80 /tmp/go.json) |"
else
  log "| Go backend reachable on :8080 | INFO | not running: API served by mock fallback |"
fi

# 5. Production mode
cp -r dist/public server/public 2>/dev/null || true   # serveStatic expects dist/public next to dist/index.js
NODE_ENV=production node dist/index.js > /tmp/prod.log 2>&1 &
PROD_PID=$!
if wait_for http://localhost:5000/api/terrain; then
  api_checks prod http://localhost:5000
else
  gate "[prod] server start" 1 "$(tail -5 /tmp/prod.log | tr '\n' ' ')"
fi
kill $PROD_PID 2>/dev/null; wait $PROD_PID 2>/dev/null

# 6. Development mode (used for local development; deployments run production mode)
start_dev() {
  NODE_ENV=development npx tsx server/index.ts >> /tmp/dev.log 2>&1 &
  DEV_PID=$!
  wait_for http://localhost:5000/api/terrain
}
stop_dev() { kill "$DEV_PID" 2>/dev/null; wait "$DEV_PID" 2>/dev/null; }

# Files the dev server must refuse: one outside server.fs.allow, one matched by the default fs.deny.
echo "outside allow list" > /tmp/outside-allow-list.txt
echo "denied" > /work/client/.env.denied-check

if start_dev; then
  api_checks dev http://localhost:5000
  M=$(curl -s -o /dev/null -w '%{http_code}' http://localhost:5000/src/main.tsx)
  [ "$M" = "200" ]; gate "[dev] Vite transforms /src/main.tsx" $? "status=$M"

  # Resilience: ordinary requests for denied files must be refused (not 200) and must not
  # terminate the server (regression test for the process.exit(1) logger bug).
  for path in /@fs/tmp/outside-allow-list.txt /.env.denied-check; do
    CODE=$(curl -s -o /dev/null --max-time 20 -w '%{http_code}' "http://localhost:5000$path")
    sleep 1
    if curl -fs -o /dev/null --max-time 5 http://localhost:5000/api/terrain; then ALIVE=yes; else ALIVE=no; fi
    [ "$CODE" != "200" ] && [ "$ALIVE" = "yes" ]
    gate "[dev] denied request $path refused, server survives" $? "status=$CODE alive=$ALIVE"
    [ "$ALIVE" = "yes" ] || { stop_dev; start_dev || true; }
  done
else
  gate "[dev] server start" 1 "$(tail -5 /tmp/dev.log | tr '\n' ' ')"
fi
stop_dev

log ""
if [ $FAILED -eq 0 ]; then log "**Overall: PASS**"; else log "**Overall: FAIL**"; fi
# Reports are written by root inside the container; hand them back to the host user.
chown -R "${HOST_UID:-0}:${HOST_GID:-0}" "$REPORT_DIR" 2>/dev/null || true
exit $FAILED
