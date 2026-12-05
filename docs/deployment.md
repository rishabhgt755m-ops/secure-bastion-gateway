# Deployment and teardown

This is an archived infrastructure lab. Rebuilding it provisions AWS resources with ongoing costs. Review the final Terraform configuration and its startup scripts before treating the repository as reproducible.

## Prerequisites and account boundaries

- Terraform and the AWS CLI configured with an appropriately scoped AWS identity.
- A separate S3 backend with permissions and locking configured for the new account. The original lab backend must not be reused casually because it is shared.
- An SSH key pair stored outside Git and a public key path matching the Terraform configuration.
- An administrator IPv4 CIDR supplied locally, not committed as a machine-specific value.
- Knowledge of the running costs of EC2, public IPv4 addresses, storage, monitoring and audit storage.

## Backend configuration

The published Terraform root module does not embed the original S3 state-bucket name. Supply your own backend configuration using `terraform init -backend-config=backend.hcl`, where the untracked `backend.hcl` contains your S3 bucket, key, Region, encryption and locking settings. Never reuse the original lab backend without authorization.

## Review before deployment

Inspect configuration files, variable defaults, Linux startup scripts, AWS IAM permissions and regional AMI availability. Then run `terraform fmt -check`, `terraform validate` and `terraform plan`. Confirm the account, region, security-group sources, saved-plan resource count and expected monthly exposure **before** any apply. This repository documents the tested environment; it does not guarantee one-command deployment on every account or OS image.

The original experiment used a single NAT instance and a single bastion ASG member; neither provides end-to-end high availability. WireGuard client configuration and private keys are intentionally not distributed with the source.

## Verification exercises

Check the target's lack of public IPv4, private SSH ingress sources, and the actual private HTTPS path. During a planned NAT interruption, measure outbound success and confirm SSH remains available. Confirm CloudWatch alarm transitions, SNS delivery and audit record delivery rather than assuming resource creation proves those behaviours.

## Teardown

Preserve test outputs **outside Git**. Generate a destroy plan, examine each planned resource address, and apply only after checking that the shared backend and unrelated resources are excluded. Verify instance termination, public IPv4 releases and regional service remnants. AWS billing can report previously accrued costs after destruction.

Do **not** run Terraform destroy inside a shared backend bootstrap directory. The original lab used a retained backend that may hold state for unrelated work.
