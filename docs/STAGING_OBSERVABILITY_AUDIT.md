# Staging Observability Implementation Audit

Audit date: 2026-12-16

## 1. Executive Summary

**Final decision: BLOCKED — INSUFFICIENT VERIFICATION EVIDENCE**

The staging repository configuration contains partial observability foundations, but this audit cannot verify deployment or functionality. The workspace has no kubeconfig, no AWS CLI, no Kubernetes context, and no Terraform CLI. Read-only `kubectl get nodes` and `helm list --all-namespaces` both failed because no Kubernetes cluster is reachable.

The `eks-production-platform` staging Terraform root identifies the intended cluster as `myapp-staging-eks` in `us-east-1`, but the `gitops-repo` staging tfvars are placeholders and contain no real cluster/VPC/domain/certificate values. The repository is therefore not evidence of a deployed staging observability platform.

## 2. Audit Method and Evidence Boundaries

Verified in this audit:
- Repository structure and Git remotes.
- Staging Terraform and Helm module configuration.
- Application Helm values and templates.
- Application OTel SDK and logger source.
- Argo CD application and ApplicationSet source.
- Absence of Loki, Alloy, and SLO implementations in the manifest repository.

Not verified:
- AWS resources.
- Running pods or Helm releases.
- Kubernetes nodes or StorageClasses.
- Argo CD application health.
- Prometheus targets or data.
- Grafana query results.
- Alert delivery.
- Loki log ingestion.
- OTel spans and metrics.
- Private endpoint reachability.
- Persistence or recovery.

## 3. Repository and Environment Inventory

| Repository | Evidence | Status |
|---|---|---|
| `eks-production-platform` | Separate staging root and state; private EKS API; three-AZ production target differs from two-AZ staging | PARTIALLY IMPLEMENTED |
| `gitops-repo` | Monitoring, Tempo, OTel Collector, EFK, Argo CD, and ingress Terraform modules exist | PARTIALLY IMPLEMENTED |
| `fintech-enterprise-gitops-manifest` | Staging application values and a local-cluster ApplicationSet exist | PARTIALLY IMPLEMENTED |
| `fintech-platform` | Server SDK setup and structured Winston logging exist in source | PARTIALLY IMPLEMENTED |

Evidence:
- `eks-production-platform/terraform/environments/staging/terraform.tfvars`
- `eks-production-platform/terraform/environments/staging/main.tf`
- `gitops-repo/k8s/staging/terraform/terraform.tfvars.example`
- `gitops-repo/k8s/staging/terraform/main.tf`
- `fintech-enterprise-gitops-manifest/enterprise-gitops/argocd/applicationset.yaml`

## 4. Component Findings

### EKS Infrastructure

**Classification: PARTIALLY IMPLEMENTED**

Configured in `eks-production-platform`:
- Region `us-east-1`.
- Cluster name `myapp-staging-eks`.
- Kubernetes `1.37`.
- Private EKS API endpoint.
- Public endpoint disabled.
- VPC `10.20.0.0/16`.
- Two private/public subnets across `us-east-1a` and `us-east-1b`.
- Fixed managed node group: three desired nodes, two minimum, five maximum.
- `t3.large` instances.
- Karpenter CPU limit of 32 vCPU.
- 30-day control-plane log retention.
- EBS CSI, Pod Identity Agent module, and Metrics Server foundations.

Evidence:
- `eks-production-platform/terraform/environments/staging/terraform.tfvars`
- `eks-production-platform/terraform/modules/vpc/main.tf`
- `eks-production-platform/terraform/modules/eks/main.tf`
- `eks-production-platform/terraform/modules/node-group/main.tf`

Blocking issue: the staging IAM role ARNs, namespace placeholders, budget email, and gitops cluster variables are placeholders. AWS deployment status is unknown.

### Argo CD

**Classification: BLOCKED — ACCESS OR EVIDENCE UNAVAILABLE**

The Terraform module would install Argo CD in namespace `argocd` and expose it through an internal ALB. The staging tfvars example enables Argo CD and includes a placeholder domain and ACM certificate ARN.

Evidence:
- `gitops-repo/k8s/modules/argocd-platform/main.tf`
- `gitops-repo/k8s/modules/argocd-platform/argocd-values.yaml.tftpl`
- `gitops-repo/k8s/staging/terraform/terraform.tfvars.example`

