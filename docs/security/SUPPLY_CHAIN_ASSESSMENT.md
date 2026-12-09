# Software Supply-Chain Security Assessment & Remediation

| | |
|---|---|
| Repository | `canfixit/GeologicalAI` |
| Baseline | `main` @ `29ff368` |
| Branch | `public/supply-chain-hardening` |
| Assessment date | 2026-12-09 |
| Toolchain | All analysis executed in digest-pinned containers ([`scripts/security/compose.yml`](../../scripts/security/compose.yml)) |

## 1. Executive summary

The baseline had **95 published advisories across 37 npm packages (2 critical, 44 high)**,
a deployment workflow that GitHub rejected as invalid and that had never run, and no automated
supply-chain controls apart from Dependabot's default security updates.

Severity alone was a poor guide. The two "critical" advisories were **not exploitable** here
(Windows-only command injection in a build tool; an IP-spoofing bug that requires
`trust proxy`, which the app does not set). The most dangerous issue was rated only
*medium*: the **Vite dev-server file disclosure (CVE-2025-30208 and related advisories)**.
The `.replit` deployment configuration specified `npm run dev`, which mounts the Vite dev
server on a public port, so a deployment made from that configuration would have exposed it.
Arbitrary file read was reproduced locally against the baseline in an isolated test container.
Live exposure on Replit was not verified, and the repository owner reports that there is no
production deployment. Reproduction details are deliberately omitted from this public report.

Fixing that dependency exposed an application bug. The custom Vite logger in
`server/vite.ts` called `process.exit(1)` on every error. Once Vite correctly *rejected*
disallowed requests, each rejection killed the server, so the dependency fix alone would
have turned a file disclosure into a one-request denial of service. Both were fixed and
verified, and the `.replit` deployment configuration now specifies the production build
(`npm run build` + `npm run start`).

| Metric | Before | After |
|---|---:|---:|
| Unique OSV advisories across the npm and Go scan (OSV-Scanner) ‡ | **95** | **3** (2 build tooling, 1 Zod; exceptions through 2027-03-09) |
| npm audit: critical / high / moderate / low | 2 / 22 / 15 / 3 | 0 / 1 / 6 / 0 * |
| Packages with advisories present in an assessed runtime (package level: imported by the server or shipped in the browser bundle) | 8 (Express chain ×4, Vite, nanoid, 2 in browser bundle) | 1 (Zod, loaded by the production server) |
| Vulnerable code paths identified as reachable in the assessed configuration (Go 1.27) § | not counted with this method | **0** |
| Installed npm packages (lockfile) | 742 | 662 (−80) |
| Vite dev-server file disclosure (F1) | Reproduced locally; live Replit exposure unverified | **Fixed** (patched Vite; `.replit` no longer specifies the dev server) |
| Denied request terminates the server (F2) | Yes | **No** |
| `deploy.yml` valid / actionlint findings | No (rejected by GitHub) / 9 | Yes / 0 |
| Action references pinned to commit SHA | 0 / 6 | 32 / 32 |
| OpenSSF Scorecard, local checks † | 4.2 | **8.0** (8.3 incl. documented acceptances) |
| SBOM / build provenance | None | `deploy.yml` is designed to produce a CycloneDX SBOM and SLSA provenance attestation and to verify build provenance before deployment (validated statically; not yet run, R10) |
| Go stdlib advisories reachable (toolchain in `.replit`, Go 1.20) | 38 | 0 with CI toolchain (Go 1.27); `.replit` change pending (R6) |
| Pre-existing TypeScript errors | 5 | 4 (none introduced) |

\* All 7 npm-audit entries come from three root advisories: two in development/build tooling
(esbuild inside `drizzle-kit`; postcss-selector-parser) and one in Zod, a runtime dependency
(section 7, R2–R4). All three have exceptions through 2027-03-09.
‡ All 95 baseline findings came from the npm lockfile; the Go module scan contributed none.
§ Not comparable with the package-level row, which is why the two are reported separately.
Production loads Zod; its affected code path (GHSA-mrhx-c7xc-m3w5) was assessed as unused,
because no route validates requests with Zod. The result excludes the Replit Go 1.20
configuration in `.replit` (see the Go stdlib row, A2 and R6).
† Scorecard `--local` runs only the checks that need no GitHub API token. Branch-Protection,
Code-Review, Maintained and similar checks are produced by `scorecard.yml` after merge.

