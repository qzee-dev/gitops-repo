# Production Observability Implementation Audit

Audit date: 2026-12-16

## Post-Audit Implementation Update

The baseline findings below predate the current GitOps hardening work. The
repositories now contain Argo CD configuration for S3-backed scalable Loki;
External Secrets Operator with AWS Secrets Manager; Alertmanager webhook
delivery; ECK disruption/topology controls; Elasticsearch S3 snapshots and APM
ILM component templates; Terraform-managed buckets, an Amazon Managed
Prometheus workspace and EKS Pod Identity roles. The older component inventory
below is not a current static inventory.

**Current acceptance status remains BLOCKED — NOT RUNTIME-VERIFIED.** Terraform,
AWS and Kubernetes access are unavailable in this workspace. The AWS resources
have not been applied, bucket/account placeholders have not been replaced,
secret records have not been confirmed, and deployment, alert delivery, private
Kibana access, snapshot creation/restore, and real trace ingestion remain
unverified. Do not treat this configuration as production accepted.

## 1. Executive Summary

**Final decision: BLOCKED — INSUFFICIENT VERIFICATION EVIDENCE**

The production repository configuration contains more mature capacity assumptions than staging, but there is no runtime evidence that any observability component is deployed or operational. The workspace has no AWS CLI, kubeconfig, Kubernetes context, or Terraform CLI. Production cluster access could not be established.

The `eks-production-platform` production root identifies `myapp-production-eks` in `us-east-1`, with private endpoint access and three-AZ networking. The `gitops-repo` production tfvars are placeholders and use an external VPC/cluster/host/certificate input model. Repository configuration is not evidence of deployed resources.

## 2. Audit Method and Evidence Boundaries

Verified:
- Repository and remote state.
- Production Terraform foundations.
- OTel/Prometheus/Grafana/EFK module configuration.
- Application chart and values.
- Application SDK and logger source.
- Argo CD manifests.
- Absence of Loki/Alloy and SLO manifests.

Not verified:
- AWS resources.
- EKS node or pod state.
- Argo CD sync and health.
- Observability Helm releases.
- PVC binding.
- Prometheus target state.
- Grafana query and dashboard state.
- Alert delivery.
- Loki or log ingestion.
- Trace ingestion.
- Private access.
- Recovery and backup.

## 3. Repository and Environment Inventory

| Repository | Evidence | Status |
|---|---|---|
| `eks-production-platform` | Separate production root/state, 3-AZ VPC inputs, private EKS API, 90-day control-plane retention | PARTIALLY IMPLEMENTED |
| `gitops-repo` | Monitoring, Tempo, OTel, EFK, Argo CD, and Envoy/ALB ingress modules | PARTIALLY IMPLEMENTED |
| `fintech-enterprise-gitops-manifest` | Production application values and a combined ApplicationSet | PARTIALLY IMPLEMENTED |
| `fintech-platform` | OTel SDK and JSON logger source | PARTIALLY IMPLEMENTED |

Evidence:
- `eks-production-platform/terraform/environments/production/terraform.tfvars`
- `eks-production-platform/terraform/environments/production/main.tf`
- `gitops-repo/k8s/production/terraform/terraform.tfvars.example`
- `gitops-repo/k8s/production/terraform/main.tf`
- `fintech-enterprise-gitops-manifest/enterprise-gitops/argocd/applicationset.yaml`

## 4. Component Findings

### EKS Infrastructure

**Classification: PARTIALLY IMPLEMENTED**

Configured:
- Region `us-east-1`.
- Cluster `myapp-production-eks`.
- Kubernetes `1.37`.
- Private API endpoint.
- Public endpoint disabled.
- VPC `10.30.0.0/16`.
- Three private/public subnets across three AZs.
- Fixed managed node group: three desired/minimum, ten maximum.
- `m5.large` instances.
- Karpenter CPU limit of 64 vCPU.
- 90-day control-plane log retention.
- EBS CSI and cluster add-on foundations.

