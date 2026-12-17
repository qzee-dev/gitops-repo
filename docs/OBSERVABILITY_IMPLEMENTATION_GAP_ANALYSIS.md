# Observability Implementation Gap Analysis

Audit date: 2026-12-16

## Post-Audit Implementation Update

This gap analysis predates the current observability hardening and its original
inventory is stale. The repositories now include environment-specific Argo CD
applications for External Secrets Operator, scalable S3-backed Loki,
Alertmanager webhook delivery, ECK PodDisruptionBudgets and topology placement,
Elasticsearch snapshots/ILM setup, and Terraform-managed S3 buckets, an Amazon
Managed Prometheus workspace and EKS Pod Identity roles.

**Staging and production remain blocked from acceptance until runtime evidence
exists.** This workspace has no Terraform, AWS CLI, kubeconfig, or active cluster
context. No AWS resources or workloads were deployed. Bucket names, Secrets
Manager values, cluster permissions, private Kibana routing/TLS, component
health, alert delivery, end-to-end traces, S3 snapshots, and restore behavior
must still be verified. See the updated
[observability deployment runbook](./OBSERVABILITY_DEPLOYMENT_RUNBOOK.md) for
prerequisites and acceptance checks.

## 1. Executive Summary

No staging or production environment can currently be declared production-ready based on evidence.

**Staging:** BLOCKED — INSUFFICIENT VERIFICATION EVIDENCE

**Production:** BLOCKED — INSUFFICIENT VERIFICATION EVIDENCE

Both environments have partial repository implementation:
- Separate Terraform roots and intended cluster names exist.
- Monitoring, OTel Collector, Grafana, Tempo, Alertmanager, Argo CD, and EFK modules exist.
- Application services contain OTel SDK setup and structured JSON logging.
- Application Helm chart and environment values exist.
- One Grafana dashboard JSON exists.

Missing or unverified:
- Loki.
- Alloy.
- OTel environment wiring.
- Correct application metrics port in Kubernetes.
- Business metrics.
- Recording rules.
- Alert rules and notification receivers.
- SLO definitions.
- Grafana provisioning.
- Runtime deployment evidence.
- Private access verification.
- Backup/recovery proof.

## 2. Repository Ownership Assessment

| Repository | Ownership status | Finding |
|---|---|---|
| `eks-production-platform` | Correct foundation ownership | Owns separate staging/production VPC/EKS/node-group definitions |
| `gitops-repo` | Mixed ownership | Bootstrap modules include observability and EFK, but monitoring should remain independently deployable through Argo CD |
| `fintech-enterprise-gitops-manifest` | Incomplete observability ownership | Owns application values but has no observability ApplicationSet, dashboards, Loki, Alloy, alert rules, or SLO resources |
| `fintech-platform` | Partial instrumentation ownership | SDK/logging source exists, but telemetry environment values and business metrics are absent |

## 3. Existing Implementation Inventory

### Foundation

| Item | Evidence | Status |
|---|---|---|
| Separate staging Terraform root | `eks-production-platform/terraform/environments/staging/` | PARTIALLY IMPLEMENTED |
| Separate production Terraform root | `eks-production-platform/terraform/environments/production/` | PARTIALLY IMPLEMENTED |
| Private EKS API configuration | `eks-production-platform/terraform/modules/eks/main.tf` | PARTIALLY IMPLEMENTED |
| EBS CSI configuration | `eks-production-platform/terraform/modules/addons/pod-identity.tf` | PARTIALLY IMPLEMENTED |
| Staging Argo CD bootstrap | `gitops-repo/k8s/modules/argocd-platform/` | BLOCKED |
| Production Argo CD bootstrap | `gitops-repo/k8s/modules/argocd-platform/` | BLOCKED |

### Monitoring

| Item | Evidence | Status |
|---|---|---|
| kube-prometheus-stack | `gitops-repo/k8s/modules/addons/monitoring/main.tf` | PARTIALLY IMPLEMENTED |
| Grafana | Helm values in monitoring module | PARTIALLY IMPLEMENTED |
| Tempo | Helm values in monitoring module | PARTIALLY IMPLEMENTED |
| OTel Collector | Collector alternate configuration | PARTIALLY IMPLEMENTED |
| Alertmanager | Chart enabled | PARTIALLY IMPLEMENTED |
| Recording rules | No repository resource | NOT IMPLEMENTED |
| Alert rules | No repository resource | NOT IMPLEMENTED |

### Logging