## 2. Scope and method

1. **Read-only assessment** of manifests, lockfiles, workflows, Terraform, runtime entry points
   and deployment configuration (`.replit`).
2. **Baseline scans** of untouched `main`: `npm audit`, OSV-Scanner 2.7.1, govulncheck 1.10.0,
   Syft 1.57.2, actionlint 1.7.12, gitleaks 8.30.1 (full history, 21 commits) and OpenSSF
   Scorecard 5.7.0 (local mode).
3. **Advisory verification against authoritative sources.** All 95 advisory IDs were resolved
   through the OSV.dev API (none withdrawn). The 29 advisories driving prioritisation were
   cross-checked in the GitHub Advisory Database for CVE, reviewed status, affected ranges
   and first patched version
   ([`evidence/`](evidence/); advisory descriptions omitted, see each GHSA by ID). This step changed a decision: the latest Vite advisories
   (GHSA-rq7h-c2jc-7f22, GHSA-4w7w-66w2-5vf9, GHSA-9jrq-w75r-8gcw) have **no 5.x patch**,
   so staying on Vite 5 was not an option.
4. **Exposure analysis.** Each vulnerable package was mapped to where it actually runs:
   - *Browser bundle*: from production source maps. Only 2 of the 37 vulnerable packages
     ship to the browser (`@babel/runtime`, `fflate`). `react-router-dom`, `pixi.js`,
     `recharts` and `react-syntax-highlighter` are never imported or are tree-shaken.
   - *Server runtime*: from the imports of the bundled `dist/index.js`. This revealed that
     `vite` is imported at runtime even in production, and that `nanoid` is a **phantom
     dependency**: it is imported but not declared, and resolves only because `postcss` hoists it.
   - *Build/dev tooling only*: everything else.
   - `depcheck` found **33 unused runtime dependencies** (template boilerplate).
5. **Prioritisation** by exploitability × runtime exposure × business impact, rather than CVSS alone.

**Limitation:** the Dependabot alerts API requires an authenticated token, which was not
available in this environment. The vulnerability inventory was therefore rebuilt
independently from two sources (npm advisory DB and OSV.dev). It was reconciled with the
packages named in Dependabot's open grouped PR #1, which is superseded by this work.

## 3. Prioritised findings (baseline)