Evidence:
- `eks-production-platform/terraform/environments/production/terraform.tfvars`
- `eks-production-platform/terraform/modules/vpc/main.tf`
- `eks-production-platform/terraform/modules/eks/main.tf`
- `eks-production-platform/terraform/modules/node-group/main.tf`

Blocking issue: every platform IAM role ARN and several namespace values are placeholders. Runtime AWS and node capacity are unverified.

### Argo CD

**Classification: BLOCKED — ACCESS OR EVIDENCE UNAVAILABLE**

The Terraform module enables an internal-ALB Argo CD deployment with:
- Two server replicas.
- Two repo-server replicas.
- Two ApplicationSet replicas.
- One controller replica.
- Default-deny ingress NetworkPolicy.

Evidence:
- `gitops-repo/k8s/modules/argocd-platform/argocd-values.yaml.tftpl`
- `gitops-repo/k8s/modules/argocd-platform/main.tf`
- `gitops-repo/k8s/production/terraform/terraform.tfvars.example`

The manifest ApplicationSet combines production and staging directories and always uses `https://kubernetes.default.svc`. This cannot prove that production is targeted by the production cluster's independent Argo CD installation. Runtime Application health and repository connectivity are unavailable.

### Prometheus

**Classification: PARTIALLY IMPLEMENTED**

Terraform configures:
- `kube-prometheus-stack` in namespace `monitoring`.
- 15-day retention.
- 20 GiB PVC.
- OTel Collector scrape target on `8889`.
- Alertmanager enabled.

Evidence:
- `gitops-repo/k8s/modules/addons/monitoring/main.tf`

Not verified:
- Helm release.
- Pod and PVC status.
- Target health.
- Application metrics.
- Recording rules.
- Alert rules.

### Grafana

**Classification: PARTIALLY IMPLEMENTED**

Terraform configures Grafana with:
- A Tempo datasource.
- 10 GiB persistence.
- A Grafana password variable requiring at least 16 characters.
- Internal ingress route support.

Evidence:
- `gitops-repo/k8s/modules/addons/monitoring/main.tf`
- `gitops-repo/k8s/modules/charts/routes/templates/ingresses.yaml`

One dashboard JSON exists, but no Grafana provisioning ConfigMap or Kustomize/Helm dashboard resources exist in the manifest repository. Datasource health and panel queries are unverified.

### Alertmanager

**Classification: PARTIALLY IMPLEMENTED**

Alertmanager is enabled by the kube-prometheus-stack, but no notification routing, receiver, grouping, inhibition, or delivery testing is configured.

Evidence:
- `gitops-repo/k8s/modules/addons/monitoring/main.tf`

### Loki

**Classification: NOT IMPLEMENTED**

No Loki release, Loki values, S3 backend, log retention, or Loki datasource exists.

### Alloy

**Classification: NOT IMPLEMENTED**

No Alloy manifests or configuration exist.

### OTel Collector

**Classification: PARTIALLY IMPLEMENTED**

The shared Terraform module would deploy:
- Two Collector replicas.
- OTLP GRPC `4317`.
- OTLP HTTP `4318`.
- Prometheus exporter `8889`.
- Trace export to Tempo.

Evidence:
- `gitops-repo/k8s/modules/addons/monitoring/otel-collector-values.yaml`
- `gitops-repo/k8s/modules/addons/monitoring/main.tf`

No production runtime evidence exists. Application values omit OTel endpoint and protocol configuration.

Conflicts:
- The SDK defaults to `http://otel-collector:4317`.
- The deployed Helm service is `opentelemetry-collector.monitoring.svc`.
- The SDK uses a GRPC trace exporter, and the exporter endpoint includes an HTTP scheme.

Evidence:
- `fintech-platform/libs/shared-libs/utils/telemetry.js`
- `fintech-enterprise-gitops-manifest/enterprise-gitops/environments/production/payment-service/values.yaml`

### Tempo

**Classification: PARTIALLY IMPLEMENTED**

Tempo is configured with:
- 24-hour retention.
- 20 GiB local PVC.
- OTLP GRPC/HTTP receivers.
- Grafana Tempo datasource.

