# Security policy

## Reporting a vulnerability

Please do not open a public issue for security problems.

Use GitHub's **private vulnerability reporting**: on the repository page, open
the **Security** tab and choose **Report a vulnerability**. Include the
affected file or component, steps to reproduce, and the impact you expect.

Reports are acknowledged within a few working days.

## Scope

In scope: the application under `app/`, the pipeline under `.github/workflows/`,
the scripts under `scripts/`, and the Kubernetes and Kyverno configuration under
`deploy/` and `policy/`.

Out of scope: vulnerabilities in third-party tools themselves (Cosign, Syft,
Grype, Kyverno, Sigstore); please report those to their maintainers.

## Supported versions

Only the latest tagged release receives fixes.

## Verifying a release

Every release image is signed and carries an SBOM and SLSA provenance. Verify
before you run it; see `docs/runbook.md` and `scripts/verify.sh`.
