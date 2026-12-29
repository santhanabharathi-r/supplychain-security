# Production checklist

Work top to bottom. Each item says how to check it.

## 1. Repository hardening (GitHub settings)

Provenance only proves *which commit* was built. Its value equals the review
process on that commit.

- [ ] **Branch protection or ruleset on `main`**: require a pull request, at least
      one approving review, the `ci` checks (`test`, `image-scan`, `manifests`),
      up-to-date branches, and block force pushes and deletions.
- [ ] **Tag ruleset for `v*`**: restrict who can create release tags.
      *This matters more than it looks:* the signing identity in the policy
      accepts any tag matching `vX.Y.Z` on this repository, so anyone who can
      push such a tag can produce a validly signed release.
- [ ] **Secret scanning and push protection** enabled.
- [ ] **Dependabot alerts and security updates** enabled (version updates are
      configured in `.github/dependabot.yml`).
- [ ] **Private vulnerability reporting** enabled (referenced by `SECURITY.md`).
- [ ] **Actions**: default `GITHUB_TOKEN` permissions set to read-only. Workflows
      already request only what each job needs.
- [ ] **GHCR package**: link it to the repository; set visibility deliberately.
- [ ] **CODEOWNERS** for `.github/`, `policy/`, `scripts/verify.sh` and `deploy/`,
      so changes to the controls themselves need an owner's review.

## 2. First release and evidence

- [ ] Push `main`; confirm the `ci` workflow is green.
- [ ] `git tag v0.1.0 && git push origin v0.1.0`; confirm `release` is green
      (`build`, `provenance`, `verify`, `promote`).
- [ ] Capture the proof from the real release:
      ```bash
      MODE=keyless GITHUB_REPO=<owner>/<repo> RELEASE_TAG=v0.1.0 \
      IMAGE=ghcr.io/<owner>/<repo>/inventory-api DIGEST=sha256:<from build job> \
      make evidence
      ```
      The script exits non-zero if any check fails. Commit the file it writes
      under `docs/evidence/` and link it from the README.
- [ ] Read the decoded provenance in that file and confirm the field paths used
      by `policy/prod/verify-images.yaml.tmpl` (`predicate.invocation.configSource.uri`).
      Fix the template if the real data differs.

## 3. Cluster rollout

- [ ] Install Kyverno with `deploy/prod/kyverno-values.yaml` (3 admission replicas,
      PodDisruptionBudget, spread across nodes). Pin and record the chart version.
- [ ] `GITHUB_REPO=<owner>/<repo> make render-prod`, apply in **Audit**.
- [ ] Label namespaces: `kubectl label ns <ns> supply-chain/verify-images=true`.
- [ ] Review policy reports for about a week: no unexplained violations.
- [ ] Switch both prod policies to `[Deny]`, re-apply, then run the denial cases
      (unsigned, wrong identity, tag reference, unrelated image) against the
      real registry and record that each is refused.

## 4. Operations

- [ ] Alert on policy denials and on Kyverno admission-controller availability.
- [ ] Exception process: scoped `PolicyException`, owner, ticket, expiry; review monthly.
- [ ] Re-scan stored SBOMs on a schedule, so CVEs published after release are caught.
- [ ] Upgrade tools together and re-run `make lab-test`; update the generator
      identity in the policy and `release.yml` at the same time.
