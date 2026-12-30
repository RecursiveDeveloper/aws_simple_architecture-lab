## 🚀 About Me

I'm a junior DevOps engineer with some expertise in BackEnd development using Java and Node.js; scripting skills with Python, Bash and JavaScript; besides CI/CD and cloud knowledge of AWS and Azure.

<p align="center">
<img src="https://c4.wallpaperflare.com/wallpaper/694/164/1000/digital-art-animals-eagle-bird-of-prey-birds-hd-wallpaper-preview.jpg" alt="Logo" width="400" height="230">
</p>

![linux](https://img.shields.io/badge/Linux-FCC624?style=for-the-badge&logo=linux&logoColor=black)
![python](https://img.shields.io/badge/Python-3774AB?style=for-the-badge&logo=python&logoColor=white)
![javascript](https://img.shields.io/badge/JavaScript-F7DF1E?style=for-the-badge&logo=javascript&logoColor=black)
![nodejs](https://img.shields.io/badge/Node.js-43853D?style=for-the-badge&logo=node.js&logoColor=white)
![mysql](https://img.shields.io/badge/MySQL-005C84?style=for-the-badge&logo=mysql&logoColor=white)
![jenkins](https://img.shields.io/badge/Jenkins-D24939?style=for-the-badge&logo=Jenkins&logoColor=white)
![aws](https://img.shields.io/badge/Amazon_AWS-FF9900?style=for-the-badge&logo=amazonaws&logoColor=white)
![azuredevops](https://img.shields.io/badge/Azure_DevOps-0078D7?style=for-the-badge&logo=azure-devops&logoColor=white)

## 🔗 Portfolio

[![portfolio](https://img.shields.io/badge/GitHub-100000?style=for-the-badge&logo=github&logoColor=white)](https://github.com/RecursiveDeveloper)
[![linkedin](https://img.shields.io/badge/linkedin-0A66C2?style=for-the-badge&logo=linkedin&logoColor=white)](https://www.linkedin.com/in/jhoan-jesus-ortiz-sandoval-a66152198/)

# Simple AWS Architecture (CloudFormation)

This project provisions a highly available AWS architecture with CloudFormation: a VPC with public and private subnets across two Availability Zones (one NAT gateway per AZ), an internet-facing Application Load Balancer, and an Auto Scaling group running a LAMP application (Apache + MariaDB + PHP) in the private subnets. Deployment and teardown are fully automated by GitHub Actions, with a Trivy misconfiguration gate in front of every deploy.

## Project Architecture
![image](https://raw.githubusercontent.com/RecursiveDeveloper/static-media-content/refs/heads/main/HA_Simple-Diagram.png)

## Project Structure

```
aws_simple_architecture-lab/
├── README.md
├── .trivyignore
├── .github/
│   ├── actions/
│   │   ├── load-config/
│   │   │   └── action.yml
│   │   └── setup/
│   │       └── action.yml
│   ├── config/
│   │   └── pipeline.env
│   └── workflows/
│       ├── main.yml
│       ├── deploy.yml
│       └── destroy.yml
├── cfn-templates/
│   ├── template-alb.yml
│   ├── template-asg.yml
│   ├── template-cfn.yml
│   ├── template-iam.yml
│   ├── template-route_table.yml
│   ├── template-s3.yml
│   ├── template-sg.yml
│   ├── template-subnet.yml
│   └── template-vpc.yml
├── docs/
│   └── trivy-findings-report.md
└── scripts/
    ├── config_apache.sh
    ├── config_mariadb.sh
    ├── config_static_files.sh
    ├── deploy_lamp.sh
    ├── empty_s3bucket.sh
    └── install_resources.sh
```

## Features

- **Networking:** VPC (`10.0.0.0/16`) with two public and two private subnets across two AZs, an internet gateway, and one NAT gateway per AZ for outbound availability.
- **Compute:** Auto Scaling group in the private subnets launching Ubuntu 26.04 LTS with IMDSv2 enforced; AMI and instance type are CloudFormation parameters fed from CI configuration.
- **Load balancing:** Internet-facing ALB with an HTTP listener forwarding to a health-checked target group.
- **Artifacts:** S3 bucket (public access blocked, SSE-S3 encrypted) holding the installer scripts that every instance downloads at bootstrap.
- **CI/CD:** `main.yml` dispatches reusable `deploy.yml` / `destroy.yml` workflows; every shared value comes from a single config file (`.github/config/pipeline.env`) loaded by the `load-config` composite action, so reusable workflows need no variable plumbing.
- **IaC security gate:** Trivy scans all CloudFormation templates before deploying and fails on HIGH or CRITICAL misconfigurations, with four explicitly documented exceptions in `.trivyignore`.

## CloudFormation Stacks

Deployed in dependency order (S3 → IAM → VPC → Subnets → Route Tables → Security Groups → ALB → ASG), wired together with cross-stack `Fn::ImportValue` exports:

| Template | Stack | Deploys |
|---|---|---|
| `template-s3.yml` | `S3Stack` | Artifacts bucket: public access block + SSE-S3 encryption |
| `template-iam.yml` | `IamStack` | EC2 instance role (S3 read on the artifacts bucket) + instance profile |
| `template-vpc.yml` | `VpcStack` | VPC, internet gateway, two elastic IPs |
| `template-subnet.yml` | `SubnetStack` | Two public + two private subnets (two AZs), two NAT gateways |
| `template-route_table.yml` | `RouteTableStack` | Public and private route tables with subnet associations |
| `template-sg.yml` | `SgStack` | Security groups for the ALB and the instances |
| `template-alb.yml` | `AlbStack` | Target group, internet-facing ALB, HTTP listener |
| `template-asg.yml` | `AsgStack` | Launch template (Ubuntu 26.04, IMDSv2) + auto scaling group |

> A CloudFront distribution (`CfnStack`) is kept in `cfn-templates/template-cfn.yml` but is not part of the CI deploy order; its accepted Trivy exceptions are listed in [Notes](#notes).

## Instance Bootstrap (LAMP Deployment)

The launch template's UserData downloads the **whole artifacts bucket** to `/opt/<bucket>/`, normalizes line endings with `dos2unix`, and runs `deploy_lamp.sh` from the bucket root — the layout is flat, mirroring `scripts/` in this repo. `empty_s3bucket.sh` is CI-only and is never uploaded.

| Script | Stage | Purpose |
|---|---|---|
| `deploy_lamp.sh` | All | Orchestrator: Init → Build → Deploy |
| `install_resources.sh` | Init | Installs git, Apache, MariaDB and PHP via apt |
| `config_apache.sh` | Init | Sets the document root and PHP index priority (invoked from `install_resources.sh`) |
| `config_static_files.sh` | Build | Clones [`roxsross/bootcamp-devops-2023`](https://github.com/roxsross/bootcamp-devops-2023) and copies the `devopstravel` PHP app to `/var/www/html` |
| `config_mariadb.sh` | Build | Provisions the `devopstravel` database, imports its SQL script and patches `config.php` credentials |
| `empty_s3bucket.sh` | CI only | Purges object versions and delete markers so the bucket stack can be deleted |

## Prerequisites

### 1. GitHub Actions Secrets

The workflows authenticate with **static AWS access keys** (the pipeline was migrated from an Azure DevOps service connection):

| Secret | Description |
|---|---|
| `AWS_ACCESS_KEY_ID` | Access key ID of an AWS IAM user |
| `AWS_SECRET_ACCESS_KEY` | Secret access key for that user |

Required AWS permissions: CloudFormation, EC2 (VPC, subnets, EIPs, NAT), IAM, S3, ElasticLoadBalancing, Auto Scaling.

### 2. Artifacts Bucket Name

S3 bucket names are globally unique. Set `S3BUCKETNAME` in [`.github/config/pipeline.env`](.github/config/pipeline.env) to a bucket you own — the current value (`simpleawsarchitecture-artifacts-20261228.1`) works if it already exists in your account from earlier runs of this lab; otherwise change it before your first deploy.

### 3. Region (optional)

By default the workflows use `us-east-1` from `pipeline.env`. You can set an `aws_region` repository variable to override it — but note the AMI is pinned for `us-east-1`: if you change the region, update `AMIID` in `pipeline.env` to an Ubuntu AMI that exists there.

## Usage

### GitHub Actions Deployment

Trigger the workflow manually from the **Actions** tab using `workflow_dispatch` and select either `deploy` or `destroy` as the action. A concurrency group (`cfn-<repository>`) serializes runs so two pipelines never mutate the same stacks in parallel.

The workflow is defined in [`.github/workflows/main.yml`](.github/workflows/main.yml) and delegates to:

- [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml) — runs the **Trivy gate** first: every CloudFormation template is scanned for misconfigurations and the deploy **fails on HIGH or CRITICAL findings**. Four exceptions are documented in [`.trivyignore`](.trivyignore) (see [Notes](#notes)). The SARIF report lands in the repository **Security** tab and in the run **Artifacts** for review. On success it deploys the eight stacks in dependency order and uploads the installer scripts to the artifacts bucket.
- [`.github/workflows/destroy.yml`](.github/workflows/destroy.yml) — deletes the stacks in reverse creation order and empties the artifacts bucket first (AWS refuses to delete non-empty buckets).

### Accessing the Application

Once deployed, get the ALB DNS name and open it in a browser:

```sh
aws cloudformation describe-stacks --stack-name AlbStack --region us-east-1 \
  --query 'Stacks[0].Outputs[?OutputKey==`DnsName`].OutputValue' --output text
```

The `devopstravel` application is served at `http://<alb-dns-name>` (plain HTTP — TLS is on the roadmap, see [Notes](#notes)).

### Local Deployment

The GitHub Actions pipeline is the intended path; for manual deploys use the same CLI calls `deploy.yml` uses, in the same order. Example for the first stack:

```sh
aws cloudformation deploy \
  --stack-name S3Stack \
  --template-file cfn-templates/template-s3.yml \
  --parameter-overrides "S3BucketName=<your-bucket>" \
  --no-fail-on-empty-changeset
```

The full ordered sequence — including installer uploads and every stack's parameter overrides — lives in [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml).

### Local Security Scan (Trivy)

Run the same misconfiguration gate the CI pipeline enforces, before pushing. From the **repository root** — Trivy resolves [`.trivyignore`](.trivyignore) from the current working directory:

```sh
trivy config --severity HIGH,CRITICAL --exit-code 1 cfn-templates/
```

- `config` — IaC misconfiguration scan of `cfn-templates/`, mirroring the Trivy step in [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml).
- `--severity HIGH,CRITICAL` — only HIGH and CRITICAL findings are reported.
- `--exit-code 1` — exit with status `1` when a finding is reported, so the command can gate local hooks the same way it gates CI.

Accepted findings are filtered by [`.trivyignore`](.trivyignore) and by the inline `# trivy:ignore:AVD-AWS-0013` comment in `template-cfn.yml`; with the current exception list the scan exits `0`.

Trivy install (also available via `apt`, `brew`, `choco` — see the [installation guide](https://trivy.dev/latest/getting-started/installation/)):

```sh
curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin
```

CI pins Trivy `v0.70.0` through `aquasecurity/trivy-action@v0.36.0`; a newer local Trivy can enable additional checks.

## Destroying the Lab

Dispatch the `destroy` action from the **Actions** tab. The workflow deletes the stacks in reverse creation order and empties the artifacts bucket (object versions *and* delete markers) before removing it. There is no external state to clean up — no backend bucket, no bootstrap stack — so the lab can be redeployed at any time with a fresh `deploy` dispatch. The bucket name becomes available again once its stack is gone.

## Requirements

### Tooling

| Tool | Version |
|---|---|
| AWS CLI | >= v2 (preinstalled on `ubuntu-latest`; auto-installed by the `setup` action if missing) |
| Trivy | v0.70.0, bundled in `aquasecurity/trivy-action@v0.36.0` |

### Actions Pinning

| Action | Version | Used in |
|---|---|---|
| `actions/checkout` | `@v7` | deploy.yml, destroy.yml |
| `aws-actions/configure-aws-credentials` | `@v6` | .github/actions/setup |
| `aquasecurity/trivy-action` | `@v0.36.0` | deploy.yml |
| `github/codeql-action/upload-sarif` | `@v4` | deploy.yml |
| `actions/upload-artifact` | `@v7` | deploy.yml |

AWS account permissions required: CloudFormation, EC2, IAM, S3, ElasticLoadBalancing, Auto Scaling.

## Customization

All pipeline values live in [`.github/config/pipeline.env`](.github/config/pipeline.env):

| Variable | Purpose | Default |
|---|---|---|
| `AWS_REGION` | Fallback region when no `aws_region` repo variable is set | `us-east-1` |
| `*STACKNAME` | The eight CloudFormation stack names | `VpcStack`, `SgStack`, … |
| `S3BUCKETNAME` | Artifacts bucket (must be globally unique) | `simpleawsarchitecture-artifacts-20261228.1` |
| `AMIID` | ASG image (Ubuntu, region-locked) | `ami-0864a011ed449f3f0` (26.04 LTS, 2026-12-18) |
| `INSTANCETYPE` | ASG instance type | `t3.medium` |
| `IACTEMPLATESPATH` | CloudFormation templates directory | `cfn-templates` |

The ASG also accepts `AmiId` and `InstanceType` directly as CloudFormation parameters with template defaults, so the stack deploys standalone.

### Forking or Reusing the Lab

A fork needs only its own AWS identity — there is no Terraform state, backend bucket, or one-time bootstrap:

1. Set `S3BUCKETNAME` in `pipeline.env` to a globally unique bucket name you own.
2. Configure the `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` secrets in the fork.
3. Optionally set the `aws_region` repository variable (and a matching Ubuntu `AMIID` if you leave `us-east-1`).
4. Dispatch the workflow from the fork's default branch.

## Notes

- This pipeline was **migrated from Azure DevOps** (`azure-pipeline.yml` heritage); Checkov was replaced by Trivy, and the Azure `ManualValidation` stage was dropped in favor of the Trivy hard gate.
- **CloudFront is not deployed by the CI pipeline** and the ALB serves plain HTTP. TLS termination (ACM certificate + HTTPS listener) is planned for the near future; until then `AVD-AWS-0053`/`AVD-AWS-0054` are temporary exceptions in [`.trivyignore`](.trivyignore). `AVD-AWS-0132` is a permanent-for-lab exception (SSE-S3 instead of a customer-managed KMS key). Full history: [`docs/trivy-findings-report.md`](docs/trivy-findings-report.md).
- `template-cfn.yml` (CloudFront distribution, scanned by the gate but not deployed) carries two accepted exceptions: `AVD-AWS-0011` (no WAF — a metered service, and CLOUDFRONT-scoped web ACLs must live in us-east-1) in [`.trivyignore`](.trivyignore), and `AVD-AWS-0013` (default `*.cloudfront.net` certificate pins the security policy to TLSv1; fixing requires a custom domain + ACM certificate in us-east-1) suppressed inline in the template.
- The ASG runs with `min = desired = max = 1` to keep lab costs low; the subnets and ALB already span two AZs, so scaling out is a parameter change.
- Two NAT gateways (one per AZ) are provisioned for availability; a cost-minimized variant would drop to one.
- The AMI is pinned in `pipeline.env` and Ubuntu rotates builds periodically — refresh it from the [Ubuntu AMI locator](https://cloud-images.ubuntu.com/locator/ec2/) when it becomes stale. It is region-locked to `us-east-1`.
- MariaDB uses hardcoded demo credentials in `scripts/config_mariadb.sh` — lab use only.
- The instance bootstrap clones a third-party repository ([`roxsross/bootcamp-devops-2023`](https://github.com/roxsross/bootcamp-devops-2023), branch `clase2-linux-bash`) for the `devopstravel` PHP application.
- Security hardening applied during the migration: IMDSv2 required, S3 public access block + SSE-S3, ALB invalid-header dropping, no auto-assigned public IPs in subnets.

## Authors

- [@RecursiveDeveloper](https://github.com/RecursiveDeveloper)

## License

[MIT](https://choosealicense.com/licenses/mit/)