| Item | Evidence | Status |
|---|---|---|
| Fluent Bit | `gitops-repo/k8s/modules/addons/logging/main.tf` | PARTIALLY IMPLEMENTED |
| Elasticsearch | ECK Helm module/chart | PARTIALLY IMPLEMENTED / DISABLED |
| Kibana | ECK chart | PARTIALLY IMPLEMENTED / DISABLED |
| Loki | No repository resource | NOT IMPLEMENTED |
| Alloy | No repository resource | NOT IMPLEMENTED |

### Application

| Item | Evidence | Status |
|---|---|---|
| Node OTel SDK | `fintech-platform/libs/shared-libs/utils/telemetry.js` | PARTIALLY IMPLEMENTED |
| HTTP auto-instrumentation | OpenTelemetry auto-instrumentations package | PARTIALLY IMPLEMENTED |
| Prometheus exporter | Port 9464 in shared telemetry module | PARTIALLY IMPLEMENTED |
| Structured logs | `fintech-platform/libs/shared-libs/utils/logger.js` | PARTIALLY IMPLEMENTED |
| Trace IDs in logs | Logger `trace_id` and `span_id` fields | PARTIALLY IMPLEMENTED |
| Helm telemetry environment | No OTel variables in staging/production values | NOT IMPLEMENTED |
| Metrics endpoint Kubernetes exposure | Wrong port annotations | FAILING |
| Business counters/histograms | No createCounter/createHistogram implementation | NOT IMPLEMENTED |

## 4. Actual Deployment Status

No deployment status can be verified because:
- AWS CLI is not available.
- Terraform CLI is not available.
- No kubeconfig exists.
- `kubectl config get-contexts` returned no contexts.
- `kubectl get nodes -o wide` failed with connection refused to `localhost:8080`.
- `helm list --all-namespaces` failed because no cluster is configured.

Commands are documented in both environment audit reports.

## 5. Configuration Conflicts

### Argo CD Destination Conflict

`fintech-enterprise-gitops-manifest/enterprise-gitops/argocd/applicationset.yaml` contains both staging and production directories but always points to `https://kubernetes.default.svc`.

Impact:
- It cannot prove independent staging/production destinations.
- A staging or production Argo CD installation must consume only the intended environment or use an explicit, verified cluster destination.
- No independent observability ApplicationSet exists.

### OTel Endpoint Conflict

The SDK defaults to `http://otel-collector:4317`.

The platform deploys `opentelemetry-collector.monitoring.svc`.

Impact:
- The application endpoint may resolve incorrectly.
- The server SDK uses GRPC against a URL that may include an unsupported scheme.
- Production/staging values contain no explicit OTel endpoint or protocol.

### Metrics Port Conflict

The SDK starts a Prometheus exporter at 9464.

The Helm chart exposes and annotates `service.targetPort`, such as 3004 for payment-service.

Impact:
- Prometheus may scrape `/metrics` on the application API port.
- Metrics server 9464 is not declared or Service-routed.
- This must be corrected or a separate OTel Collector pipeline must receive metrics.

### Legacy Logging Conflict

The code and platform currently support EFK/Fluent Bit and Elasticsearch. Loki/Alloy is absent.

Impact:
- Deployment and dashboard assumptions conflict with the preferred approved architecture.
- Existing EFK resources are disabled in staging and production examples, but dev remains enabled and legacy documentation remains active.

### Helm and Argo CD Ownership Conflict

Monitoring, Tempo, OTel, EFK, and ingress resources are deployed by Terraform Helm providers.

The target architecture requires these observability workloads to be deployed and maintained independently through Argo CD.

Impact:
- Terraform/Argo ownership overlap can cause drift or duplicate releases.
- Migration must preserve application GitOps behavior and not replace immutable release workflows.

### Dashboard Ownership Conflict

The dashboard JSON is in `gitops-repo/docs/`, not in the GitOps manifest repository or as a provisioned ConfigMap.

Impact:
- It is not automatically deployed to staging or production.
- It may use a datasource UID that differs from the Helm chart's generated datasource.

## 6. Operational Verification

| Category | Staging | Production |
|---|---|---|
| AWS infrastructure | BLOCKED | BLOCKED |
| Kubernetes resources | BLOCKED | BLOCKED |
| Argo CD health | BLOCKED | BLOCKED |
| Prometheus target health | BLOCKED | BLOCKED |
| Grafana query health | BLOCKED | BLOCKED |
| Loki ingestion | NOT IMPLEMENTED | NOT IMPLEMENTED |
| Alloy collection | NOT IMPLEMENTED | NOT IMPLEMENTED |
| OTel ingestion | UNVERIFIED | UNVERIFIED |
| Tempo trace retrieval | UNVERIFIED | UNVERIFIED |
| Alert delivery | NOT IMPLEMENTED | NOT IMPLEMENTED |

