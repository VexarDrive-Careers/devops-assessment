# Infrastructure as Code - Fleet Ping Service (Azure)

Single root module, parameterized per environment via `environments/*.tfvars`.
No live deployment was performed for this assessment (no Azure subscription
available); this was written and reviewed for correctness but not applied.
`terraform validate`/`plan` should be run locally before trusting it in a
real subscription.

## Why one root module, not many nested modules

At this stage (one service, a handful of resources) a module-per-resource
layout adds indirection without adding safety. Everything the service needs
lives in `main.tf`, environments are separated by tfvars + Terraform
workspaces (or separate state files - either works), and the whole stack
reads top to bottom. Revisit this once a second service needs to share
networking/Key Vault/monitoring - that's the point where extracting a
shared module actually pays for itself.

## Why Container Apps, not AKS

The existing CI/CD workflow already targeted `az containerapp update`, and
Container Apps is the right fit for a single stateless HTTP service with
bursty traffic: managed scale-to-zero/autoscaling, no cluster to patch or
size, and it still gives us VNet integration, managed identity, and
Key-Vault-backed secrets. AKS would add real operational surface (node
pools, upgrades, cluster networking, RBAC) that this workload doesn't need
yet. Reconsider AKS if the platform grows into many services needing
fine-grained scheduling, sidecars, or custom controllers.

## One-time bootstrap (do this before first `terraform init`)

Terraform state is stored in Azure Blob Storage, not locally, so CI/CD can
apply from a stateless runner. Create that storage account once, by hand or
via a tiny separate bootstrap stack (deliberately not managed by this same
Terraform config, to avoid a chicken-and-egg dependency):

```bash
az group create -n vexar-tfstate-rg -l centralindia
az storage account create -n vexartfstate<unique> -g vexar-tfstate-rg -l centralindia --sku Standard_LRS
az storage container create -n tfstate --account-name vexartfstate<unique>
```

## Usage

```bash
cd infra/terraform

terraform init \
  -backend-config="resource_group_name=vexar-tfstate-rg" \
  -backend-config="storage_account_name=vexartfstate<unique>" \
  -backend-config="container_name=tfstate" \
  -backend-config="key=fleet-ping-dev.tfstate"

terraform plan \
  -var-file=environments/dev.tfvars \
  -var="container_image=vexarfleetdevacr.azurecr.io/vexar-fleet-ping:sha-<commit>"

terraform apply \
  -var-file=environments/dev.tfvars \
  -var="container_image=vexarfleetdevacr.azurecr.io/vexar-fleet-ping:sha-<commit>"
```

Repeat with `environments/prod.tfvars` and a different `-backend-config key=`
for a fully separate prod state file/resource group.

## Environment separation

Dev and prod are separate resource groups, separate Postgres servers,
separate Container Apps - never shared. `environments/dev.tfvars` and
`environments/prod.tfvars` differ on replica counts, Postgres SKU/HA,
backup retention, and geo-redundancy, matching cost to what each
environment actually needs (see root variable descriptions for the
reasoning behind each default).

## What's intentionally not here

- **A second region / multi-region failover** - not justified at current
  scale; noted as a future step in `docs/TECHNICAL_REPORT.md`.
- **Azure Front Door / WAF** - the Container Apps ingress already
  terminates TLS and the app has helmet + rate limiting; add a WAF once
  there's a real abuse pattern to defend against, not preemptively.
- **Private Key Vault networking (Private Endpoint)** - access is
  restricted via access policies scoped to the two identities that need it
  (CI/CD's SP and the app's managed identity); a private endpoint is a
  reasonable next step once the VNet design needs to fully block public
  Key Vault access, see `docs/SECURITY.md`.
