# Fintech platform infrastructure

This repository owns shared ECR infrastructure and Kubernetes platform
bootstrap for existing EKS clusters. Application source code is in
[`qzee-dev/fintech-platform`](https://github.com/qzee-dev/fintech-platform);
application Helm values and Argo CD ApplicationSets are in
[`qzee-dev/fintech-enterprise-gitops-manifest`](https://github.com/qzee-dev/fintech-enterprise-gitops-manifest).

## How the system works

```mermaid
flowchart LR
    Source["fintech-platform<br/>build and release"] -->|"immutable image"| ECR["Shared ECR"]
    ECR --> Dev["Dev deploy workflow<br/>verified image digest"]
    Dev --> DevCluster["Existing dev EKS"]

    Source -->|"promotion updates values"| GitOps["Enterprise GitOps manifests"]
    GitOps --> StageCD["Staging Argo CD"]
    GitOps --> ProdCD["Production Argo CD"]
    StageCD --> StageCluster["Existing staging EKS"]
    ProdCD --> ProdCluster["Existing production EKS"]

    DevRoot["Dev Terraform root"] --> DevPlatform["Platform composition<br/>dev inputs"]
    StageRoot["Staging Terraform root"] --> StagePlatform["Platform composition<br/>staging inputs"]
    ProdRoot["Production Terraform root"] --> ProdPlatform["Platform composition<br/>production inputs"]
    DevRoot --> DevState["Dev S3 state"]
    StageRoot --> StageState["Staging S3 state"]
    ProdRoot --> ProdState["Production S3 state"]
    DevPlatform --> DevAddons["Enabled add-ons"]
    DevPlatform --> DevIngress["One selected ingress"]
    StagePlatform --> StageAddons["Enabled add-ons"]
    StagePlatform --> StageIngress["One selected ingress"]
    ProdPlatform --> ProdAddons["Enabled add-ons"]
    ProdPlatform --> ProdIngress["One selected ingress"]
    DevAddons --> DevCluster
    DevIngress --> DevCluster
    StageAddons --> StageCluster
    StageIngress --> StageCluster
    ProdAddons --> ProdCluster
    ProdIngress --> ProdCluster
    PlatformCode["Shared modules/platform source"] -.-> DevPlatform
    PlatformCode -.-> StagePlatform
    PlatformCode -.-> ProdPlatform
```

Each environment root configures only its existing cluster. The roots reuse
Terraform module code, but each owns its own inputs and state. Child modules
do not create separate state files: their resources are tracked by the root
that calls them.

| Environment | Ingress default | Application deployment |
| --- | --- | --- |
| Dev | `f5-nginx` | Manually dispatched workflow deploys a verified image digest to an existing Deployment |
| Staging | `alb` | Staging Argo CD syncs the staging ApplicationSet |
| Production | `envoy` | Production Argo CD syncs the production ApplicationSet after approval |

## Observability and telemetry flow

This repo is the platform layer for the fintech stack. It provides the Kubernetes
and monitoring foundation, while the application repo emits the actual service
telemetry. The expected flow is:

```mermaid
flowchart LR
  App[fintech-platform services] -->|OTLP traces and metrics| OTel[OpenTelemetry Collector]
    OTel -->|traces| Tempo[Tempo]
    OTel -->|metrics| Prom[Prometheus]
  App -->|JSON stdout/stderr| Fluent[Fluent Bit]
  Fluent -->|TLS| ES[Elasticsearch]
    Prom --> Grafana[Grafana]
  Grafana -->|Tempo datasource| Tempo
    ES --> Kibana[Kibana]
  Grafana -->|dashboard queries| Panel[Fintech Platform Overview]
```

The dashboard flow is:

```mermaid
flowchart LR
    Services[Application services] -->|emit metrics| Collector[OpenTelemetry Collector]
    Collector -->|scrapes metrics| Prom[Prometheus]
    Prom -->|queries| Grafana[Grafana dashboards]
    Grafana --> Panels[Service health / transactions / payments / fraud / notifications / DLQ / web]
    Panels --> Ops[Operations and support]
```

The platform repo owns:

- Prometheus scraping and chart-provided alert rules
- Grafana with Prometheus and Tempo datasources
- OpenTelemetry Collector deployment
- Tempo deployment for trace storage
- Elasticsearch, Kibana, and Fluent Bit
- ingress and routing for Grafana, Prometheus, and Kibana

The application repo owns:

- service-level OpenTelemetry initialization
- trace generation for HTTP, DB, cache, and Kafka flows
- OTLP traces and metrics sent to the in-cluster Collector
- structured JSON logs with trace IDs written to stdout/stderr

Application logs do not go through the Collector: Fluent Bit reads container
stdout/stderr and sends JSON records to Elasticsearch. Set
`OTEL_LOGS_EXPORTER=none`; this platform does not export OTLP logs. The
Collector's OTLP endpoints are cluster-internal, and browser telemetry has no
public endpoint configured. See the [observability contract](docs/OBSERVABILITY.md)
and [monitoring runbook](RUNBOOK.md#monitoring-and-observability-operations)
before wiring a new service.

## Service instrumentation contract

The app services are expected to emit:

- HTTP server/client spans
- database spans for PostgreSQL queries
- Kafka producer/consumer spans for transaction, fraud, notification, and DLQ flows
- external API spans for bank transfer simulation and notification providers
- log entries that contain service.name, trace_id, span_id, and request metadata
- Prometheus counters/histograms for request latency, transaction attempts, failures, and queue depth

### Service classes and expected metrics

| Service | Primary telemetry | Notes |
| --- | --- | --- |
| api-gateway | HTTP request duration, downstream call latencies, auth failures | entrypoint for user traffic |
| user-service | auth attempts, DB query latency, profile updates | user lifecycle and login flow |
| wallet-service | wallet operations, balance reads, DB writes | ledger-adjacent monitoring |
| transaction-service | transaction attempts, success/failure, Kafka publish latency | workflow coordinator |
| payment-service | bank-transfer attempts, validation calls, latency | external provider integration |
| fraud-service | fraud checks, alerts, Kafka event handling | asynchronous decisioning |
| notification-service | email/SMS delivery attempts, Kafka processing time | event-driven notifications |
| ledger-service | ledger write latency, balance-sync calls | accounting and settlement |
| dlq-processor | dead-letter retry counts, processing duration | reliability and recovery |
| nibss-mock | external mock-bank HTTP latency and validations | test bank emulator |
| web | frontend API latency, page rendering, browser failures | end-user experience |

## Ingress and monitoring endpoints

Each environment's tfvars configures its own ingress domain and enabled
features. The routes chart creates Kubernetes routes for the frontend at
`app.<ingress_domain_suffix>` and, when monitoring is enabled, Grafana and
Prometheus at `grafana.<ingress_domain_suffix>` and
`prometheus.<ingress_domain_suffix>`. Dev can set explicit Grafana and
Prometheus hostnames in its tracked tfvars; staging and production derive
them from their ingress suffix.

Terraform creates the routes, not the application DNS records. DNS records
must be created separately to point each hostname at that environment's
ingress load balancer. Route 53 DNS-01 is used for certificate validation and
does not create those application records. See the [runbook](RUNBOOK.md) and
[dev guide](k8s/dev/README.md) for input requirements, TLS, and endpoint
details.

## Observability ownership

Observability is not owned by this Terraform repository. Prometheus, Grafana,
Fluent Bit, Elasticsearch, Kibana, OpenTelemetry Collector, and Jaeger are
deployed through the `fintech-enterprise-gitops-manifest` Argo CD observability
roots. This repository owns cluster infrastructure and ingress only.

See the [Kubernetes platform design](k8s/README.md) and the
[observability operations runbook](RUNBOOK.md#monitoring-and-observability-operations) for infrastructure and
deployment, access, and verification steps.

## Repository map

- [`docs/OBSERVABILITY_DEPLOYMENT_RUNBOOK.md`](docs/OBSERVABILITY_DEPLOYMENT_RUNBOOK.md):
  beginner-friendly staged and production observability deployment procedure.

- [`Ecr-Repo/`](Ecr-Repo/README.md): immutable ECR repositories and the source
  repository's image-publisher role.
- [`k8s/README.md`](k8s/README.md): Kubernetes module design, ingress choices,
  add-on dependencies, and state ownership.
- [`k8s/dev/README.md`](k8s/dev/README.md),
  [`k8s/staging/README.md`](k8s/staging/README.md), and
  [`k8s/production/README.md`](k8s/production/README.md): environment inputs
  and Terraform commands.
- `k8s/dev/terraform/ingress-dns01/`: a separate, optional dev ingress root;
  it is not part of the standard `modules/platform` deployment.
- [`RUNBOOK.md`](RUNBOOK.md): release integration, Terraform operations, and
  safe state/plan procedures.
- [`docs/OBSERVABILITY.md`](docs/OBSERVABILITY.md): platform-level telemetry
  design, PromQL guidance, and service coverage status.
- [`docs/GRAFANA_DASHBOARD_APPROACHES.md`](docs/GRAFANA_DASHBOARD_APPROACHES.md):
  manual versus dashboard-as-code approaches for Grafana and PromQL planning.
- [`docs/GRAFANA_DASHBOARD_RUNBOOK.md`](docs/GRAFANA_DASHBOARD_RUNBOOK.md):
  step-by-step implementation guide for the Fintech Platform Overview dashboard.
- [`docs/FINTECH_PLATFORM_OVERVIEW_DASHBOARD.json`](docs/FINTECH_PLATFORM_OVERVIEW_DASHBOARD.json):
  the ready-to-import Grafana dashboard JSON.
- [`docs/IMPORT_GRAFANA_DASHBOARD.md`](docs/IMPORT_GRAFANA_DASHBOARD.md):
  import instructions for the dashboard JSON.
- [`docs/GO_LIVE_CHECKLIST.md`](docs/GO_LIVE_CHECKLIST.md):
  final validation checklist for getting the monitoring stack and dashboard live.

## State and ownership

Dev, staging, and production use separate S3 backend keys. Always run
Terraform from the intended environment root and do not let multiple roots
manage the same cluster add-on or release. Existing dev local state must be
migrated to the dev S3 key as described in the [runbook](RUNBOOK.md). The
cluster, VPC, and worker nodes are owned by other infrastructure; this
repository bootstraps add-ons and ingress only.

## CI/CD

The [`GitOps Platform CI/CD` workflow](./.github/workflows/cicd.yml) provides:

- pull-request format, Terraform validation, and Checkov security gates;
- OIDC-based AWS authentication with no long-lived credentials;
- environment-specific plan artifacts for approved applies;
- protected GitHub Environment approval for applies, especially production;
- serialized apply operations to prevent state races; and
- scheduled drift plans for dev, staging, and production.

Configure repository or environment variables `AWS_ROLE_TO_ASSUME`,
`AWS_REGION`, `TF_STATE_BUCKET`, and optionally `TF_STATE_REGION`. Production
must use a protected GitHub Environment with required reviewers. GitHub-hosted
runners need network access to private EKS endpoints, or the apply workflow
must run on a self-hosted/private runner. Terraform controls cluster
add-ons and ingress; Argo CD remains the source of truth for applications.




```mermaid
flowchart LR
  subgraph K8S_CI["Kubernetes CI — gitops-ci.yml"]
    direction TB
    K8sPR["Pull request: k8s/**"] --> K8sChecks["Format → Validate Kubernetes roots → Checkov"]
    K8sChecks --> K8sGate{"Required checks, reviews,<br/>and conversations satisfied?"}
    K8sGate -->|No| K8sFix["Resolve issues"]
    K8sFix --> K8sPR
    K8sGate -->|Yes| K8sMerge["Merge to main"]
  end

  subgraph K8S_CD["Kubernetes CD — gitops-cd.yml"]
    direction TB
    K8sMerge --> K8sDevPlan["Plan dev"]
    K8sDispatch["Manual dispatch<br/>choose environment and action"] --> K8sPlan["Plan selected environment"]
    K8sPlan --> K8sApplyChoice{"Apply selected?"}
    K8sApplyChoice -->|No| K8sArtifact["Save short-lived plan"]
    K8sApplyChoice -->|Yes| K8sApproval["Environment approval"]
    K8sApproval --> K8sApply["Apply that exact plan"]
    K8sSchedule["Daily schedule"] --> K8sDrift["Check drift<br/>dev / staging / production"]
  end

  subgraph ECR_CI["ECR CI — ecr-ci.yml"]
    direction TB
    EcrPR["Pull request: Ecr-Repo/**"] --> EcrChecks["Format → Validate ECR → Checkov"]
    EcrChecks --> EcrGate{"Required checks, reviews,<br/>and conversations satisfied?"}
    EcrGate -->|No| EcrFix["Resolve issues"]
    EcrFix --> EcrPR
    EcrGate -->|Yes| EcrMerge["Merge to main"]
  end

  subgraph ECR_CD["ECR CD — ecr-cd.yml"]
    direction TB
    EcrMerge --> EcrPushPlan["Plan ECR changes"]
    EcrDispatch["Manual dispatch<br/>choose plan or apply"] --> EcrPlan["Plan ECR changes"]
    EcrPlan --> EcrApplyChoice{"Apply selected?"}
    EcrApplyChoice -->|No| EcrArtifact["Save short-lived plan"]
    EcrApplyChoice -->|Yes| EcrApproval["ECR environment approval"]
    EcrApproval --> EcrApply["Apply that exact plan"]
  end
```




```mermaid

flowchart TB
  Repo["GitHub repository"]

  subgraph CI["Continuous Integration"]
    direction LR
    K8sCI["Kubernetes CI<br/>Format · Validate · Checkov"]
    EcrCI["ECR CI<br/>Format · Validate · Checkov"]
  end

  Repo --> K8sCI
  Repo --> EcrCI

  subgraph CD["Continuous Delivery"]
    direction LR

    subgraph K8sCD["Kubernetes CD"]
      K8sMerge["Merge k8s changes to main"] --> K8sPlan["Plan dev"]
      K8sDispatch["Manual run<br/>Select environment and action"] --> K8sSelectedPlan["Plan selected environment"]
      K8sSelectedPlan --> K8sChoice{"Apply?"}
      K8sChoice -->|No| K8sArtifact["Save short-lived plan"]
      K8sChoice -->|Yes| K8sApproval["Environment approval"]
      K8sApproval --> K8sApply["Apply reviewed plan"]
      K8sSchedule["Daily schedule"] --> K8sDrift["Check drift"]
    end

    subgraph EcrCD["ECR CD"]
      EcrMerge["Merge ECR changes to main"] --> EcrPlan["Plan ECR changes"]
      EcrDispatch["Manual run<br/>Plan or apply"] --> EcrManualPlan["Plan ECR changes"]
      EcrManualPlan --> EcrChoice{"Apply?"}
      EcrChoice -->|No| EcrArtifact["Save short-lived plan"]
      EcrChoice -->|Yes| EcrApproval["ECR environment approval"]
      EcrApproval --> EcrApply["Apply reviewed plan"]
    end
  end

  Repo --> K8sMerge
  Repo --> EcrMerge

  subgraph AWS["AWS — separately managed accounts or environments"]
    subgraph EcrAccount["ECR account"]
      EcrInfra["ECR Terraform resources"]
      EcrState["ECR Terraform state"]
    end

    subgraph K8sAccount["Kubernetes account"]
      Dev["Dev Kubernetes infrastructure"]
      Staging["Staging Kubernetes infrastructure"]
      Production["Production Kubernetes infrastructure"]
      K8sState["Kubernetes Terraform state"]
    end
  end

  EcrApply --> EcrInfra
  EcrPlan -.-> EcrState
  EcrApply -.-> EcrState

  K8sPlan --> Dev
  K8sApply --> Dev
  K8sDrift --> Dev
  K8sDrift --> Staging
  K8sDrift --> Production
  K8sPlan -.-> K8sState
  K8sApply -.-> K8sState
  K8sDrift -.-> K8sState

```










  