## 7. Security Assessment

### Positive

- EKS public endpoint disabled in both Terraform roots.
- Internal ingress defaults.
- Grafana password precondition.
- Argo CD default-deny NetworkPolicy.
- Application runAsNonRoot SecurityContext.
- Application PDB and NetworkPolicy templates.

### Gaps

- IAM role and namespace placeholders remain.
- No runtime verification of security groups or LB schemes.
- Loki/Alloy credentials are absent.
- Alert notification credentials are absent.
- No private DNS evidence.
- No runtime RBAC or secret metadata evidence.
- Grafana authentication is only configured through the Helm chart password, not an approved SSO model.
- Production ACME server is set to the staging Let's Encrypt endpoint by example.

## 8. Persistence and HA Assessment

| Component | Current repository evidence | Assessment |
|---|---|---|
| Prometheus | 20 GiB, 15-day retention | PARTIALLY IMPLEMENTED; no runtime or HA proof |
| Grafana | 10 GiB | PARTIALLY IMPLEMENTED; no runtime or external HA database |
| Tempo | 20 GiB, 24-hour retention | PARTIALLY IMPLEMENTED; local storage is not HA/durable |
| OTel Collector | 2 replicas | PARTIALLY IMPLEMENTED |
| Argo CD | Multiple replicas for server/repo/ApplicationSet | CONFIGURED; runtime unverified |
| Loki | None | NOT IMPLEMENTED |
| Elasticsearch | Configured but disabled | NOT ACTIVE; no snapshots |
| Alertmanager | Chart default | NOT VERIFIED |

## 9. Dashboard and Alerting Assessment

The repository contains a large single dashboard JSON. It is not evidence of:
- Environment provisioning.
- Valid datasource UID.
- Real data.
- Alert rule load.
- SLO compliance.
- Business metric availability.

Missing:
- 12 requested dashboard implementations.
- Recording rules.
- PrometheusRule resources.
- Alertmanager route and receivers.
- Safe alert test procedure.
- SLI/SLO metric definitions.

## 10. Application Instrumentation Assessment

### Existing

- Every backend service imports `src/otel.js`.
- The web application has a browser OTel setup.
- Shared logger adds JSON, service, environment, instance, trace ID, and span ID fields.
- Kafka, PostgreSQL, and HTTP dependencies are present.

### Missing or failing

- Staging/production Helm values do not set OTel variables.
- OTel endpoint is inconsistent.
- Metrics scrape annotations point to application ports.
- No business metric counter/histogram implementation was found.
- Browser OTel endpoint is environment-dependent and does not have a public/verified collector path.
- Runtime log output and trace export are unverified.

## 11. Remediation Files

Priority remediation, no implementation performed:

### `fintech-enterprise-gitops-manifest`

Create:
- `enterprise-gitops/observability/`
- `enterprise-gitops/observability/argocd/project-observability.yaml`
- `enterprise-gitops/observability/argocd/applicationset-staging.yaml`
- `enterprise-gitops/observability/argocd/applicationset-production.yaml`
- Loki, Alloy, Prometheus, Grafana, Alertmanager, OTel values and Helm manifests.
- Grafana dashboard provisioning ConfigMaps or sidecars.
- `prometheus/rules/recording-rules.yaml`
- `prometheus/rules/alert-rules.yaml`
- `prometheus/rules/slo-rules.yaml`
- `grafana/dashboards/*.json`
- `grafana/provisioning/datasources.yaml`
- `grafana/provisioning/dashboards.yaml`

Modify:
- `enterprise-gitops/argocd/applicationset.yaml`
- `enterprise-gitops/argocd/project.yaml`
- Staging and production service values to set OTel environment variables and metrics ports.
- The application microservice Deployment template to expose/annotate port 9464 without changing application service port semantics.

### `gitops-repo`

Modify or isolate:
- Remove direct Terraform Helm ownership of observability releases after migration to Argo CD.
- Keep Argo CD, ingress, storage prerequisites, DNS, IAM, and AWS infrastructure bootstrap in Terraform.
- Add Loki S3/Pod Identity or IRSA prerequisites if Loki is approved.
- Add private DNS and internal load-balancer verification.
- Add NetworkPolicies for monitoring, Loki, Alloy, Tempo, and OTel namespaces.

Create only after access and storage decisions:
- Loki Helm values.
- Alloy Helm values.
- Backup/snapshot configuration.
- Tempo production storage configuration.

### `fintech-platform`

Modify:
- Shared OTel initialization to use environment-provided endpoint and protocol.
- Docker or deployment configuration to expose metrics port 9464.
- Staging/production values and CI-provided resource attributes.
- Add business counters/histograms.
- Verify trace propagation and Kafka/database instrumentation.
- Preserve structured logging and remove sensitive fields.