| ID | Finding | Advisory severity | Exploitability here | Exposure | Priority |
|---|---|---|---|---|---|
| F1 | Vite dev-server `server.fs.deny` bypasses (CVE-2025-30208, -31125, -31486, -46565, -58751/2, CVE-2026-39365, -112946) | Medium/Low | **Reproduced locally** in an isolated container: unauthenticated file read | `.replit` deployment configuration specified `npm run dev` on Cloud Run, port 80, `allowedHosts: true`; live exposure unverified (owner reports no production deployment) | **P0** |
| F2 | `server/vite.ts` custom logger calls `process.exit(1)` on any Vite error | n/a (app bug) | **Reproduced locally**: one denied request terminates the server | Same as F1 | **P0** |
| F3 | `deploy.yml` invalid (`secrets` used in step `if:`), Node 16-era actions, mutable tags, workflow-wide `id-token: write`, builds a non-existent `client/package.json` | n/a | Pipeline never ran (0 runs in history) | CI/CD | **P0** |
| F4 | Express chain: body-parser (CVE-2026-111181), path-to-regexp ReDoS (CVE-2026-4867), qs DoS (5 advisories) | High/Medium | Remote, unauthenticated DoS on JSON/URL parsing | Production server | **P1** |
| F5 | `nanoid` phantom dependency at vulnerable 3.3.8 (CVE-2026-73086, -67214) | High | Low (called without arguments) | Server runtime; resolution can change silently | P1 |
| F6 | Toolchains past end-of-life: Node 20 (`.replit`), Node 18 Lambda runtime, Go 1.20 (`.replit`). Go 1.20 leaves **38 reachable stdlib advisories** | Various | Depends on the advisory | Runtime | P1 |
| F7 | No Terraform provider lockfile, undeclared `random` provider, local state in CI | n/a | Provider substitution or drift; non-idempotent applies | IaC | P1 |
| F8 | OIDC trust guidance `repo:<org>/<repo>:*`: any branch can assume the production role | n/a | Any branch with workflow write access | AWS account | P1 |
| F9 | Unused dependencies carrying advisories: react-router (7 advisories), @xmldom/xmldom (15), prismjs, ws (3), express-session/on-headers, zod-validation-error | High/Medium | None (not imported) | Attack surface, alert noise | P2 |
| F10 | proxy-addr IP spoofing (CVE-2026-90711, **critical**) | Critical | Requires `trust proxy`, which is not set | Server | P2 |
| F11 | Browser-bundle advisories: fflate infinite loop, @babel/runtime regex | Medium | Needs attacker-supplied ZIP or a specific regex transform | Browser | P2 |
| F12 | cross-spawn (**critical**), rollup path traversal, glob, minimatch, picomatch, brace-expansion, postcss, etc. | Critical/High | Windows-only or build-time with trusted input | Build tooling | P3 |
| F13 | No SECURITY.md, Dependabot config, SAST, SBOM, provenance or dependency review | n/a | n/a | Governance | P2 |

No secrets were found in git history (gitleaks).

## 4. Remediation (by phase) and engineering decisions

### Phase 1: Dependencies (`package.json`, `package-lock.json`)

| Change | Rationale | Alternatives rejected |
|---|---|---|
| `vite` 5.4.14 → **6.4.6**, `@vitejs/plugin-react` → 4.7.0 | Smallest upgrade that clears every Vite advisory (verified first-patched versions). Plugin peer range covers Vite 6. | Vite 7/8: requires Node ≥ 20.19, a larger behavioural change and no extra security benefit. Staying on 5.4.x: three advisories have no 5.x fix. |
| Express 4.22.3 tree (body-parser 1.20.9, qs 6.16.2, path-to-regexp 0.1.13, proxy-addr 2.0.8) via `npm audit fix` | Semver-compatible lockfile-only fix; no API change | Express 5: unnecessary major migration |
| Declare `nanoid@^5.1.16` | Removes the phantom dependency so resolution is explicit and auditable | Leaving it implicit |
| `drizzle-orm` 0.39.1 → 0.45.4 | Clears the SQL-identifier injection advisory. **Verified: `drizzle-kit generate` output is byte-identical before and after.** | n/a |
| `sucrase` 3.35.0 → 3.35.1 (in range) | 3.35.1 replaces `glob` with `tinyglobby`, removing the glob/minimatch/brace-expansion chain | n/a |
| **Removed** 6 unused packages that carried advisories: `react-router-dom`, `pixi.js`, `react-syntax-highlighter`, `express-session`, `ws`, `zod-validation-error` (+ 2 `@types`) | Not imported anywhere (depcheck + grep + build + bundle analysis). Removing them removes 27 advisories with zero functional risk. | Upgrading unused code; removing all 33 unused packages in this PR (out of scope; see R5) |
| **Not** upgraded: `drizzle-kit` | npm suggests 0.31.11, but it still depends on `@esbuild-kit/esm-loader` (esbuild 0.18), so the "fix" does not remove the advisory | Accepted as R2 |

`npm audit fix --force` was deliberately not used. Every change above was made individually.

### Phase 2: Application fix required by the dependency fix (`server/vite.ts`)

- Removed `process.exit(1)` from the custom Vite error logger (F2). Start-up failures still
  surface because `createViteServer()` rejects.
