# Architecture

```mermaid
flowchart TB
    subgraph Field["Fleet vehicles / drivers"]
        V["Vehicle devices\n(location pings)"]
        D["Driver mobile app\n(login)"]
    end

    subgraph GH["GitHub"]
        REPO["Repo: main branch"]
        CICD["GitHub Actions\nTest -> Build -> Scan ->\nContainerize -> Deploy -> Verify"]
    end

    subgraph Azure["Azure Subscription"]
        subgraph Public["Public ingress"]
            CAE_ING["Container Apps Environment\ningress (TLS terminated)"]
        end

        subgraph VNet["VNet 10.20.0.0/16"]
            subgraph AppsSubnet["snet-apps (delegated)"]
                CAPP["Container App: fleet-ping\nmin/max replicas, HTTP autoscale\nliveness /health, readiness /ready"]
            end
            subgraph DbSubnet["snet-db (delegated)"]
                PG[("Azure DB for PostgreSQL\nFlexible Server - private access only")]
            end
        end

        MI["User-Assigned Managed Identity"]
        KV[("Azure Key Vault\ndb-password, jwt-secret")]
        ACR["Azure Container Registry"]
        LAW["Log Analytics Workspace"]
        AI["Application Insights"]
        MON["Azure Monitor Alerts\n5xx rate / PG CPU / PG storage / max replicas"]
        AG["Action Group -> email on-call"]
    end

    V -->|HTTPS POST /api/fleet/ping| CAE_ING
    D -->|HTTPS POST /api/auth/login| CAE_ING
    CAE_ING --> CAPP
    CAPP -->|private, VNet-internal| PG
    CAPP -. pulls secrets via .-> MI
    MI -. Get/List .-> KV
    MI -. AcrPull .-> ACR
    CAPP --> LAW
    CAPP --> AI
    PG --> MON
    CAPP --> MON
    MON --> AG

    REPO --> CICD
    CICD -->|push image, tag=sha| ACR
    CICD -->|terraform apply, OIDC login\nno stored client secret| Azure
    CICD -->|curl /health /ready| CAE_ING
```

## Component notes

- **Ingress is public, everything behind it is private.** The Container
  Apps Environment terminates TLS and is the only component fleet devices
  and driver apps ever talk to directly. Postgres has no public endpoint at
  all - it's reachable only from inside the VNet.
- **No component holds a static secret.** The Container App authenticates
  to ACR and Key Vault via its managed identity; CI/CD authenticates to
  Azure via OIDC federation, not a stored `AZURE_CLIENT_SECRET`.
- **CI/CD is the only path to production.** Terraform state lives in Azure
  Storage, not on a laptop, so `terraform apply` is only ever run by the
  pipeline against a known, versioned state file.
- A plain PNG/SVG export of this diagram can be generated with the Mermaid
  CLI (`mmdc -i ARCHITECTURE.md -o architecture.png`) if a static image is
  required for the submission form; the source of truth is the diagram
  above so it stays in sync with the infrastructure code.
