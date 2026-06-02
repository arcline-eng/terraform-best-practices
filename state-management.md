# State Management

Terraform state is the cornerstone of any infrastructure deployment. Poor state management leads to drift, conflicts, and outages. This section covers the practices that production teams should follow.

## Remote State

Never store state locally. Use a remote backend that supports locking, encryption, and versioning.

### AWS (S3 + DynamoDB)

```hcl
terraform {
  backend "s3" {
    bucket         = "my-company-terraform-state"
    key            = "environments/production/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "terraform-lock"
  }
}
```

Key settings:
- **`encrypt = true`** — state files contain sensitive data (passwords, keys). Always encrypt at rest.
- **`dynamodb_table`** — prevents concurrent applies from corrupting state. Every backend config must reference a lock table.
- **Bucket versioning** — enable S3 versioning so you can recover from accidental state corruption.

### GCP (GCS)

```hcl
terraform {
  backend "gcs" {
    bucket = "my-company-terraform-state"
    prefix = "environments/production"
  }
}
```

GCS provides built-in locking and object versioning.

### Azure (Storage Account)

```hcl
terraform {
  backend "azurerm" {
    resource_group_name  = "terraform-state-rg"
    storage_account_name = "tfstateaccount"
    container_name       = "tfstate"
    key                  = "production.terraform.tfstate"
  }
}
```

## State Locking

State locking prevents two people (or two CI pipelines) from running `terraform apply` at the same time. Without locking, concurrent writes can corrupt the state file.

- **S3 backend**: Requires a DynamoDB table with `LockID` as the partition key.
- **GCS backend**: Locking is built-in.
- **Azure backend**: Locking is built-in via blob leases.
- **Terraform Cloud / HCP Terraform**: Locking is automatic.

Never use `-lock=false` in production. If you encounter a stale lock, investigate before force-unlocking with `terraform force-unlock <LOCK_ID>`.

## State Isolation Per Environment

Each environment (dev, staging, production) must have its own state file. Sharing state across environments means a bad apply in dev can destroy production resources.

### Directory-based isolation (recommended for small teams)

```
environments/
  dev/
    main.tf
    backend.tf    # key = "dev/terraform.tfstate"
  staging/
    main.tf
    backend.tf    # key = "staging/terraform.tfstate"
  production/
    main.tf
    backend.tf    # key = "production/terraform.tfstate"
```

### Workspace-based isolation (use with care)

Terraform workspaces share the same configuration but maintain separate state files. This works well for identical environments but can be risky when environments diverge significantly.

```bash
terraform workspace new staging
terraform workspace select staging
terraform apply
```

Prefer directory-based isolation when environments have different configurations or different provider accounts.

### Terragrunt-based isolation (recommended for large teams)

Terragrunt automatically manages state keys based on directory structure:

```hcl
remote_state {
  backend = "s3"
  config = {
    bucket         = "my-company-terraform-state"
    key            = "${path_relative_to_include()}/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "terraform-lock"
  }
}
```

This guarantees every module instance gets a unique state file without manual key management.

## Cross-State References

Use `terraform_remote_state` data sources or output-based references to read values from other state files. Never hardcode values that come from another stack.

```hcl
data "terraform_remote_state" "vpc" {
  backend = "s3"
  config = {
    bucket = "my-company-terraform-state"
    key    = "environments/production/vpc/terraform.tfstate"
    region = "us-east-1"
  }
}

resource "aws_instance" "app" {
  subnet_id = data.terraform_remote_state.vpc.outputs.private_subnet_ids[0]
}
```

For Terragrunt users, prefer `dependency` blocks over raw `terraform_remote_state`:

```hcl
dependency "vpc" {
  config_path = "../vpc"
}

inputs = {
  subnet_id = dependency.vpc.outputs.private_subnet_ids[0]
}
```

## State File Security

- Restrict S3/GCS/Azure Storage access with IAM policies. Only CI pipelines and authorized operators should read or write state.
- Enable access logging on the state bucket.
- Never commit `.tfstate` files to version control. Add `*.tfstate` and `*.tfstate.backup` to `.gitignore`.
- Audit state access using CloudTrail (AWS), Audit Logs (GCP), or Activity Log (Azure).

## Disaster Recovery

- Enable bucket versioning to recover from accidental state deletion or corruption.
- Periodically back up state files to a separate account or region.
- Document the `terraform force-unlock` procedure for your team, including how to verify the lock is genuinely stale.
- Test state recovery by restoring a previous version and running `terraform plan` to verify no drift.
