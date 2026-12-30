# Trivy IaC Findings Report

**Generated:** 2026-12-28 · **Last updated:** 2026-12-30
**Scanner:** Trivy 0.77.0 (local run with the same checks as the pipeline; the workflow uses `aquasecurity/trivy-action@v0.36.0`, which bundles Trivy v0.70.0 by default — findings may differ slightly between versions, but the checks below are stable)
**Gate configuration:** `.github/workflows/deploy.yml` → `static-analysis` job → `severity: HIGH,CRITICAL`, `exit-code: 1` (the deploy is blocked when any HIGH or CRITICAL misconfiguration is found)

## How to reproduce

```bash
# requires trivy >= 0.69 (https://trivy.dev/latest/getting-started/installation/)
trivy config --severity HIGH,CRITICAL --exit-code 1 cfn-templates/
```

## Current state

The gate **passes**: 0 findings (verified by local Trivy scan, 2026-12-30). All accepted findings are documented with rationale in `.trivyignore`, plus one inline suppression in the template itself:

| Check | Template | Severity | Acceptance |
|---|---|---|---|
| AWS-0132 | `template-s3.yml` | HIGH | Permanent for the lab: SSE-S3 is sufficient for an artifacts bucket |
| AWS-0053 | `template-alb.yml` | HIGH | **Temporary** — public ALB is the design; TLS work planned soon |
| AWS-0054 | `template-alb.yml` | CRITICAL | **Temporary** — plain HTTP listener; TLS work planned soon |
| AWS-0011 | `template-cfn.yml` | HIGH | **Lab-only** — WAF is metered and CLOUDFRONT-scoped web ACLs must live in us-east-1 |
| AWS-0013 | `template-cfn.yml` | HIGH | **Lab-only** — inline `# trivy:ignore:` comment; the default `*.cloudfront.net` certificate pins the viewer policy to TLSv1 |

---

## Category A — findings with verified fixes (9)

> **Status (2026-12-28): APPLIED.** A1, A3, A4, A5 and A2-option-1 (SSE-S3) are live in `cfn-templates/`. Re-scan verified: 8 of 9 findings cleared; only AWS-0132 remains, as predicted for the SSE-S3 choice.

All snippets below were applied to a copy of the templates and re-scanned: each one clears its finding under Trivy 0.77.0.

### A1. `template-s3.yml` — 4× missing public access block (AWS-0086, AWS-0087, AWS-0091, AWS-0093 — HIGH)

The artifacts bucket has no `PublicAccessBlockConfiguration`. It is private today (ACL `Private`), but nothing *prevents* a future policy or ACL from making it public.

**Verified fix** (clears all four checks):

```yaml
SimpleS3Bucket:
  Type: AWS::S3::Bucket
  DeletionPolicy: Delete
  Properties:
    BucketName: !Ref S3BucketName
    AccessControl: Private
    VersioningConfiguration:
      Status: Suspended
    PublicAccessBlockConfiguration:
      BlockPublicAcls: true
      BlockPublicPolicy: true
      IgnorePublicAcls: true
      RestrictPublicBuckets: true
```

No impact on the pipeline: the deploy uses `aws s3 cp` with account credentials, which is unaffected by the public access block.

### A2. `template-s3.yml` — bucket has no encryption at all (AWS-0132 reports under this, HIGH)

The bucket declares no `BucketEncryption`, so objects rely on the AWS account default. **Caveat (verified):** adding SSE-S3 (`AES256`) encrypts the bucket but **AWS-0132 keeps failing** — this specific check demands a *customer-managed* KMS key (SSE-KMS + CMK).

**Resolution (2026-12-28):** option 1 applied (`AES256`) and the residual AWS-0132 finding **accepted** — this is a lab artifacts bucket. The check is listed in `.trivyignore`, which the workflow passes to the scan via the `trivyignores` input.

Options:

1. **SSE-S3** — one block, no extra resources, no cost; clears the "unencrypted bucket" risk but not the check:

   ```yaml
   BucketEncryption:
     ServerSideEncryptionConfiguration:
       - ServerSideEncryptionByDefault:
           SSEAlgorithm: AES256
   ```

2. **SSE-KMS with a CMK** — clears AWS-0132, but adds a `AWS::KMS::Key` resource to the stack (~$1/key/month + API call costs) and a key policy to maintain. For a lab artifacts bucket this is likely overkill.

3. **Accept the finding** — once category B is decided, list `AVD-AWS-0132` in `.trivyignore` next to the others.

### A3. `template-alb.yml` — invalid headers not dropped (AWS-0052, HIGH)

**Trivy quirk discovered during verification:** the CloudFormation adapter only reads the `LoadBalancerAttributes` form of this setting — the top-level `DropInvalidHeaderFields: true` property (valid CloudFormation, and what the Terraform check reads) is **ignored**. Both snippets below are equivalent in AWS, but only the second one clears the check:

```yaml
# Works in AWS, but does NOT clear Trivy's check:
DropInvalidHeaderFields: true

# Verified fix — clears the check:
LoadBalancerAttributes:
  - Key: routing.http.drop_invalid_header_fields.enabled
    Value: true
```

No application impact: the LAMP app relies on standard headers only.

### A4. `template-asg.yml` — IMDSv2 not enforced (AWS-0130, HIGH)

The launch template lets instances use IMDSv1 (no token required), which is the vector for SSRF-based credential theft.

**Verified fix** — add to `LaunchTemplateData`:

```yaml
MetadataOptions:
  HttpEndpoint: enabled
  HttpTokens: required
```

Low risk, but note: if any instance script were using IMDSv1-style metadata without a token, it would start failing. None of the scripts in `scripts/` query the metadata service, so this is safe here.

### A5. `template-subnet.yml` — public subnets auto-assign public IPs (AWS-0164 ×2, HIGH)

