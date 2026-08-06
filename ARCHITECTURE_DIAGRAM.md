# Architecture Diagram

```mermaid
flowchart TB
    subgraph Clients[Clients]
        V[Vehicle devices]
        D[Driver mobile app]
    end

    subgraph GitHub[GitHub]
        R[Repository]
        W[GitHub Actions workflow]
    end

    subgraph Azure[Azure]
        subgraph Edge[Public ingress]
            CA[Container Apps Environment]
        end

        subgraph Apps[Application tier]
            APP[Container App: fleet-ping service]
        end

        subgraph Data[Data tier]
            PG[Azure Database for PostgreSQL]
        end

        KV[Azure Key Vault]
        ACR[Azure Container Registry]
        MON[Azure Monitor]
    end

    V -->|HTTP /api/fleet/ping| CA
    D -->|HTTP /api/auth/login| CA
    CA --> APP
    APP --> PG
    APP --> KV
    APP --> MON
    W --> ACR
    W --> CA
    R --> W
```