- `allowedHosts: true as const` is a type-only fix for a pre-existing TypeScript error; there is no
  behaviour change. A comment documents why the Host check is disabled (Replit's preview proxy) and
  links residual risk R1.

### Phase 3: Compatibility and regression testing

The repository had **no test suite** and `tsc` already failed on `main` with 5 errors. A
regression harness was therefore built ([`scripts/security/regression.sh`](../../scripts/security/regression.sh))
and run identically against `main` and this branch, with the **real Go backend** as a sidecar:

| Gate | Before (`main`) | After |
|---|---|---|
| `npm ci` from lockfile | PASS (613 pkgs) | PASS (545 pkgs) |
| `npm audit signatures` | PASS | PASS (545 verified signatures, 64 provenance attestations) |
| Lockfile integrity (registry-only, sha512) | PASS | PASS |
| Type-check: no new errors vs baseline | 5 errors (baseline) | PASS: 4 errors, 0 new, 1 resolved |
| Production build | PASS (1280 KiB JS) | PASS (1284 KiB JS) |
| Prod smoke: `/`, `GET /api/terrain`, `GET /api/insights`, `POST /api/insights/analyze`, malformed JSON → 400 | PASS | PASS |
| Dev smoke: same + Vite transform of `/src/main.tsx` | PASS | PASS |
| Dev server: ordinary requests for denied files are refused and the server keeps running | **FAIL**: server terminates (2 / 2) | PASS: 403, server keeps running (2 / 2) |

The advisory-specific checks for F1 were run privately against the baseline and the fix and
are not published. Public reports: [`results/before-public/`](results/before-public/) and
[`results/after-public/`](results/after-public/).

Additional compatibility checks:

- Lambda handlers were invoked with API Gateway v2 events on Node 18, 22 and 24: identical
  responses ([`results/after/lambda-runtime-test.txt`](results/after/lambda-runtime-test.txt)).
- `terraform validate` with the AWS provider pinned to `~> 5.0` rejects `nodejs24.x`, so the
  runtime was set to **`nodejs22.x`** (see R7).
- Lambda zips are now reproducible: two independent builds give identical SHA-256.
- The frontend release artifact is reproducible: two clean `npm ci && vite build` runs give an
  identical tarball digest.

### Phase 4: GitHub Actions security

- Every action is pinned to a full **commit SHA**, resolved from the upstream repository, with its
  `action.yml` inputs verified at that SHA. The version tag is kept as a comment so Dependabot can update it.
- `permissions: {}` at workflow level, with minimal per-job grants. `id-token: write` is granted only
  to the jobs that sign or assume AWS roles.
- `persist-credentials: false` on every checkout. No `${{ }}` interpolation of job outputs into
  shell scripts; values are passed through `env`.
- Fixed the invalid `secrets` condition, which was the reason the workflow never ran.
- `concurrency` guard so two `terraform apply` runs never overlap; `environment: production` added
  so deployments can require approval and the OIDC trust can be scoped to it.
- `terraform init -lockfile=readonly` verifies provider checksums against the newly committed
  `.terraform.lock.hcl` (5 platforms). Apply now runs exactly the saved plan.
- CodeQL now also analyses the **workflows themselves** (`actions` language).

### Phase 5: Automated dependency review

`dependency-review.yml` fails a PR that introduces a moderate or higher advisory in **runtime or
development** scope. Development scope is included on purpose: this assessment's most exploitable
finding was in a devDependency. Only newly introduced issues block, so accepted residual risk does
not block unrelated work.

### Phase 6: SBOM, build integrity and provenance

`deploy.yml` is restructured into three jobs. The design was validated statically (actionlint,
JSON schema, `terraform validate`); it has not yet run against AWS (R10).

```
build-frontend (no cloud credentials)      terraform-deploy (AWS OIDC, env: production)
  npm ci → npm audit signatures              init -lockfile=readonly → plan → apply plan
  vite build → reproducible tarball
  CycloneDX SBOM (Syft)
  SLSA build-provenance attestation
  SBOM attestation          ─────┐
                                 ▼
             deploy-frontend (AWS OIDC, env: production; no checkout, no npm)
               verify sha256 + `gh attestation verify --signer-workflow`
               → s3 sync → optional Cloudflare purge
```

**Why the split matters:** npm lifecycle scripts from 545 third-party packages run during
`npm ci`. In the old design they ran in the same job that later received AWS credentials.
In the new design, dependency code never runs in a job that holds cloud credentials, and the
workflow is designed to verify build provenance before deployment, so the deploy job ships only
an artifact whose signed provenance verifies.

### Phase 7: OpenSSF Scorecard

`scorecard.yml` runs weekly and on `main`, and uploads SARIF to code scanning.
`publish_results` is **off** until the owner approves publishing results to the public
OpenSSF API.

| Check (local mode) | Before | After |
|---|---:|---:|
| Dependency-Update-Tool | 0 | 10 |
| Pinned-Dependencies | 2 | 10 |
| SAST | 0 | 10 |
| Security-Policy | 0 | 4 |
| Vulnerabilities | 0 (95) | 7 (3 remaining) / 10 with documented acceptances |
| Binary-Artifacts, Dangerous-Workflow, Token-Permissions | 10 | 10 |
| License, Fuzzing | 0 | 0 (owner decision / not applicable) |
| **Aggregate** | **4.2** | **8.0** (8.3) |

### Phase 8: Continuous monitoring

- `security-monitoring.yml`: **daily** OSV-Scanner over the lockfiles plus govulncheck, with
  SARIF in the Security tab. New advisories against an unchanged lockfile are detected without
  waiting for a code change, from a source independent of Dependabot.
- `osv-scanner.toml` records each accepted advisory with a reason and an **expiry date**
  (2027-03-09), after which it reappears and must be reviewed again.
- `dependabot.yml` covers npm, Go modules, GitHub Actions, Terraform and the harness images. It
  uses a **7-day cooldown** (30 days for majors) on version updates, so newly published releases,
  the typical window for hijacked-package incidents, are not adopted immediately. Security updates
  are not delayed.
- `SECURITY.md` defines private vulnerability reporting.

## 5. Lessons worth keeping

1. **CVSS is not risk.** Both "critical" advisories were unreachable here, while a "medium"
   gave unauthenticated file read when reproduced locally against what `.replit` would deploy. Deployment context (`.replit`) mattered
   more than the score.
2. **"Dev dependency" is a claim about deployment, not about the package.** Vite was a
   devDependency, yet the production server imports it and the hosting configuration specified the
   dev server.
3. **A security fix can create a new vulnerability.** The upgrade was correct, but app code turned
   "deny" into "crash". Only an end-to-end test against a running server caught it.
4. **Delete before you patch.** Six unused packages accounted for 27 of the 95 advisories.
5. **Scanners ingest SBOMs.** A committed historical SBOM was itself scanned as live inventory
   and produced 92 false positives. SBOMs belong to build artifacts and attestations, not the source tree.
6. **Check advisory data at the source.** Verifying first-patched versions showed that Vite 5.x
   could not be fully fixed, and that npm's suggested `drizzle-kit` "fix" would not remove the
   advisory.

## 6. Owner actions required (cannot be done from a pull request)

| # | Action | Why |
|---|---|---|
| A1 | **Not applicable.** The repository owner reports that there is no production deployment, so there is nothing to redeploy. Live Replit exposure was not verified. Any future deployment should use this branch's `.replit` configuration (`npm run build` + `npm run start`). | R1 is resolved in configuration |
| A2 | Update `.replit` modules to `nodejs-22` and a supported Go (`go-1.26`+) | Node 20 and Go 1.20 are EOL; Go 1.20 adds 38 reachable stdlib advisories |
| A3 | Update the AWS role trust policy `sub` to `repo:canfixit/GeologicalAI:environment:production` (see `.github/workflows/README.md`) and add required reviewers to the `production` environment | Required by the new `environment:` in `deploy.yml`; prevents any branch from assuming the role |
| A4 | Configure a remote Terraform backend (S3 + locking) before the first automated apply | CI runners start with empty state |
| A5 | Repository ruleset on `main`: require PRs, 1 review, and status checks `CI`, `Dependency Review`, `CodeQL` | Scorecard Branch-Protection and Code-Review; makes the new gates enforceable |
| A6 | Enable private vulnerability reporting, Dependabot security updates and code scanning default alerts | SECURITY.md references private reporting |
| A7 | Decide on a `LICENSE` file (`package.json` declares MIT, but there is no LICENSE file) | Legal decision; Scorecard License check |
| A8 | Approve (or not) `publish_results: true` in `scorecard.yml` | External publication of results |
| A9 | Close Dependabot PR #1 as superseded | Conflicts with this lockfile |

## 7. Residual risk register

| ID | Risk | Likelihood / impact | Treatment | Review by |
|---|---|---|---|---|
| R1 | The `.replit` deployment configuration specified the dev server with `allowedHosts: true` (DNS-rebinding protection off); the Vite dev server is not designed as an internet-facing service. Live exposure unverified; owner reports no production deployment | Low / High | **Resolved in config** (`.replit` production mode) and mitigated (patched Vite, no crash); A1 not applicable | Before any deployment |
| R2 | GHSA-67mh-4wv8-2f99: esbuild 0.18/0.19 dev-server CORS, inside `drizzle-kit` (dev CLI, never calls `serve`) | Very low / Low | Accepted until 2027-03-09 (`osv-scanner.toml`) | 2027-03-09 |
| R3 | GHSA-rj75-hqrm-r3gf: postcss-selector-parser quadratic parsing; build-time, first-party CSS only | Very low / Low | Accepted until 2027-03-09 | 2027-03-09 |
| R4 | GHSA-mrhx-c7xc-m3w5: zod 3 memory exhaustion. Zod is a runtime dependency that production loads (via `shared/schema.ts`), but no route validates requests with it, so the affected code path was assessed as unused | Low / Medium | Accepted until 2027-03-09; follow-up: zod 4 + drizzle-zod migration before any request validation is added | 2027-03-09 |
| R5 | 27 further unused runtime dependencies (no current advisories) | n/a / Medium (surface) | Follow-up PR to remove them | Next sprint |
| R6 | EOL toolchains in `.replit` (Node 20, Go 1.20) | Medium / Medium | A2 | Next deploy |
| R7 | Lambda on `nodejs22.x` (EOL April 2027); `nodejs24.x` requires AWS provider v6 | Low / Low | Plan provider v6 migration | Q1 2027 |
| R8 | No unit or integration tests; 4 pre-existing TypeScript errors | Medium / Medium | Regression harness gates CI; add tests and fix TS errors, then make `tsc` blocking | Next sprint |
| R9 | npm lifecycle scripts still execute during `npm ci` | Low / Medium | Mitigated: no credentials in the build job, registry signatures verified, 7-day cooldown. Consider `--ignore-scripts` after testing native optional deps | Q1 2027 |
| R10 | `deploy.yml` has not yet run end-to-end against AWS (it never ran before either) | Medium / Medium | Validated statically (actionlint, schema, `terraform validate`); first run needs A3/A4 and observation | First deploy |
| R11 | Frontend calls relative `/api/*`, but on S3 hosting the API is on API Gateway (`VITE_API_BASE_URL` is set but never read) | n/a (functional) | Out of scope; reported | Owner |

## 8. Reproducing the results

Requires only Docker.

```bash
# Regression and smoke tests (writes docs/security/results/$LABEL/)
LABEL=after HOST_UID=$(id -u) HOST_GID=$(id -g) \
  docker compose -f scripts/security/compose.yml run --rm regression

# SCA, SBOM, workflow lint, secrets, Scorecard (local)
LABEL=after HOST_UID=$(id -u) HOST_GID=$(id -g) \
  docker compose -f scripts/security/compose.yml --profile scan up

# Before: run the same harness against a worktree of main@29ff368 with scripts/security/ copied in.
```

Verify a deployed artifact's provenance:

```bash
gh attestation verify frontend-dist.tar.gz --repo canfixit/GeologicalAI \
  --signer-workflow canfixit/GeologicalAI/.github/workflows/deploy.yml
```
