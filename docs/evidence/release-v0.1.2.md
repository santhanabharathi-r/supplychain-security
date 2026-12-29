# Release evidence: v0.1.2

- Image: `ghcr.io/santhanabharathi-r/supplychain-security/inventory-api@sha256:149f7282e7992e1ccc18c74d88b7fd09b038a5b30e47375417a64c944193dfff`
- Captured: 2026-12-29T19:32:39Z (UTC)
- Mode: keyless
- cosign: v3.1.7

Raw output from the verification tools. Not edited.

## Artifacts attached to the image

```
$ cosign tree ghcr.io/santhanabharathi-r/supplychain-security/inventory-api@sha256:149f7282e7992e1ccc18c74d88b7fd09b038a5b30e47375417a64c944193dfff
📦 Supply Chain Security Related artifacts for an image: ghcr.io/santhanabharathi-r/supplychain-security/inventory-api@sha256:149f7282e7992e1ccc18c74d88b7fd09b038a5b30e47375417a64c944193dfff
└── 💾 Attestations for an image tag: ghcr.io/santhanabharathi-r/supplychain-security/inventory-api:sha256-149f7282e7992e1ccc18c74d88b7fd09b038a5b30e47375417a64c944193dfff.att
   └── 🍒 sha256:d1599ed619321d67d3332d80cefeece0313c3abf9a083f84631c8d8b403f16ea
└── 🔗 https://spdx.dev/Document artifacts via OCI referrer: ghcr.io/santhanabharathi-r/supplychain-security/inventory-api@sha256:41a37059d8497c0275987d7f3105e02c02831b6559b9c889cf08b193c5c1015e
   └── 🍒 sha256:c3705db1c219d3d4cf7590ec8482385174c1059e97f26925e17d8ee60ba95fec
└── 🔗 https://sigstore.dev/cosign/sign/v1 artifacts via OCI referrer: ghcr.io/santhanabharathi-r/supplychain-security/inventory-api@sha256:4356e21b315e491ca42103144d17d3d9e4c9420158cb0aa35f72d784e4f7bfa0
   └── 🍒 sha256:713370bfa31669fe4cbe10e49831600565fc6ec629925df114bd69a07c616f1b
```

## Signature verification (identity pinned)

```
$ cosign verify --certificate-identity-regexp ^https://github\.com/santhanabharathi-r/supplychain-security/\.github/workflows/release\.yml@refs/tags/v[0-9]+\.[0-9]+\.[0-9]+$ --certificate-oidc-issuer https://token.actions.githubusercontent.com ghcr.io/santhanabharathi-r/supplychain-security/inventory-api@sha256:149f7282e7992e1ccc18c74d88b7fd09b038a5b30e47375417a64c944193dfff

Verification for ghcr.io/santhanabharathi-r/supplychain-security/inventory-api@sha256:149f7282e7992e1ccc18c74d88b7fd09b038a5b30e47375417a64c944193dfff --
The following checks were performed on each of these signatures:
  - The cosign claims were validated
  - Existence of the claims in the transparency log was verified offline
  - The code-signing certificate was verified using trusted certificate authority certificates

[{"critical":{"identity":{"docker-reference":"ghcr.io/santhanabharathi-r/supplychain-security/inventory-api@sha256:149f7282e7992e1ccc18c74d88b7fd09b038a5b30e47375417a64c944193dfff"},"image":{"docker-manifest-digest":"sha256:149f7282e7992e1ccc18c74d88b7fd09b038a5b30e47375417a64c944193dfff"},"type":"https://sigstore.dev/cosign/sign/v1"},"optional":{}}]
```

## SBOM attestation: verified

Packages in SBOM: 18

First 10 packages:

```
base-files 13.8+deb13u8
ca-certificates 20250419+deb13u1
github.com/beorn7/perks v1.0.1
github.com/cespare/xxhash/v2 v2.3.0
github.com/munnerz/goautoneg v0.0.0-20191010083416-a7dc8b61c822
github.com/prometheus/client_golang v1.25.0
github.com/prometheus/client_model v0.6.3
github.com/prometheus/common v0.72.0
github.com/prometheus/procfs v0.22.0
golang.org/x/sys v0.48.0
```

## Vulnerability scan of the attested SBOM

```
$ grype sbom:/var/folders/3y/rjj287jn76n7w64zgfz89_x00000gn/T/tmp.w5HyQ5Oab2/sbom.json --fail-on high
[0000]  WARN go binary packages were found but none carry function symbols; go vulnerability matching falls back to module granularity and may report false positives. if scanning an SBOM, regenerate it with symbol capture enabled for more precise results.
No vulnerabilities found
```

## SLSA provenance verification

```
$ slsa-verifier verify-image ghcr.io/santhanabharathi-r/supplychain-security/inventory-api@sha256:149f7282e7992e1ccc18c74d88b7fd09b038a5b30e47375417a64c944193dfff --source-uri github.com/santhanabharathi-r/supplychain-security --source-tag v0.1.2
Verified build using builder "https://github.com/slsa-framework/slsa-github-generator/.github/workflows/generator_container_slsa3.yml@refs/tags/v2.1.0" at commit 68e5099218aadba69897ebfecfdcd040cc969faf
PASSED: SLSA verification passed
```

## Provenance statement (decoded)

```
{
  "_type": "https://in-toto.io/Statement/v0.1",
  "predicateType": "https://slsa.dev/provenance/v0.2",
  "subject": [
    {
      "name": "ghcr.io/santhanabharathi-r/supplychain-security/inventory-api",
      "digest": {
        "sha256": "149f7282e7992e1ccc18c74d88b7fd09b038a5b30e47375417a64c944193dfff"
      }
    }
  ],
  "predicate": {
    "builder": {
      "id": "https://github.com/slsa-framework/slsa-github-generator/.github/workflows/generator_container_slsa3.yml@refs/tags/v2.1.0"
    },
    "buildType": "https://github.com/slsa-framework/slsa-github-generator/container@v1",
    "invocation": {
      "configSource": {
        "uri": "git+https://github.com/santhanabharathi-r/supplychain-security@refs/tags/v0.1.2",
        "digest": {
          "sha1": "68e5099218aadba69897ebfecfdcd040cc969faf"
        },
        "entryPoint": ".github/workflows/release.yml"
      },
      "parameters": {
        "vars": {}
      },
      "environment": {
        "github_actor": "santhanabharathi-r",
        "github_actor_id": "260720323",
        "github_base_ref": "",
        "github_event_name": "push",
        "github_head_ref": "",
        "github_ref": "refs/tags/v0.1.2",
        "github_ref_type": "tag",
        "github_repository_id": "1517075265",
        "github_repository_owner": "santhanabharathi-r",
        "github_repository_owner_id": "260720323",
        "github_run_attempt": "1",
        "github_run_id": "52596259156",
        "github_run_number": "3",
        "github_sha1": "68e5099218aadba69897ebfecfdcd040cc969faf",
        "github_event_payload": "(omitted here: the full push-event payload, including commit author details, is in the signed attestation)"
      }
    },
    "metadata": {
      "buildInvocationID": "52596259156-1",
      "completeness": {
        "parameters": true,
        "environment": false,
        "materials": false
      },
      "reproducible": false
    },
    "materials": [
      {
        "uri": "git+https://github.com/santhanabharathi-r/supplychain-security@refs/tags/v0.1.2",
        "digest": {
          "sha1": "68e5099218aadba69897ebfecfdcd040cc969faf"
        }
      }
    ]
  }
}
```

## Result: all checks passed