Evidence:
- `gitops-repo/k8s/modules/addons/monitoring/main.tf`

There is no object-store, HA, snapshot, or recovery design.

### Elasticsearch and Kibana

**Classification: PARTIALLY IMPLEMENTED / DISABLED BY EXAMPLE**

The Terraform EFK module is implemented, but production example sets `enable_efk = false`. If enabled, it requests three 100 GiB Elasticsearch nodes and 2 CPU/4 GiB per node, plus 500m/1 GiB Kibana.

Evidence:
- `gitops-repo/k8s/modules/addons/logging/main.tf`
- `gitops-repo/k8s/modules/charts/efk/templates/elasticsearch.yaml`
- `gitops-repo/k8s/production/terraform/terraform.tfvars.example`

No runtime resource or snapshot/restore process is verified.

## 5. Application Instrumentation

**Classification: PARTIALLY IMPLEMENTED**

Source implementation exists for all backend Node.js services and web:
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

Positive findings:
- OpenTelemetry Node SDK and auto-instrumentations.
- Prometheus exporter on 9464.
- OTLP trace exporter.
- Winston JSON logs.
- Trace/span fields.
- HTTP, database, and Kafka dependencies.

Gaps:
- Production Helm values do not set OTel environment variables.
- Production values do not set metrics or trace exporter protocols.
- Deployment annotations scrape `service.targetPort`, not port 9464.
- No explicit business counters/histograms for the listed concepts.
- No environment-specific resource endpoint.
- Runtime instrumentation and trace delivery are unverified.

Evidence:
- `fintech-enterprise-gitops-manifest/enterprise-gitops/chart/microservice/templates/deployment.yaml`
- `fintech-enterprise-gitops-manifest/enterprise-gitops/chart/microservice/templates/service.yaml`
- `fintech-enterprise-gitops-manifest/enterprise-gitops/environments/production/payment-service/values.yaml`

## 6. Dashboards, SLO and Alerting

**Classification: PARTIALLY IMPLEMENTED / NOT VERIFIED**

One JSON dashboard is present:
- `gitops-repo/docs/FINTECH_PLATFORM_OVERVIEW_DASHBOARD.json`

Missing or unverified:
- Production provisioning.
- Platform Health dashboard.
- Kubernetes Workloads dashboard.
- Application RED dashboard.
- Database Health dashboard.
- Worker Health dashboard.
- Transaction Flow dashboard.
- Authentication/Registration dashboard.
- Payments dashboard.
- Orders dashboard.
- SLO/Error Budget dashboard.
- Log Explorer dashboard.
- Trace Explorer dashboard.
- Recording rules.
- PrometheusRule resources.
- Alert routing.
- SLI/SLO targets.
- Notification delivery.

The production checklist contains many unchecked items.

Evidence:
- `fintech-enterprise-gitops-manifest/enterprise-gitops/PRODUCTION_CHECKLIST.md`
- `gitops-repo/docs/GO_LIVE_CHECKLIST.md`
- `gitops-repo/docs/GRAFANA_DASHBOARD_RUNBOOK.md`

No approved contractual SLA or numerical SLO target was found.

## 7. Private Access and Network Security

**Classification: PARTIALLY IMPLEMENTED**

The production example configures:
- Internal Envoy ingress.
- Internal ingress load-balancer scheme.
- Internal Argo CD ALB.
- Grafana/Prometheus route hostnames beneath a private domain suffix.

Evidence:
- `gitops-repo/k8s/production/terraform/terraform.tfvars.example`
- `gitops-repo/k8s/modules/argocd-platform/argocd-values.yaml.tftpl`
- `gitops-repo/k8s/modules/charts/routes/templates/envoy-routes.yaml`

Blocking issues:
- Cluster/VPC/domain/certificate/Route 53 values are placeholders.
- The ACME server defaults to staging for production.
- Runtime security groups, load balancers, DNS, SSO, and NetworkPolicies are unverified.
- NetworkPolicy defaults may conflict with Envoy traffic selection.