The manifest ApplicationSet contains both staging and production directories and always uses `https://kubernetes.default.svc`. It is only correct if this staging Argo CD installation itself owns the staging cluster and does not need remote cluster credentials. Runtime does not prove that.

Evidence:
- `fintech-enterprise-gitops-manifest/enterprise-gitops/argocd/applicationset.yaml`
- `fintech-enterprise-gitops-manifest/enterprise-gitops/argocd/project.yaml`

### Prometheus

**Classification: PARTIALLY IMPLEMENTED**

Terraform can deploy `kube-prometheus-stack` into `monitoring`, with 15-day retention and a 20 GiB PVC. It adds a scrape target for the OTel Collector at port `8889`.

Evidence:
- `gitops-repo/k8s/modules/addons/monitoring/main.tf`
- `gitops-repo/k8s/modules/addons/monitoring/variables.tf`
- `gitops-repo/k8s/modules/platform/main.tf`

Not verified:
- Helm release.
- Prometheus pod health.
- PVC binding.
- target health.
- Kubernetes and application metric delivery.
- recording rules.

### Grafana

**Classification: PARTIALLY IMPLEMENTED**

Configured in Terraform:
- Grafana enabled.
- 10 GiB persistence.
- Tempo datasource.
- Internal ingress route support.

Evidence:
- `gitops-repo/k8s/modules/addons/monitoring/main.tf`
- `gitops-repo/k8s/modules/charts/routes/templates/ingresses.yaml`

The only dashboard JSON is in `gitops-repo/docs/FINTECH_PLATFORM_OVERVIEW_DASHBOARD.json`. There is no Grafana provisioning ConfigMap or Argo CD-managed dashboard deployment. Runtime provisioning and queries are unverified.

### Alertmanager

**Classification: PARTIALLY IMPLEMENTED**

The kube-prometheus-stack values enable Alertmanager, but no custom receivers, routes, inhibition rules, notification channels, or test procedures are implemented in Git.

Evidence:
- `gitops-repo/k8s/modules/addons/monitoring/main.tf`

Runtime state and delivery are blocked.

### Loki

**Classification: NOT IMPLEMENTED**

No Loki Helm release, S3 bucket configuration, retention values, or Loki datasource is present in the manifest or platform configuration. This is consistent with the repository being on the legacy EFK path, not the approved Loki architecture.

### Alloy

**Classification: NOT IMPLEMENTED**

No Alloy DaemonSet or configuration exists. Only Fluent Bit is configured in the Terraform EFK module.

Evidence:
- `gitops-repo/k8s/modules/addons/logging/main.tf`

### OTel Collector

**Classification: PARTIALLY IMPLEMENTED**

Configured for:
- Two replicas.
- GRPC `4317` and HTTP `4318` receivers.
- Prometheus exporter `8889`.
- OTLP traces to Tempo.
- 100m CPU / 128 MiB requests and 500m CPU / 512 MiB limits.

Evidence:
- `gitops-repo/k8s/modules/addons/monitoring/otel-collector-values.yaml`
- `gitops-repo/k8s/modules/addons/monitoring/main.tf`

Application values do not set `OTEL_EXPORTER_OTLP_ENDPOINT`, `OTEL_SERVICE_NAME`, `OTEL_EXPORTER_OTLP_PROTOCOL`, or resource environment variables. The server SDK default is `http://otel-collector:4317`, while the deployed service is named `opentelemetry-collector.monitoring.svc` and exposes OTLP on `4317/4318`. This is a likely endpoint mismatch and remains unverified.

Evidence:
- `fintech-platform/libs/shared-libs/utils/telemetry.js`
- `fintech-enterprise-gitops-manifest/enterprise-gitops/environments/staging/payment-service/values.yaml`

### Tempo

**Classification: PARTIALLY IMPLEMENTED**

Tempo is configured as a single-binary, local-24-hour-retention, 20 GiB PVC deployment.

Evidence:
- `gitops-repo/k8s/modules/addons/monitoring/main.tf`

No object store, HA, snapshot, or restore configuration exists. Trace ingestion and Grafana retrieval are unverified.

### Elasticsearch and Kibana

**Classification: PARTIALLY IMPLEMENTED / DISABLED BY EXAMPLE**

EFK resources are implemented in Terraform but staging example sets `enable_efk = false`.