`MapPublicIpOnLaunch: true` on `SimplePublicSubnet1`/`2`. **Safe to disable in this architecture** (verified reasoning, not runtime):

- The ALB is `internet-facing` and assigns its node IPs itself — it does not depend on the subnet setting.
- The NAT gateways use the explicitly allocated EIPs (`SimpleElasticIP1/2`).
- EC2 instances live in the *private* subnets.

**Verified fix** — in both public subnets:

```yaml
MapPublicIpOnLaunch: false
```

---

## Category B — intentional design, temporarily accepted (2)

Both in `template-alb.yml`. Decision recorded 2026-12-28: **temporary lab acceptance** — both checks are in `.trivyignore` with a REMOVE-WHEN-TLS-LANDS note, and the proper fix is planned for the near future. The gate passes; these entries are debt to clean up, not decisions to revisit.

| Check | Severity | Why it fires | What a real fix looks like |
|---|---|---|---|
| AWS-0053 | HIGH | ALB `Scheme: internet-facing` | This **is** the design — a public LAMP site. An internal ALB would disconnect it from the internet. There is nothing to change short of re-architecting behind CloudFront again. |
| AWS-0054 | CRITICAL | Listener on `Port: 80 / Protocol: HTTP` — no TLS | TLS termination was CloudFront's job; the CloudFront template is restored but stays outside the CI deploy order, so the ALB still serves plain HTTP. Fixing properly needs: ACM certificate (requires a domain), a `Protocol: HTTPS / Port: 443` listener with `Certificates`, and opening 443 (CloudFront managed prefix list or 0.0.0.0/0) in the ALB security group. |

**Planned follow-up (the only open item):**

1. **Proper fix** — ACM cert + HTTPS listener + SG rule (above).
2. When it lands, **delete the `AVD-AWS-0053` / `AVD-AWS-0054` entries from `.trivyignore`** — the gate will then enforce them again.

---

## Category C — CloudFront template: removed, then restored (3)

The original `template-cfn.yml` produced AWS-0011 (no WAF, HIGH), AWS-0012 (`allow-all` viewer protocol, CRITICAL) and AWS-0013 (minimum TLS version, HIGH), and was **deleted** on 2026-12-28. On **2026-12-30 it was restored** — still outside the CI deploy order — and its findings were resolved as follows:

| Check | Outcome after restoration |
|---|---|
| AWS-0012 (`allow-all` viewer protocol, CRITICAL) | **Fixed** — `ViewerProtocolPolicy: redirect-to-https` clears the check |
| AWS-0011 (no WAF, HIGH) | **Accepted** in `.trivyignore` — AWS WAF is metered and CLOUDFRONT-scoped web ACLs must live in us-east-1 |
| AWS-0013 (minimum TLS version, HIGH) | **Accepted, inline suppression** directly above `MyCloudFrontDistribution` — the default `*.cloudfront.net` certificate pins the viewer policy to TLSv1 regardless of `MinimumProtocolVersion`; a real fix needs a custom domain + ACM certificate (us-east-1) |

---

## Decision log

| Date | Decision |
|---|---|
| 2026-12-28 | Gate set to fail on HIGH/CRITICAL (`exit-code: 1`, `severity: HIGH,CRITICAL`) |
| 2026-12-28 | CloudFront template deleted (architecture intentionally disabled) |
| 2026-12-28 | ALB internet-facing + HTTP: no ignore entries, gate keeps failing until TLS is added |
| 2026-12-28 | Category A fixes documented here, **not yet applied** to `cfn-templates/` |
| 2026-12-28 | Category A applied: A1, A3, A4, A5 + A2 option 1 (SSE-S3). Local scan verified: findings drop 11 → 3 |
| 2026-12-28 | AWS-0132 accepted (lab artifacts bucket, SSE-S3 sufficient); `.trivyignore` added and wired into the workflow via the `trivyignores` input |
| 2026-12-28 | Category B temporarily accepted in `.trivyignore` (lab); TLS fix planned for the near future — entries flagged for removal when it lands. Scan verified: 0 findings, gate passes |
| 2026-12-30 | Line endings normalized to LF (`.gitattributes` added); the committed CRLF had broken `empty_s3bucket.sh` on the runner |
| 2026-12-30 | `template-cfn.yml` restored (un-deleted); AWS-0012 fixed with `redirect-to-https`; the stack stays out of the CI deploy order |
| 2026-12-30 | AWS-0011 accepted in `.trivyignore` (WAF metered, CLOUDFRONT-scoped ACLs must live in us-east-1); AWS-0013 suppressed inline in the template (default certificate pins TLSv1) |
| 2026-12-30 | `empty_s3bucket.sh` rewritten to batch deletes (1000/call API limit); scan re-verified with Trivy 0.77.0: 0 findings, exit 0 |

## Gate status: passing (2026-12-30)

All category A fixes are applied to `cfn-templates/`. Accepted findings: four in `.trivyignore` (AWS-0132 permanent; AWS-0053/0054 temporary until ALB TLS lands; AWS-0011 CloudFront/WAF, lab-only) plus one inline suppression in `template-cfn.yml` (AWS-0013, default certificate pins TLSv1). The local scan (Trivy 0.77.0) reports **0 findings** and exits `0` — the deploy pipeline is unblocked end to end. CI runs Trivy v0.70.0 via `trivy-action`; both suppression mechanisms are supported at that version, but watch the first run after the restoration.

**Only open follow-up — ALB TLS** (removes the AWS-0053/0054 debt):

- ACM certificate (requires a domain for DNS validation)
- `Protocol: HTTPS / Port: 443` listener with `Certificates`
- Port 443 opened in the ALB security group
- Delete the two temporary entries from `.trivyignore` when done