## 8. Persistence, High Availability and Recovery

**Classification: PARTIALLY IMPLEMENTED**

Positive configuration:
- Production PDB/HPA templates.
- Grafana 10 GiB PVC.
- Prometheus 20 GiB PVC.
- Tempo 20 GiB PVC.
- OTel Collector two replicas.
- Argo CD two replicas for server/repo/ApplicationSet.

Gaps:
- Prometheus retention and storage are fixed defaults without HA or snapshot.
- Grafana database/HA not externalized.
- Tempo local storage is not HA.
- Alertmanager replica/anti-affinity not configured.
- Loki absent.
- EFK snapshots absent.
- No restore testing.
- No PDB runtime status.
- No StorageClass or PV runtime evidence.

## 9. Security and Secrets

**Classification: PARTIALLY IMPLEMENTED**

Positive findings:
- Private EKS API.
- Internal ALB/NLB patterns.
- Grafana password precondition.
- Argo CD default-deny NetworkPolicy.
- Application workload non-root SecurityContext.
- Application NetworkPolicy template.

Gaps:
- Platform IAM role ARNs are placeholders.
- Secret source and External Secrets integration are unverified.
- Loki/Alloy credentials absent.
- Alert notification credentials absent.
- TLS/ACME production settings are placeholders.
- Runtime RBAC and secret metadata are unverified.

## 10. Completion Assessment

Verified end-to-end acceptance criteria: 0 of 18.

Static implementation is partial, but production readiness cannot be claimed without AWS, Kubernetes, and telemetry evidence.

| Acceptance Area | Production Status | Evidence | Gap |
|---|---|---|---|
| EKS infrastructure | PARTIALLY IMPLEMENTED | 3-AZ Terraform and node group | Runtime AWS/EKS unverified |
| Argo CD | BLOCKED | Internal Argo CD module | No cluster access |
| Prometheus | PARTIALLY IMPLEMENTED | Helm module | No release/target evidence |
| Grafana | PARTIALLY IMPLEMENTED | Helm datasource config | No dashboard/data query verification |
| Alertmanager | PARTIALLY IMPLEMENTED | Chart enabled | No routes/delivery |
| Loki | NOT IMPLEMENTED | No Loki resources | Missing logging backend |
| Alloy | NOT IMPLEMENTED | No Alloy resources | Missing log collection |
| OTel Collector | PARTIALLY IMPLEMENTED | Collector Helm values | No runtime receiver/exporter verification |
| Tempo | PARTIALLY IMPLEMENTED | Local PVC deployment | No HA/object store/restore |
| Dashboards | PARTIALLY IMPLEMENTED | One JSON dashboard | Not provisioned; limited coverage |
| Alert rules | NOT IMPLEMENTED | No PrometheusRule files | Missing rules |
| Application metrics | PARTIALLY IMPLEMENTED | SDK 9464 exporter | No Helm wiring or runtime verification |
| Structured logs | PARTIALLY IMPLEMENTED | Winston JSON logs | No Loki/Alloy/EFK runtime verification |
| Distributed traces | PARTIALLY IMPLEMENTED | SDK/trace exporter | Endpoint mismatch/unverified delivery |
| Private access | PARTIALLY IMPLEMENTED | Internal ingress modules | DNS/cert/runtime unverified |
| Persistence | PARTIALLY IMPLEMENTED | PVC configuration | Loki absent, Tempo local, HA unverified |
| Backup/recovery | NOT IMPLEMENTED | No snapshot automation | Controlled test required |
| Security | PARTIALLY IMPLEMENTED | Pod and network controls | Runtime IAM/RBAC/secrets unverified |

## 11. Commands Required to Complete Verification

```bash
# AWS
aws eks list-clusters --region us-east-1
aws eks describe-cluster --name myapp-production-eks --region us-east-1
aws eks list-nodegroups --cluster-name myapp-production-eks --region us-east-1

# Kubernetes
aws eks update-kubeconfig --name myapp-production-eks --region us-east-1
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