Evidence:
- `gitops-repo/k8s/modules/addons/logging/main.tf`
- `gitops-repo/k8s/modules/charts/efk/templates/elasticsearch.yaml`
- `gitops-repo/k8s/staging/terraform/terraform.tfvars.example`

No runtime resource can be established. The intended architecture should not enable EFK without separate approval.

## 5. Application Instrumentation

**Classification: PARTIALLY IMPLEMENTED**

The source repository includes OTel SDK initialization in:
- `api-gateway`
- `user-service`
- `wallet-service`
- `transaction-service`
- `payment-service`
- `fraud-service`
- `notification-service`
- `ledger-service`
- `dlq-processor`
- `nibss-mock`
- `web`

Evidence:
- `fintech-platform/libs/shared-libs/utils/telemetry.js`
- `fintech-platform/libs/shared-libs/utils/logger.js`
- `fintech-platform/services/*/src/otel.js`
- `fintech-platform/services/*/src/index.js`

Configured:
- Node auto-instrumentation.
- Prometheus metrics server on 9464.
- OTLP trace exporter.
- Structured JSON logging.
- Trace and span ID fields.
- Kafka, HTTP, and database dependencies in the package set.

Not configured or not verified:
- Staging OTLP environment variables.
- `OTEL_LOGS_EXPORTER=none`.
- `OTEL_EXPORTER_OTLP_PROTOCOL`.
- Metrics scrape port `9464` in application Services or Deployment annotations.
- Helm values for OTel resource attributes.
- Business counters or histograms for registration, authentication, payment, order processing, or transaction outcomes.
- Trace delivery.
- Log trace correlation at runtime.

The application Helm chart currently annotates pods to scrape `prometheus.io/port` as `service.targetPort`, for example 3004 for payment, not 9464. It also does not expose an explicit metrics port in the container or Service.

Evidence:
- `fintech-enterprise-gitops-manifest/enterprise-gitops/chart/microservice/templates/deployment.yaml`
- `fintech-enterprise-gitops-manifest/enterprise-gitops/chart/microservice/templates/service.yaml`
- `fintech-platform/libs/shared-libs/utils/telemetry.js`

## 6. Dashboards, SLO and Alerting

**Classification: PARTIALLY IMPLEMENTED / NOT VERIFIED**

One dashboard JSON exists:
- `gitops-repo/docs/FINTECH_PLATFORM_OVERVIEW_DASHBOARD.json`

There is no environment-specific Grafana provisioning configuration and no manifest for:
- Platform Health
- Kubernetes Workloads
- Application RED
- Database Health
- Worker Health
- Transaction Flow
- Authentication and Registration
- Payments
- Orders
- SLO/Error Budget
- Log Explorer
- Trace Explorer

No `PrometheusRule`, recording rules, alert rules, or SLO definitions exist in the manifest repository. No alert receivers or notification channels are defined.

Evidence:
- `gitops-repo/docs/GO_LIVE_CHECKLIST.md`
- `gitops-repo/docs/GRAFANA_DASHBOARD_RUNBOOK.md`
- `fintech-enterprise-gitops-manifest/enterprise-gitops/PRODUCTION_CHECKLIST.md`

## 7. Private Access and Network Security

**Classification: PARTIALLY IMPLEMENTED**

The staging Terraform example uses:
- Internal application ingress.
- Internal ALB mode.
- Internal Argo CD ALB.
- Grafana/Prometheus route support.

Evidence:
- `gitops-repo/k8s/staging/terraform/terraform.tfvars.example`
- `gitops-repo/k8s/modules/argocd-platform/argocd-values.yaml.tftpl`
- `gitops-repo/k8s/modules/charts/routes/templates/ingresses.yaml`

The hostnames, VPC ID, certificate ARN, Route 53 zone, and Grafana password remain placeholders or external inputs. NetworkPolicy templates exist for application workloads, but their default ingress is tied to `ingress-nginx` while the staging example uses ALB. Runtime security cannot be verified.

## 8. Persistence, High Availability and Recovery

**Classification: PARTIALLY IMPLEMENTED**

Application chart:
- PDB templates exist.
- HPA templates exist.
- Staging values set PDB `minAvailable: 2` and three replicas for many services.

Platform:
- Prometheus 20 GiB and Grafana 10 GiB are configured.
- Tempo 20 GiB is configured.
- OTel Collector uses two replicas.
- Argo CD server, repo server, and ApplicationSet use multiple replicas.

