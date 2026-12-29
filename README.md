# Software Supply Chain Security: build, sign, verify, admit

A Go service delivered through a pipeline where **nothing runs in Kubernetes
unless it can prove who built it, how it was built, and what is inside it.**
The checks run twice, in the pipeline and again at cluster admission, and a test
suite deliberately tries to deploy each kind of bad image to show they are refused.

[![ci](https://github.com/santhanabharathi-r/supplychain-security/actions/workflows/ci.yml/badge.svg)](https://github.com/santhanabharathi-r/supplychain-security/actions/workflows/ci.yml)

![Architecture: CI pipeline, OCI registry and Kubernetes admission control](docs/images/architecture.png)

*Steps 1–6 are the CI pipeline, 7–10 the cluster. Gates 6 and 9 run the same
checks in independent places.*

![Inventory UI](docs/images/ui.png)

*The service (Go, with an embedded web UI). The badge in the corner shows which
build is running.*

**Stack:** Go · Docker · Kubernetes (kind) · Kyverno · Cosign / Sigstore · SLSA ·
Syft · Grype · GitHub Actions · Kustomize · Helm

---

## Why this exists

Container images normally move from CI to production on trust. Whoever can push
to the registry, or alter the build, decides what runs. Real incidents show how
that goes wrong:

- **Build compromise.** In the 2020 SolarWinds attack, malicious code was
  inserted during the build, so the shipped software was genuine-looking but
  tampered. A signature alone would not have helped; knowing *how and where* it
  was built would.
- **Tampered tooling.** In 2021 the Codecov bash uploader was modified at its
  source, and customers' CI jobs ran the altered script.
- **"Are we affected?"** When Log4Shell was disclosed (December 2021), many
  teams could not quickly answer which of their systems contained the library.
  A stored software bill of materials answers that in minutes.

The common gap: teams *generate* signatures, SBOMs and provenance, but nothing
downstream **checks** them. An unsigned image, one built from the wrong branch,
or one pulled by a movable tag still runs. Evidence that nobody verifies gives
no protection.

## What I built

Every image has to pass four checks before it is allowed to run:

| Question | Evidence | Checked by |
|---|---|---|
| **Who** built it? | Cosign signature from a pinned identity | pipeline and Kyverno |
| **How** was it built? | SLSA provenance: source repo, branch, builder | pipeline and Kyverno (content, not just presence) |
| **What** is inside? | Signed SBOM (SPDX) + vulnerability gate | pipeline (Grype) |
| **Exactly which bytes?** | Reference by digest, from an approved registry | Kyverno |

---

## Concepts in plain language

<details>
<summary><b>Tag vs digest</b></summary>

A tag (`app:1.2`) is a movable label; whoever controls the registry can point it
at different content tomorrow. A digest (`app@sha256:…`) is a hash of the
image manifest, so it names exactly one set of bytes. Everything here deploys
by digest.
</details>

<details>
<summary><b>SBOM (software bill of materials)</b></summary>

A machine-readable inventory of the components inside an artifact, in SPDX or
CycloneDX format. I generate it with Syft, scan it with Grype, and attach it to
the image as a signed attestation so you can later answer "which of our images
contain library X?" without rebuilding anything.
</details>

<details>
<summary><b>Signature and attestation</b></summary>

A **signature** says an identity vouches for these bytes. An **attestation** is a
signed statement *about* the artifact (an in-toto statement with a typed
predicate): "this SBOM describes this image", "this image was built from that
commit". Cosign stores both next to the image in the registry, tied to its digest.
</details>

<details>
<summary><b>Provenance and SLSA</b></summary>

Provenance is an attestation describing the build: source repository and ref,
the builder, the build steps. SLSA (Supply-chain Levels for Software Artifacts)
grades how trustworthy that is. In the v1.0 Build track, level 1 means provenance
exists, level 2 means it is signed by a hosted build platform, and level 3 means
the build is hardened and isolated so that the build's own steps cannot forge it.
That is why CI uses a separate reusable workflow to generate it.
</details>

<details>
<summary><b>Keyless signing</b></summary>

Instead of a long-lived private key, the CI job proves its identity with an OIDC
token. Sigstore's Fulcio issues a certificate valid for minutes, bound to that
identity (for example "this repository's release workflow on a release tag"),
and the signature is recorded in the Rekor transparency log. Nothing persistent
exists to steal. Verification pins both the identity and the issuer.
</details>

<details>
<summary><b>Admission control</b></summary>

Kubernetes can ask a webhook to approve or reject every create or update. Kyverno
uses that to run the verification again inside the cluster, so even someone with
`kubectl` access cannot run an image the pipeline never approved.
</details>

---

## What the pipeline does

| Stage | Tool | What it proves or enforces |
|---|---|---|
| Build | Docker buildx, digest-pinned bases, distroless, non-root | Reproducible, minimal image; pushed by digest, untagged |
| Vulnerability gate | Grype (image and SBOM), `govulncheck`, Dependabot | Known high-severity issues fail the build |
| SBOM | Syft (SPDX) | Inventory of what shipped |
| Sign + attest | Cosign | Identity-bound signature and SBOM attestation |
| Provenance | `slsa-github-generator` | Isolated, signed record of how it was built |
| Verify | `scripts/verify.sh` in a separate read-only job | Signature, SBOM, provenance and scan re-checked before promotion |
| Promote | `scripts/tag-digest.sh` | Version tag added to the verified manifest, unchanged, only after verification passes |
| Admit | Kyverno `ImageValidatingPolicy` + allow-list | Cluster re-verifies; denies tags, unsigned, wrong source, foreign images |
| Run | Pod Security `restricted`, read-only FS, default-deny NetworkPolicy | Limits damage if something still goes wrong |

## See it work

Verification of a good image, real output from `scripts/verify.sh` (digests shortened):

```
--- 1/4 image signature (key)
ok: signature verified for sha256:117f08db…
--- 2/4 SBOM attestation
ok: SBOM attestation verified (18 packages)
--- 3/4 SLSA provenance
ok: provenance verified; source=git+https://github.com/lab-org/supplychain-lab@refs/heads/main
--- 4/4 vulnerability gate on the attested SBOM (fail on >= high)
No vulnerabilities found

VERIFIED: localhost:5001/inventory-api@sha256:117f08db…
```

Then `make test-policy` tries to deploy nine variants. Real output, with the denial messages left out:

```
 PASS ADMITTED as expected: signed + SBOM + provenance, by digest (Pod)
 PASS ADMITTED as expected: signed + SBOM + provenance, by digest (Deployment)
 PASS DENIED   as expected: unsigned image
 PASS DENIED   as expected: signed by an UNTRUSTED key
 PASS DENIED   as expected: signed but NO provenance attestation
 PASS DENIED   as expected: signed + attested, but provenance says feature branch
 PASS DENIED   as expected: good image referenced by TAG, not digest
 PASS DENIED   as expected: unsigned image inside a Deployment (autogen rule)
 PASS DENIED   as expected: unrelated public image (registry allow-list)
==> Result: 9 passed, 0 failed
```

Each denial carries the policy's own reason, for example
`Policy verify-inventory-image failed: image must carry signed provenance` or
`Policy restrict-image-sources failed: only digest-pinned images from the approved lab registry are allowed in this namespace`.

## Run it yourself

Requires: `docker`, `kind`, `kubectl`, `helm`, `cosign`, `syft`, `grype`, `jq`, `openssl`, `go`.

```bash
make lab-test        # cluster + registry + Kyverno, build/sign 5 variants, policies, tests, deploy
make help            # run the steps individually
make lab-down        # remove the cluster and registry
make clean           # remove generated keys, certs and SBOMs
```

To open the UI afterwards:

```bash
kubectl -n inventory port-forward svc/inventory-api 8080:80
# http://localhost:8080
```

The lab creates a kind cluster `supplychain-lab` and a registry container
`kind-registry` (loopback only, TLS from a throwaway CA that is never added to
your system trust store). `make lab-down` removes exactly those.

---

## Design decisions

| Decision | Why |
|---|---|
| **Verify twice**: `scripts/verify.sh` in CI, Kyverno at admission | Independent code paths. A bug or bypass in one doesn't open the other, and someone with `kubectl` access can't skip the pipeline. |
| **Deploy by digest, never by tag** | Tags can be moved. A digest names exactly the bytes that were scanned and signed. The policy denies tag references. |
| **Build by digest, tag only after verification** | The release pushes an untagged image, verifies it in a separate read-only job, and only then adds the version tag. A failed image never gets a friendly name. |
| **Keyless signing in CI, keys in the lab** | CI has a workload identity (GitHub OIDC), so there is no long-lived key to leak. A local cluster has no OIDC, so the lab uses throwaway keys with the same verification logic. |
| **Pin the signer identity, not just "is signed"** | A signature only means something if you say *who* may sign. Policies pin issuer and exact workflow. |
| **Check provenance content, not just presence** | Provenance from the wrong branch is still a valid document. The policy compares source repo and ref. |
| **Fail closed, opt-in namespaces** | If verification can't run, the request is denied. Namespaces opt in by label, so system namespaces are never affected. |
| **Audit first in production** | Production policies start in `Audit`: observe real denials, then switch to `Deny`. Enforcing on day one breaks deploys. |
| **Isolated provenance generator** | `slsa-github-generator` runs as a separate reusable workflow the build job cannot tamper with, which is what moves provenance toward SLSA Build L3. |
| **Embedded UI, strict CSP** | Assets are compiled into the binary so the SBOM and signature cover them; no inline scripts, no third-party origins. |

## Problems I hit and how I solved them

1. **Kyverno couldn't read signatures from the lab registry.** Cosign v3 stores
   signatures and attestations as OCI referrers, and Kyverno's referrer lookup
   ignores the insecure-registry setting. A `.local` hostname workaround didn't
   help either. *Fix:* run the lab registry with TLS from a throwaway CA, and
   trust that CA on the kind nodes (containerd `certs.d`) and inside Kyverno
   (`SSL_CERT_DIR`), without touching the host trust store.
2. **My negative tests passed for the wrong reason.** The first run showed
   6 of 8 "passing" because *everything* was denied, including the good image.
   *Fix:* a denial test only counts if the good image is admitted too, and each
   denial checks the specific reason.
3. **Image verification silently skipped unrelated images.** A policy scoped by
   image glob only evaluates matching images, so `nginx` walked straight through.
   *Fix:* a companion allow-list policy denying anything outside the approved,
   digest-pinned registry path.
4. **Provenance present but untrusted.** Requiring a provenance attestation is
   not enough, since one from a feature branch is still valid. *Fix:* the policy
   reads the payload and checks source repo and ref, with a test image built to
   fail exactly that check.
5. **Attestation type mismatch.** Kyverno reads in-toto attestations stored as
   referrers (`intoto:`); my first policy used `referrer:` and denied everything.
   *Fix:* found in the verifier's error message and corrected.
6. **Cosign v3 flag changes.** `--tlog-upload=false` is rejected unless the
   signing config is also disabled, which matters when lab signatures must not
   reach the public log. *Fix:* the explicit flag pair in the lab script.
7. **Tooling assumptions about localhost.** `docker buildx imagetools` assumes
   plain HTTP for localhost, which broke against the TLS registry. *Fix:* read
   the digest from the build metadata file, which is also more reliable.
8. **Deprecated policy API.** Kyverno 1.20 deprecates `ClusterPolicy`. *Fix:*
   wrote the policies as `ImageValidatingPolicy` and `ValidatingPolicy` (CEL).
9. **The verify job failed on its first real run, and said the wrong thing.**
   The vulnerability gate in `verify.sh` ran in a job where Grype was never
   installed, and the script reported "vulnerabilities found" for a missing
   binary. The release was correctly blocked, but the message was misleading.
   *Fix:* install Grype in the job, and check for every required tool up front
   so a setup error is never reported as a security finding.
10. **The release tag pointed at bytes nobody had signed.** The promote step
    used `docker buildx imagetools create --tag`, which does not just add a tag:
    it wraps the image in a new index with a new digest. Signature, SBOM and
    provenance were all attached to the original digest, so
    `inventory-api:v0.1.1` resolved to an unsigned wrapper. I found it when the
    evidence capture ran `cosign verify` against the tag's digest and got "no
    signatures found". *Fix:* `scripts/tag-digest.sh` copies the exact manifest
    bytes under the tag, and fails unless the tag resolves to the verified
    digest.

## Threat model (summary)

| Threat | Control |
|---|---|
| Image swapped or modified in the registry | Signature on the digest, verified in CI and at admission |
| Image built on a laptop or from the wrong branch | Pinned signer identity and provenance content check |
| Tag moved to different content | Digest-only deploys; tags denied |
| Unrelated or typosquatted image in the namespace | Registry allow-list policy |
| Known-vulnerable dependency or base image | Grype gate on image and SBOM, `govulncheck`, Dependabot |
| "Are we affected by CVE-X?" after release | Signed SBOM stored with every image |
| Forged provenance from a compromised build step | Isolated reusable-workflow generator, pinned by identity |
| Stolen signing key | Keyless, short-lived certificates in CI |
| Malicious action update | Actions pinned by commit SHA, least-privilege job permissions |
| Container misbehaviour after deploy | Pod Security `restricted`, read-only root FS, no capabilities, default-deny NetworkPolicy |

A signature means "this identity vouched for these bytes", not "these bytes are
safe". What the controls do not cover, and the trust assumptions behind them, are
in [`docs/threat-model.md`](docs/threat-model.md).

---

## Test results (local kind cluster)

| Check | Result |
|---|---|
| `go vet`, `go test -race` | pass |
| Image rebuild | identical digest on rebuild |
| Syft SBOM and Grype scan | SBOM generated; no vulnerabilities at run time (this changes daily) |
| Admission tests | **9 of 9** behave correctly |
| Deploy by digest | passes Pod Security `restricted`, readiness and an API smoke test |
| Web UI | loads, add/edit/delete work, no console or CSP errors |

Tested with cosign v3.1, Syft 1.5x, Grype 0.12x, Kyverno 1.20 (chart 3.10.0) and
Kubernetes 1.37 (kind). Re-test when upgrading any of them.

## Environments and status

The same checks run in both environments; what differs is where the signing
identity comes from.

| | Local lab (`make lab-test`) | GitHub production pipeline |
|---|---|---|
| Signing | Cosign key pair | Keyless: GitHub OIDC identity, Fulcio, Rekor |
| Provenance | Generated locally to exercise the policy | `slsa-github-generator` isolated reusable workflow |
| Transparency log | Not used; nothing is published | Public Rekor |
| Kyverno | Single replica | 3 replicas, see [`deploy/prod/kyverno-values.yaml`](deploy/prod/kyverno-values.yaml) |
| Policy mode | `Deny` | `Audit`, then `Deny` once release evidence is confirmed |
| Status | 9 of 9 admission tests pass; verified image deployed by digest | `v0.1.2` released: signature, SBOM, SLSA provenance and scan all verified from outside the pipeline ([evidence](docs/evidence/release-v0.1.2.md)) |

Go-live steps and branch-protection settings:
[`docs/production-checklist.md`](docs/production-checklist.md).

**Scope.** Controls cover the application image. `slsa-github-generator` is
pinned by tag because that project requires it; every other action is pinned by
commit SHA. Base-image signatures, Helm charts, Terraform modules and runtime
detection (Falco) are on the roadmap.

## Repository layout

```
.
├── app/                    Go service (API + embedded web UI), Dockerfile, tests
│   ├── cmd/server/         entrypoint: API port + admin port
│   └── internal/           api, config, store, ui (embedded assets), version
├── deploy/                 Kustomize hardened base + lab overlay; prod/ Kyverno HA values
├── policy/
│   ├── lab/                Kyverno policies used by the local lab (key-based)
│   └── prod/               templates for the real pipeline (keyless; Audit mode)
├── scripts/                lab-up, build-sign, verify, test-policy, deploy, ...
├── kind/                   kind cluster and Kyverno lab settings
├── .github/                ci.yml, release.yml, dependabot.yml
├── docs/                   threat-model, runbook, production-checklist, evidence/, images/
├── SECURITY.md             vulnerability reporting policy
└── Makefile                one-command entry points
```

## Documentation

- [`docs/threat-model.md`](docs/threat-model.md): what each control stops, and what it does not.
- [`docs/runbook.md`](docs/runbook.md): releasing, first-time production setup, denial triage, exceptions, upgrades.
- [`docs/production-checklist.md`](docs/production-checklist.md): go-live and repository hardening checklist.
- [`SECURITY.md`](SECURITY.md): how to report a vulnerability.

## Roadmap

Switch the prod policies to `Deny` after the first release evidence; runtime
detection with Falco; base-image signature verification; scheduled SBOM
re-scanning; VEX statements.

## Security notes

- Keyless signing on the public Sigstore instance writes the repository name and
  image digest to the public Rekor transparency log. Decide whether that is
  acceptable before using the pipeline on a private repository; alternatives are
  a private Sigstore deployment or KMS-backed keys.
- Treat provenance as only as trustworthy as the review process on the commit it
  describes: enable branch protection and required reviews on `main`.
