# Regression report: before-public

- Node: v22.23.5, npm: 10.9.9
- Date (UTC): 2026-12-09T01:24:31Z

| Gate | Result | Detail |
|---|---|---|
| npm ci (lockfile install) | PASS | added 613 packages in 1m |
| npm audit signatures | PASS | 613 packages have verified registry signatures 18 packages have verified attestations  |
| Lockfile integrity | PASS | 742 packages; non-registry/insecure resolved: 0; missing sha512 integrity: 0 |
| Type-check (no new errors) | PASS | 5 errors; new vs baseline: 0; resolved vs baseline: 0 |
| Production build | PASS | client JS 1280 KiB; server bundle 20 KiB |
| Go backend reachable on :8080 | INFO | {"message":"Go server is running!","status":"ok"} |
| [prod] GET / serves app shell | PASS |  |
| [prod] GET /api/terrain | PASS | Mountain Range Cross-Section, layers=6 |
| [prod] GET /api/insights | PASS | items=5 |
| [prod] POST /api/insights/analyze | PASS | {"message":"Analysis completed successfully","status":"success"} |
| [prod] Malformed JSON -> 4xx, server survives | PASS | status=400 |
| [dev] GET / serves app shell | PASS |  |
| [dev] GET /api/terrain | PASS | Mountain Range Cross-Section, layers=6 |
| [dev] GET /api/insights | PASS | items=5 |
| [dev] POST /api/insights/analyze | PASS | {"message":"Analysis completed successfully","status":"success"} |
| [dev] Malformed JSON -> 4xx, server survives | PASS | status=400 |
| [dev] Vite transforms /src/main.tsx | PASS | status=200 |
| [dev] denied request /@fs/tmp/outside-allow-list.txt refused, server survives | **FAIL** | status=000 alive=no |
| [dev] denied request /.env.denied-check refused, server survives | **FAIL** | status=000 alive=no |

**Overall: FAIL**