Not implemented or unverified:
- Loki persistence.
- Loki S3 lifecycle.
- Tempo HA/object storage.
- Prometheus multi-AZ/HA.
- Grafana database external HA.
- Alertmanager replica/anti-affinity.
- Snapshot and restore.
- PDB runtime status.
- Storage encryption verification.

## 9. Security and Secrets

**Classification: PARTIALLY IMPLEMENTED**

Positive findings:
- Private EKS API.
- Internal ingress defaults.
- Grafana password required from a protected variable.
- Application pod SecurityContext is `runAsNonRoot`.
- NetworkPolicy template exists.
- Argo CD NetworkPolicy default deny is configured.

Gaps:
- The staging IAM role placeholders must be replaced.
- Grafana password source and secret storage are not runtime verified.
- Loki and Alloy secrets do not exist.
- Alert notification credentials do not exist.
- Kubernetes runtime secrets and RBAC are unverified.

## 10. Completion Assessment

Verified end-to-end acceptance criteria: 0 of 18.

Static repository implementation is partial, but no acceptance item can be marked `IMPLEMENTED AND VERIFIED` without AWS or Kubernetes evidence.

| Acceptance Area | Staging Status | Evidence | Gap |
|---|---|---|---|
| EKS infrastructure | PARTIALLY IMPLEMENTED | Terraform roots/modules | Runtime AWS/EKS not verified |
| Argo CD | BLOCKED | Terraform module and ApplicationSet source | No cluster access |
| Prometheus | PARTIALLY IMPLEMENTED | Helm module values | No release or target evidence |
| Grafana | PARTIALLY IMPLEMENTED | Helm datasource config and dashboard JSON | No provisioning/runtime query |
| Alertmanager | PARTIALLY IMPLEMENTED | Chart enabled | No receivers/routes/test |
| Loki | NOT IMPLEMENTED | No Loki manifests | Logging gap |
| Alloy | NOT IMPLEMENTED | No Alloy manifests | Logging gap |
| OTel Collector | PARTIALLY IMPLEMENTED | Terraform Helm values | No receiver/exporter runtime evidence |
| Tempo | PARTIALLY IMPLEMENTED | Terraform Helm values | Local-only, no HA/backup |
| Dashboards | PARTIALLY IMPLEMENTED | One dashboard JSON | Not provisioned; limited coverage |
| Alert rules | NOT IMPLEMENTED | No PrometheusRule files | Missing rules |
| Application metrics | PARTIALLY IMPLEMENTED | SDK and 9464 exporter | Wrong/unconfigured Helm scrape wiring |
| Structured logs | PARTIALLY IMPLEMENTED | Winston JSON and Kubernetes stdout | No Loki/Alloy ingestion |
| Distributed traces | PARTIALLY IMPLEMENTED | SDK and trace exporter | Endpoint/environment mismatch |
| Private access | PARTIALLY IMPLEMENTED | Internal ingress configuration | DNS/IAM/runtime unverified |
| Persistence | PARTIALLY IMPLEMENTED | Prometheus/Grafana/Tempo PVC values | Loki absent; backup unknown |
| Backup/recovery | NOT IMPLEMENTED | No snapshot/restore automation | Needs approved test |
| Security | PARTIALLY IMPLEMENTED | Private endpoints and pod controls | Runtime policies/secrets unverified |

## 11. Commands Required to Complete Verification

```bash
# AWS
aws eks list-clusters --region us-east-1
aws eks describe-cluster --name myapp-staging-eks --region us-east-1
aws eks list-nodegroups --cluster-name myapp-staging-eks --region us-east-1

# Kubernetes
aws eks update-kubeconfig --name myapp-staging-eks --region us-east-1
kubectl get nodes -o wide
kubectl get namespaces
kubectl get pods -A
kubectl get deployments,statefulsets,daemonsets -A
kubectl get services,ingress,pvc,pv,storageclass -A
kubectl get networkpolicies -A

# Argo CD
kubectl -n argocd get applications,applicationsets,appproject
kubectl -n argocd get pods

# Observability
kubectl -n monitoring get pods,pvc,servicemonitors,prometheusrules
kubectl -n logging get pods,pvc,elasticsearch,kibana

# Read-only metrics/log/tracing checks
curl -s http://<private-prometheus>:9090/api/v1/query?query=up
curl -s http://<private-grafana>:3000/api/health
```
