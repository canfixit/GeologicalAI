# Security Policy

## Reporting a vulnerability

Please **do not** open a public issue for security problems.

Report vulnerabilities privately through GitHub:
**Security tab → Report a vulnerability** (GitHub private vulnerability reporting).

Include the affected component, steps to reproduce, and the impact you observed.
We aim to acknowledge reports within 5 business days.

## Supported versions

Only the `main` branch is supported. Fixes are not back-ported.

## Supply-chain controls

The controls in place (dependency review, SBOM, build provenance, pinned actions,
continuous scanning) and the current accepted residual risks are documented in
[`docs/security/SUPPLY_CHAIN_ASSESSMENT.md`](docs/security/SUPPLY_CHAIN_ASSESSMENT.md).

Release artifacts deployed by `.github/workflows/deploy.yml` carry a signed SLSA build
provenance attestation and an SBOM attestation. Verify with:

```bash
gh attestation verify frontend-dist.tar.gz --repo canfixit/GeologicalAI
```