Do not modify immutable application release logic unless specifically approved.

### `eks-production-platform`

Modify:
- Replace IAM role placeholders.
- Replace namespace placeholders and budget values.
- Finalize StorageClass and observability storage prerequisites.
- Add dedicated observability capacity only if measured pressure justifies it.

## 12. Dependencies and Remediation Priority

| Priority | Remediation | Dependency |
|---|---:|---|
| P0 | Establish AWS credentials and EKS kubeconfig | Required for every runtime finding |
| P0 | Replace placeholders and validate Terraform plans | AWS account, VPC, IAM, domains, certificates |
| P0 | Define independent staging and production Argo CD destinations | Separate cluster credentials |
| P0 | Align OTel endpoint and protocol | Known Collector service and protocol |
| P0 | Expose and scrape metrics port 9464 | Application chart update |
| P1 | Deploy Loki and Alloy to staging | Storage/S3 and Pod Identity decision |
| P1 | Provision Grafana dashboards through GitOps | Datasource UID and real metric names |
| P1 | Add recording rules and alert rules | Real metric names and approved thresholds |
| P1 | Add business metrics | Service outcome definitions |
| P1 | Test private access and NetworkPolicies | VPN/DX or approved private runner |
| P2 | Add SLO/Error Budget dashboards | Approved targets from service owners |
| P2 | Complete Tempo persistence/HA | Object-store decision |
| P2 | Complete backup/restore automation | Storage and RTO/RPO approval |
| P2 | Evaluate EFK only if justified | Retention/compliance/search requirement |

## 13. Staging and Production Completion

| Requirement | Staging | Production | Gap |
|---|---|---|---|
| EKS infrastructure | PARTIALLY IMPLEMENTED | PARTIALLY IMPLEMENTED | Runtime AWS/EKS evidence unavailable |
| Argo CD | BLOCKED | BLOCKED | No kubeconfig or remote clusters |
| Prometheus | PARTIALLY IMPLEMENTED | PARTIALLY IMPLEMENTED | No runtime target evidence |
| Grafana | PARTIALLY IMPLEMENTED | PARTIALLY IMPLEMENTED | No datasource/dashboard verification |
| Alertmanager | PARTIALLY IMPLEMENTED | PARTIALLY IMPLEMENTED | No routes or delivery |
| Loki | NOT IMPLEMENTED | NOT IMPLEMENTED | Missing |
| Alloy | NOT IMPLEMENTED | NOT IMPLEMENTED | Missing |
| OTel Collector | PARTIALLY IMPLEMENTED | PARTIALLY IMPLEMENTED | Endpoint mismatch and no runtime evidence |
| Tempo | PARTIALLY IMPLEMENTED | PARTIALLY IMPLEMENTED | Local-only, no HA/restore |
| Dashboards | PARTIALLY IMPLEMENTED | PARTIALLY IMPLEMENTED | JSON only |
| Alert rules | NOT IMPLEMENTED | NOT IMPLEMENTED | Missing |
| Application metrics | PARTIALLY IMPLEMENTED | PARTIALLY IMPLEMENTED | Port and business metrics gaps |
| Structured logs | PARTIALLY IMPLEMENTED | PARTIALLY IMPLEMENTED | No centralized ingestion |
| Distributed traces | PARTIALLY IMPLEMENTED | PARTIALLY IMPLEMENTED | No runtime verification |
| Private access | PARTIALLY IMPLEMENTED | PARTIALLY IMPLEMENTED | DNS/cert/runtime evidence unavailable |
| Persistence | PARTIALLY IMPLEMENTED | PARTIALLY IMPLEMENTED | Loki absent, Tempo local |
| Backup/recovery | NOT IMPLEMENTED | NOT IMPLEMENTED | Missing |
| Security | PARTIALLY IMPLEMENTED | PARTIALLY IMPLEMENTED | Runtime IAM/RBAC/network evidence unavailable |

## 14. Completion Percentages

The percentage represents acceptance criteria that could be functionally verified, not repository file count.

- Staging: approximately 5%.
- Production: approximately 5%.

Both percentages reflect static evidence such as private endpoint design and source instrumentation; they do not imply deployed or operational readiness.

## 15. Final Acceptance Decision

| Environment | Decision |
|---|---|
| Staging | BLOCKED — INSUFFICIENT VERIFICATION EVIDENCE |
| Production | BLOCKED — INSUFFICIENT VERIFICATION EVIDENCE |

No remediation or implementation work should begin until AWS/Kubernetes access is supplied and these reports are reviewed.
