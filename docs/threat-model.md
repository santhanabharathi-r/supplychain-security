# Supply-chain threat model for `inventory-api`

What each control stops, what it does **not**, and where it is proven.
"Lab" = exercised by `make lab-test`. "Prod" = written but not yet run on GitHub.

| # | Threat | Control | Where | Does NOT cover |
|---|---|---|---|---|
| 1 | Image replaced or modified in the registry after build | Signature on the digest; cluster verifies it | Lab + Prod | A compromised signing identity |
| 2 | A developer pushes an image built on a laptop | Policy pins signer identity to the release workflow (prod) / the lab key | Lab (key), Prod (identity) | Someone who can run the release workflow |
| 3 | Image built from the wrong branch or repo | Provenance content checked (source URI) | Lab (self-attested), Prod | Malicious code merged into the right branch |
| 4 | Tag moved to a different image ("latest" attack) | Deploy by digest only; policy denies tags | Lab + Prod | n/a |
| 5 | Unrelated or typosquatted image run in the namespace | Registry allow-list policy | Lab + Prod | Namespaces that did not opt in via the label |
| 6 | Known-vulnerable dependency or base image shipped | Grype gate in CI on the image and again on the attested SBOM; `govulncheck`; Dependabot | Lab (Grype) + Prod (CI) | Unknown/zero-day flaws; vulnerabilities disclosed after release (re-scan SBOMs on a schedule) |
| 7 | "Which of our images contain library X?" after a new CVE | SBOM stored as a signed attestation per image | Lab + Prod | SBOM accuracy depends on the generator; it can miss statically linked or vendored code |
| 8 | Compromised CI step forges provenance | Provenance from an isolated reusable workflow (SLSA generator), pinned by identity | Prod only | A compromise of GitHub itself or of the generator project |
| 9 | Stolen long-lived signing key | Keyless signing: short-lived certificates bound to the workflow's OIDC identity | Prod only | Anyone who can trigger a run on a release tag |
| 10 | Malicious GitHub Action update | Actions pinned by commit SHA; Dependabot proposes updates; minimal per-job `permissions` | Prod | The SLSA generator, which must be pinned by tag |
| 11 | Container breakout or privilege abuse after deploy | Pod Security `restricted`, read-only root FS, no capabilities, non-root, default-deny NetworkPolicy, no service-account token | Lab | Kernel exploits; use runtime detection (e.g. Falco) as a next layer |
| 12 | Admission webhook bypassed or down | `failurePolicy: Fail` (fail closed); namespace opt-in label | Lab | Cluster admins who can edit the policy or the namespace label; protect both with RBAC and GitOps |

## Trust anchors, stated plainly

You are trusting: the signing identity configured in the policy, the Sigstore
public-good infrastructure (prod), GitHub's OIDC issuer and runners, the
`slsa-github-generator` project, Kyverno, and your own policy files. A signature
means *"this identity vouched for these bytes"*, not *"these bytes are safe"*.

## Things deliberately left out

- Base-image provenance (we pin by digest and scan; we do not verify upstream signatures).
- Signing and verifying Helm charts, Terraform modules or build tooling.
- Runtime detection (Falco), vulnerability re-scanning on a schedule, VEX statements.
- Registry-side controls (immutable tags, retention, access logs).
- Branch protection, required reviews and CODEOWNERS on this repository. **Provenance only
  proves which commit was built; it is worth no more than the review process on that commit.**

## Privacy note for the public Sigstore instance

Keyless signing writes the workflow identity (repository name, ref) and artifact
digest to the public Rekor transparency log. That is by design and cannot be
removed afterwards. For private or client repositories, decide with your
security lead whether that disclosure is acceptable, or use a private Sigstore
deployment or key-based signing with KMS.
