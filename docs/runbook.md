# Runbook

## Releasing (production pipeline)

1. Merge to `main` through a reviewed PR (branch protection is **your** job; see threat model).
2. Tag: `git tag vX.Y.Z && git push origin vX.Y.Z`.
3. `release.yml` runs: build by digest → Grype gate → SBOM → keyless sign + SBOM attestation → SLSA provenance → **verify job** → promote (version tag added only after verification).
4. Deploy using the **digest** printed by the build job, never the tag.

## First-time production setup

1. Copy `.github/` and `deploy/` into your repo; replace `OWNER` in `deploy/base/deployment.yaml`.
2. Repository settings: Actions may create OIDC tokens; GHCR package visibility as you need.
3. Cut a test release `v0.0.1`. Then inspect the **real** attestations before enforcing anything:
   ```bash
   cosign download attestation ghcr.io/<owner>/<repo>/inventory-api@sha256:<digest> \
     | jq -r .payload | base64 -d | jq .
   ```
   Confirm the provenance field paths used in `policy/prod/verify-images.yaml.tmpl`.
4. `GITHUB_REPO=owner/repo make render-prod`, apply the rendered policies in **Audit** mode.
5. Review policy reports for a week. Then switch both policies to `[Deny]`.
6. Label namespaces you want protected: `kubectl label ns <ns> supply-chain/verify-images=true`.

## Triage: "my deploy was denied"

| Message contains | Likely cause | Fix |
|---|---|---|
| `must be signed by` / `no signatures found` | Unsigned, wrong identity, or the verifier cannot read the registry | Check `cosign verify` with the pinned identity; check Kyverno logs for registry/TLS errors |
| `SBOM attestation` | Attestation missing or signed by another identity | Re-run the release; confirm the SBOM step succeeded |
| `provenance` | Missing, wrong generator, or built from an unexpected ref | Inspect it (command above); never loosen the policy to "make it pass" |
| `digest` / `approved registry` | Manifest uses a tag or another registry | Deploy by digest from the approved registry |

Kyverno logs: `kubectl -n kyverno logs deploy/kyverno-admission-controller | grep -i verif`

## Exceptions (break-glass)

Do not edit the policy to let one image through. Instead: use a Kyverno
`PolicyException` scoped to one namespace and one image, with an owner, a
ticket and an expiry date, and review all open exceptions monthly. Alert on every use.

## Webhook availability

The policies fail closed. Run the admission controller with ≥3 replicas and a
PodDisruptionBudget in production, and exclude `kube-system` and `kyverno`
namespaces (the namespace opt-in label already does this for this lab).
If Kyverno is down, new pods in protected namespaces cannot be created;
existing pods keep running.

## Upgrading tools

Pin and re-test together: Kyverno chart, cosign, syft, grype, slsa-verifier,
`slsa-github-generator`. When the generator version changes, update the
identity in `policy/prod/verify-images.yaml.tmpl` **and** `release.yml`.
Dependabot opens PRs for the SHA-pinned actions; the generator tag is manual.

## Key rotation (lab or key-based setups)

Generate a new pair, add the new public key to the policy next to the old one,
re-sign supported images, then remove the old key. Never reuse keys across
environments.

## If a signing identity or workflow is compromised

Treat it as an incident and report it through the company incident process
promptly. Rotate or disable the workflow, change the policy identity so
previously signed artifacts stop verifying, rebuild and re-release from a clean
commit, and review what was deployed using the compromised identity (SBOM and
provenance make this query possible).
