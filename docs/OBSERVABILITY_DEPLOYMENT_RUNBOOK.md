# Observability Deployment Runbook

> Ownership rule: deploy Prometheus, Grafana, Fluent Bit, Elasticsearch,
> Kibana, OpenTelemetry Collector, and Jaeger only through the
> `fintech-enterprise-gitops-manifest` Argo CD observability roots. Do not
> enable observability Helm releases in `gitops-repo` Terraform.

This runbook explains exactly how to deploy and verify the fintech observability
platform. It is written so that a junior operator can follow it safely.

Read every section in order. Do not skip the staging section and do not run
production commands until staging is healthy.

---

## 1. What This System Does

The system uses five telemetry responsibilities:

| System | Responsibility |
|---|---|
| Prometheus | Collects metrics |
| Grafana | Displays metrics and Loki logs |
| Loki | Stores application and Kubernetes logs |
| Grafana Alloy | Reads container logs and sends them to Loki |
| OpenTelemetry Collector | Receives application traces |
| Elastic APM Server | Converts OTLP traces into Elastic APM documents |
| Elasticsearch | Stores traces and spans |
| Kibana | Investigates traces, spans and service maps |

The data paths are:

```text
Application metrics + Kubernetes metrics -> Prometheus -> Grafana

Container stdout/stderr -> Alloy -> Loki -> Grafana

Applications -> OpenTelemetry Collector -> Elastic APM -> Elasticsearch -> Kibana
```

Grafana does not store or explore traces. Kibana does.

---

## 2. Repository Map

Only these repositories are used:

| Repository | Purpose |
|---|---|
| `eks-production-platform` | Creates EKS, VPC, nodes and AWS/EKS prerequisites |
| `gitops-repo` | Deploys Argo CD and EKS add-ons through Terraform |
| `fintech-enterprise-gitops-manifest` | Owns application and observability GitOps configuration |
| `fintech-platform` | Owns application metrics, logs and trace instrumentation |

The main observability files are:

```text
fintech-enterprise-gitops-manifest/
  enterprise-gitops/observability/
    README.md
    argocd/
    dashboards/
    rules/
    elastic-tracing/
```

The local repository paths are:

```text
/workspaces/demo/eks-production-platform
/workspaces/demo/gitops-repo
/workspaces/demo/fintech-enterprise-gitops-manifest
/workspaces/demo/fintech-platform
```

---

## 3. Resource Ownership

Use one owner for each type of resource.

| Resource | Owner |
|---|---|
| EKS, VPC, node groups, EBS CSI | Terraform in `eks-production-platform` |
| Argo CD installation | Terraform in `gitops-repo` |
| Private ingress and AWS Load Balancer Controller | Terraform in `gitops-repo` |
| Prometheus, Grafana, Loki, Alloy | Argo CD |
| OpenTelemetry Collector | Argo CD |
| Elasticsearch, Elastic APM, Kibana | Argo CD through ECK |
| Grafana dashboards | Argo CD |
| Prometheus rules | Argo CD |
| Application metrics and traces | `fintech-platform` application release |
| Application Kubernetes values | `fintech-enterprise-gitops-manifest` |

Do not use Terraform and Argo CD to deploy the same Prometheus release.

The staging and production example Terraform files set:

```hcl
enable_monitoring = false
enable_efk = false
```

This prevents duplicate Helm releases.

The staging and production examples also enable
`enable_observability_aws_prerequisites`. Terraform creates separate private
S3 buckets and EKS Pod Identity roles for Loki, Elasticsearch snapshots, and
External Secrets Operator, plus a separate Amazon Managed Prometheus workspace
for retained metrics. Do not sync the observability Argo CD root until
Terraform has been applied and the resulting bucket names are set in the
environment's GitOps values.

---

## 4. Required Tools

Install and verify these tools:

```bash
aws --version
kubectl version --client
helm version
terraform version
git --version
```

You must have AWS credentials for the correct account.

Verify your AWS identity:

```bash
aws sts get-caller-identity
```

Verify that you can assume or use the approved EKS access role.

---

## 5. Required AWS and Infrastructure Information

Before deployment, collect these values.

### Staging

```text
AWS region
Staging EKS cluster name
Staging VPC ID
Private DNS suffix
Staging Route 53 zone ID
Staging operations email
Staging Kibana hostname
Staging Kibana client CIDR allowlist
Staging Argo CD hostname
Staging ingress ACM certificate ARN
Staging Argo CD ACM certificate ARN
Approved cost center
Grafana administrator password
StorageClass name
EBS CSI status
```

### Production

```text
AWS region
Production EKS cluster name
Production VPC ID
Private DNS suffix
Production Route 53 zone ID
Production operations email
Production Kibana hostname
Production Kibana client CIDR allowlist
Production Argo CD hostname
Production ingress certificate
Production Argo CD certificate
Approved cost center
Grafana administrator password
StorageClass name
EBS CSI status
```

Do not put passwords or tokens in Terraform files or Git.

---

## 6. Stop Conditions

Stop and do not deploy if any of these are true:

- AWS identity is not the approved account.
- Staging and production cluster names are placeholders.
- Private EKS endpoint cannot be reached.
- EBS CSI is unavailable.
- No StorageClass is approved.
- Grafana password is not at least 16 characters.
- Argo CD is not installed.
- Argo CD is pointing to the wrong cluster.
- Elasticsearch or Kibana resources are not intended to be private.
- Kibana has no TLS or private DNS.
- The Kibana client CIDR allowlist has not been approved.
- Staging has not been validated.

---

## 7. Step 1: Verify Repository State

Run this before making changes:

```bash
cd /workspaces/demo

git -C eks-production-platform status --short --branch
git -C gitops-repo status --short --branch
git -C fintech-enterprise-gitops-manifest status --short --branch
git -C fintech-platform status --short --branch
```

Expected:

- Each repository is on the expected branch.
- No unrelated uncommitted source changes exist.

Do not deploy from a personal or test branch to production.

---

## 8. Step 2: Prepare the Staging Infrastructure

Open:

```text
gitops-repo/k8s/staging/terraform/terraform.tfvars.example
```

Copy it to a local ignored file:

```bash
cd /workspaces/demo/gitops-repo/k8s/staging/terraform
cp terraform.tfvars.example terraform.tfvars
```

Replace every `REPLACE_WITH_...` value.

Set at minimum:

```hcl
enable_monitoring = false
enable_efk = false
enable_argocd = true
enable_pod_identity_agent = false
enable_observability_aws_prerequisites = true
enable_aws_load_balancer_controller = false
ingress_load_balancer_scheme = "internal"
```

The AWS Load Balancer Controller and Pod Identity Agent may be enabled automatically
by the platform module when Argo CD or ingress requires them.

Before running Terraform, create these JSON secrets in AWS Secrets Manager:

| Secret name | Required JSON keys |
|---|---|
| `fintech/observability/staging/apm` | `token` |
| `fintech/observability/staging/grafana` | `admin-user`, `admin-password` |
| `fintech/observability/staging/alerting` | `webhook_url` |

Use the `production` path instead of `staging` when preparing production.
Never put these values in Git, Terraform variables, shell history, or command
arguments. External Secrets Operator retrieves them through its EKS Pod
Identity role.

Confirm `observability_secret_prefix = "fintech/observability"` in the
environment Terraform variables. The prerequisite module enables S3 encryption,
blocks public access, applies Loki's object-expiry policy, and grants scoped
Pod Identity roles.

Initialize the staging Terraform root:

```bash
cd /workspaces/demo/gitops-repo/k8s/staging/terraform
cp backend.hcl.example backend.hcl
terraform init -backend-config=backend.hcl
terraform validate
terraform plan -out=staging.tfplan
terraform show staging.tfplan
```

Stop and review the plan.

Apply only after the AWS account and staging cluster are confirmed:

```bash
terraform apply staging.tfplan
rm -f staging.tfplan
```

This deployment installs platform prerequisites and Argo CD. It does not run
the observability GitOps applications by itself.

Record the output:

```bash
terraform output observability_aws_prerequisites
```

Copy the actual S3 bucket names into the environment's
`enterprise-gitops/observability/argocd/<environment>/loki.yaml` and
`enterprise-gitops/observability/elastic-tracing/values-<environment>.yaml`.
Replace `REPLACE_WITH_ACCOUNT_ID` with the actual AWS account ID. Expected
names are `fintech-<environment>-obs-loki-<account-id>-<region>` and
`fintech-<environment>-obs-snapshots-<account-id>-<region>`. If using a region
other than `us-east-1`, update the region in the GitOps values and SecretStore
before syncing. Replace `REPLACE_WITH_AMP_WORKSPACE_ID` in the same
environment's `argocd/<environment>/prometheus.yaml` with the returned
`amp_workspace_id`; verify the resulting endpoint matches
`amp_prometheus_endpoint`. The Prometheus and Grafana Pod Identity roles need
approved network egress (NAT or a suitable VPC endpoint) to the AMP endpoint.

---

## 9. Step 3: Configure Staging Kubernetes Access

Update the local kubeconfig using the actual cluster name:

```bash
aws eks update-kubeconfig \
  --name <STAGING-EKS-CLUSTER-NAME> \
  --region <STAGING-AWS-REGION>
```

Rename or identify the context:

```bash
kubectl config get-contexts
kubectl config use-context <STAGING-CONTEXT>
```

Verify the cluster:

```bash
kubectl get nodes -o wide
kubectl get namespaces
kubectl -n argocd get pods
```

Stop if any node is NotReady or Argo CD pods are not Ready.

---

## 10. Step 4: Verify the Staging Argo CD Application

Check the staging Argo CD installation:

```bash
kubectl -n argocd get applications
kubectl -n argocd get applicationsets
kubectl -n argocd get appprojects
kubectl -n argocd get pods
```

Confirm that Argo CD is using `https://kubernetes.default.svc`.

This means that the staging Argo CD installation is deploying into its own
staging cluster.

Do not apply a staging root application to production Argo CD.

---

## 11. Step 5: Deploy the Staging Observability Root

First confirm the staging repository file exists:

```text
fintech-enterprise-gitops-manifest/
  enterprise-gitops/observability/argocd/staging-root.yaml
```

Set the kube context to staging.

Apply the staging observability App-of-Apps root:

```bash
cd /workspaces/demo/fintech-enterprise-gitops-manifest

kubectl apply -f enterprise-gitops/observability/argocd/project.yaml
kubectl apply -f enterprise-gitops/observability/argocd/staging-root.yaml
```

This root creates staging applications for:

- ECK operator.
- Elasticsearch.
- Kibana.
- Elastic APM Server.
- Prometheus and Grafana.
- Loki.
- Grafana Alloy.
- OpenTelemetry Collector.
- Dashboards.
- Prometheus rules.

Argo CD then creates or updates each child application.

Do not run the production root now.

---

## 12. Step 6: Verify Staging Argo CD

Check applications:

```bash
kubectl -n argocd get applications
kubectl -n argocd get applications -o wide
```

For every application, verify:

```text
SYNC STATUS = Synced
HEALTH STATUS = Healthy
```

Inspect only the application if it is failing:

```bash
kubectl -n argocd get application <APPLICATION-NAME> -o yaml
```

Do not print or store Secret values.

Do not enable `prune` until the environment is stable.

---

## 13. Step 7: Verify Staging Elasticsearch, APM and Kibana

Wait for ECK resources:

```bash
kubectl -n monitoring get elasticsearch,kibana,apmserver
kubectl -n monitoring get pods
kubectl -n elastic-system get pods
kubectl -n monitoring get pvc
```

Verify all pods are Ready.

Verify every Elasticsearch PVC is Bound:

```bash
kubectl -n monitoring get pvc
```

Expected pod patterns:

```text
3 Elasticsearch nodes
2 Elastic APM Server replicas
1 Kibana replica
2 OpenTelemetry Collector replicas
```

Check services:

```bash
kubectl -n monitoring get svc
```

Confirm Elasticsearch is available only through a ClusterIP or internal Service.
Do not create a public Elasticsearch endpoint.

Check ECK Secrets only for existence:

```bash
kubectl -n monitoring get secret | grep elastic
```

Do not print the Secret values.

---

## 14. Step 8: Verify Staging Kibana Access

Confirm Kibana is private:

```bash
kubectl -n monitoring get svc
kubectl -n monitoring get ingress
kubectl -n monitoring get hpa
```

Check the private Kibana DNS name from the infrastructure team.

Open Kibana only through:

- The approved corporate VPN.
- A Direct Connect network.
- An approved private ingress.

Do not open `0.0.0.0/0` to Kibana.

Log into Kibana using the approved ECK or SSO method.

Open:

```text
Kibana -> Observability -> APM
```

The APM page may be empty until the first application trace arrives.

---

## 15. Step 9: Verify Staging Prometheus and Grafana

Check pods and storage:

```bash
kubectl -n monitoring get pods
kubectl -n monitoring get pvc
kubectl -n monitoring get prometheusrule
kubectl -n monitoring get servicemonitor
```

Verify:

- Prometheus pod is Ready.
- Grafana pod is Ready.
- Alertmanager pods are Ready.
- Prometheus PVC is Bound.
- Grafana PVC is Bound.

Check Grafana datasources in the Grafana UI:

```text
Prometheus = Working
Loki = Working
```

Grafana must not list Tempo as a trace datasource.

Open Grafana only through private network access.

Run this Prometheus query through its private UI or port-forward only if
approved:

```promql
up
```

Also verify:

```promql
node_cpu_seconds_total
kube_pod_container_status_restarts_total
```

Stop if the expected Kubernetes metrics are absent.

---

## 16. Step 10: Verify Staging Loki and Alloy

Check workloads:

```bash
kubectl -n logging get pods
kubectl -n logging get daemonset
kubectl -n logging get svc
kubectl -n logging get pvc
```

Verify:

- Alloy runs on every eligible node.
- Loki pod is Ready.
- Loki PVC is Bound.
- Loki Service responds inside the cluster.

In Grafana, open:

```text
Explore -> Loki
```

Use a staging log query:

```logql
{environment="staging",cluster="staging"}
```

Stop if no log lines appear.

Validate that labels include:

```text
environment
cluster
namespace
pod
container
service
```

Do not create labels from user IDs or transaction IDs.

---

## 17. Step 11: Verify Staging OTel Collector

Check the Collector:

```bash
kubectl -n monitoring get pods -l app.kubernetes.io/name=opentelemetry-collector
kubectl -n monitoring get svc opentelemetry-collector
kubectl -n monitoring logs deploy/opentelemetry-collector --tail=200
```

Service names may vary. Get exact names:

```bash
kubectl -n monitoring get svc
```

Verify internal ports:

```text
4317 OTLP gRPC
4318 OTLP HTTP
8889 Prometheus metrics
```

Check Collector logs for:

- Receiver started.
- Batch processor started.
- APM export requests succeeding.
- No repeated authentication failures.
- No repeated connection failures.

Do not expose port `4317` or `4318` publicly.

---

## 18. Step 12: Verify Application Telemetry in Staging

Ensure staging application values contain:

```yaml
telemetry:
  enabled: true
  environment: staging
  otlpEndpoint: "http://opentelemetry-collector.monitoring.svc.cluster.local:4317"
  otlpProtocol: grpc
  logsExporter: none
  metricsPort: 9464
```

Key files:

```text
fintech-enterprise-gitops-manifest/
  enterprise-gitops/environments/staging/*/values.yaml
```

Redeploy or resync application Argo CD applications after telemetry values
change.

Send representative staging traffic only.

---

## 19. Step 13: Demonstrate a Staging Distributed Trace

Send a valid staging request through the staging application entry point.

Prefer a request that crosses:

```text
API Gateway
  -> User or Wallet or Transaction service
  -> Database
  -> Kafka
```

Do not use real customer or production data.

Capture the application response trace ID if the service exposes one.

Verify:

```bash
kubectl -n monitoring logs deploy/opentelemetry-collector --tail=300
kubectl -n monitoring get pods
```

Look for:

- No Collector export errors.
- APM Server receiving spans.
- Elasticsearch documents arriving.

Open Kibana:

```text
Kibana -> Observability -> APM -> Services
```

Confirm:

- Service names appear.
- Transactions appear.
- Span timeline appears.
- Database spans appear where supported.
- Kafka spans appear where supported.
- Errors appear with the test failure, if a safe test was used.
- Service map shows relationships.

Use the application response request or trace ID to search for the transaction.

Do not consider tracing complete because pods are running.

---

## 20. Step 14: Verify Staging Log and Metric Correlation

Metrics:

1. Open Grafana.
2. Open the Fintech Platform Health dashboard.
3. Confirm Prometheus targets are up.
4. Confirm pod restart data appears.
5. Confirm application request data appears after traffic.

Logs:

1. Open Grafana Explore.
2. Query Loki with `{environment="staging"}`.
3. Confirm pod, namespace and container labels appear.
4. Confirm JSON application logs are readable.

Traces:

1. Open Kibana APM.
2. Find the test transaction.
3. Copy its trace ID.
4. Search application logs for the trace ID.
5. Confirm Grafana and Loki logs can be correlated with the application request.

Stop if log correlation or trace export is missing.

---

## 21. Step 15: Staging Acceptance Checklist

Mark staging ready only if every item passes.

```text
[ ] Staging Argo CD is connected to staging EKS.
[ ] Prometheus pods are Ready.
[ ] Grafana pods are Ready.
[ ] Alertmanager pods are Ready.
[ ] Loki pod is Ready.
[ ] Alloy runs on expected nodes.
[ ] ECK operator is Ready.
[ ] Elasticsearch cluster is green or accepted only after investigation.
[ ] Kibana is private and Ready.
[ ] APM Server is Ready.
[ ] OTel Collector is Ready.
[ ] Prometheus targets are healthy.
[ ] Grafana queries Prometheus.
[ ] Grafana queries Loki.
[ ] Application metrics appear.
[ ] Container logs appear in Loki.
[ ] A real test trace appears in Kibana.
[ ] Trace spans show service and dependency information.
[ ] Elasticsearch is not public.
[ ] PVCs are Bound.
[ ] Alert rules synchronize.
[ ] No Tempo application exists.
```

Do not proceed to production until this checklist is complete.

---

## 22. Step 16: Prepare Production

Open:

```text
gitops-repo/k8s/production/terraform/terraform.tfvars.example
```

Copy it locally:

```bash
cd /workspaces/demo/gitops-repo/k8s/production/terraform
cp terraform.tfvars.example terraform.tfvars
```

Replace all placeholders.

Keep:

```hcl
enable_monitoring = false
enable_efk = false
enable_argocd = true
ingress_load_balancer_scheme = "internal"
```

Set a separate Grafana password:

```bash
export TF_VAR_grafana_admin_password='<approved-production-grafana-password>'
```

Do not reuse the staging Grafana password.

Initialize:

```bash
cd /workspaces/demo/gitops-repo/k8s/production/terraform
cp backend.hcl.example backend.hcl
terraform init -backend-config=backend.hcl
terraform validate
terraform plan -out=production.tfplan
terraform show production.tfplan
```

The plan must use:

- The production AWS account.
- The production cluster name.
- The production backend key.
- The production VPC.
- The production DNS and certificate values.

Stop for review before apply.

After approval:

```bash
terraform apply production.tfplan
rm -f production.tfplan
```

---

## 23. Step 17: Configure Production Kubernetes Access

Update a separate production kube context:

```bash
aws eks update-kubeconfig \
  --name <PRODUCTION-EKS-CLUSTER-NAME> \
  --region <PRODUCTION-AWS-REGION>
```

Verify:

```bash
kubectl config get-contexts
kubectl config use-context <PRODUCTION-CONTEXT>
kubectl get nodes -o wide
kubectl -n argocd get pods
```

Never apply the staging root to this context.

---

## 24. Step 18: Deploy Production Observability

Apply the project and production root in production Argo CD:

```bash
cd /workspaces/demo/fintech-enterprise-gitops-manifest

kubectl apply -f enterprise-gitops/observability/argocd/project.yaml
kubectl apply -f enterprise-gitops/observability/argocd/production-root.yaml
```

Expected production topology:

```text
Elasticsearch: 3 nodes
Elasticsearch storage: 100 GiB per node
Elasticsearch memory: 4 GiB per node
Elasticsearch CPU: 2 CPU per node
APM Server: 3 replicas
Kibana: 2 replicas
OTel Collector: 3 replicas
Prometheus: 2 replicas
Grafana: 2 replicas
Alertmanager: 3 replicas
```

Do not prune production applications until reconciliation is complete.

---

## 25. Step 19: Verify Production Components

Run:

```bash
kubectl -n argocd get applications
kubectl -n elastic-system get pods
kubectl -n monitoring get pods,pvc,services
kubectl -n logging get pods,pvc,services
kubectl -n monitoring get elasticsearch,kibana,apmserver
kubectl -n monitoring get prometheusrule
```

Verify every production PVC is Bound.

Verify each Elasticsearch node is scheduled in a suitable availability zone.

Do not expose Elasticsearch or APM outside the cluster.

---

## 26. Step 20: Test Production Tracing Safely

Use a synthetic or approved production-canary request.

Do not generate production traffic that changes real customer state.

Confirm:

1. The application emits a trace.
2. OTel Collector receives it.
3. APM Server accepts it.
4. Elasticsearch indexes it.
5. Kibana APM displays it.

Check Collector logs:

```bash
kubectl -n monitoring logs deploy/opentelemetry-collector --tail=300
```

Check APM pod logs:

```bash
kubectl -n monitoring get pods | grep apm
kubectl -n monitoring logs deploy/<APM-DEPLOYMENT-NAME> --tail=300
```

Replace `<APM-DEPLOYMENT-NAME>` with the exact deployment name.

Open Kibana APM and verify service map, transaction and span timelines.

---

## 27. Step 21: Alert Verification

Do not trigger artificial production incidents unless they are part of an
approved incident exercise.

Verify Prometheus rules exist:

```bash
kubectl -n monitoring get prometheusrule
kubectl -n monitoring describe prometheusrule fintech-platform-recording-and-alerts
```

Confirm the following alert families exist:

```text
PrometheusTargetDown
KubernetesPodRestarting
OOMKilledContainer
LokiIngestionFailure
APMServerUnavailable
ElasticsearchClusterUnhealthy
```

Verify Alertmanager has the approved notification receiver.

Do not test a notification destination without approval.

---

## 28. Step 22: Persistence and Retention

Prometheus:

```text
Retention: 15 days
PVC: 20 GiB staging
PVC: 100 GiB production
Remote write: environment-specific Amazon Managed Prometheus workspace
```

Loki:

```text
Retention: 336 hours / 14 days
Staging and production: S3 object storage with scalable read/write/backend targets
Production replication factor: 3
Staging replication factor: 2
Loki bucket expiration: 30 days; Loki compactor enforces the 14-day retention
```

Elasticsearch tracing:

```text
Baseline retention: 14 days
Staging: 50 GiB per node
Production: 100 GiB per node
```

The tracing chart registers an S3 snapshot repository and daily Elasticsearch
Snapshot Lifecycle Management policy. Snapshot retention is separate from
trace retention (30 days in production and 14 days in staging). It also creates
the APM ILM policy and applies it to APM `@custom` component templates.
Verify resulting data streams and policies after initial traffic.

Before production acceptance, document and test:

- EBS volume expansion.
- Elasticsearch snapshots.
- Snapshot repository.
- Snapshot schedule.
- Snapshot restore test.
- Snapshot role permissions and S3 endpoint reachability from the private worker
  subnets.
- Trace storage growth.
- RTO and RPO.

Do not claim backup readiness without a restore test.

---

## 29. Kibana Private Access

Elasticsearch must never have a public ingress.

Kibana must use:

- TLS.
- An internal AWS Network Load Balancer.
- An approved client CIDR allowlist applied to the service and NetworkPolicy.
- Private DNS.
- Corporate VPN or Direct Connect.
- Kubernetes NetworkPolicy.
- Approved authentication.

Do not add a public Kibana ingress.

Set `kibana.hostname` and `kibana.allowedCIDRs` in the matching
`elastic-tracing/values-<environment>.yaml` file. Replace the placeholder CIDR
with approved operator/VPN CIDRs; do not use `0.0.0.0/0`. The tracing chart
requests a certificate from the existing `letsencrypt-dns01` ClusterIssuer and
configures that certificate on the Kibana service. For production, configure
the approved trusted certificate issuer (the example Terraform configuration
defaults to Let's Encrypt staging and is not trusted by browsers).

After sync, create/verify the private DNS record for the hostname against the
internal load balancer hostname reported by the Kibana service. Confirm the
record is resolvable only from approved private networks and test the presented
certificate chain before exposing the service to users.

The Kibana URL is:

```text
https://<approved-private-kibana-hostname>
```

The Kibana host must be approved and maintained in private DNS.

---

## 30. Required Secrets

External Secrets Operator synchronizes these values from AWS Secrets Manager;
do not create plaintext Kubernetes Secrets by hand.

| Secret | Purpose |
|---|---|
| `<environment>-apm-auth` | APM token from `fintech/observability/<environment>/apm` |
| `<environment>-grafana-admin` | Grafana username/password from the environment's `grafana` secret |
| `<environment>-alertmanager-webhook` | Alertmanager URL from the environment's `alerting` secret |
| `<environment>-elasticsearch-es-elastic-user` | Generated ECK elastic credential |
| `<environment>-apm-apm-http-certs-public` | APM TLS CA certificate |
| `<environment>-elasticsearch-es-http-certs-public` | Elasticsearch TLS CA certificate |

The APM token, Grafana credentials, and alert receiver URL must exist in Secrets
Manager before the first sync. The application chart must not contain secret
values.

Confirm the `observability-secrets` SecretStore is Ready and each ExternalSecret
has `Ready=True` before accepting the monitoring and tracing applications.

---

## 31. Application Instrumentation Checklist

Verify the application source includes:

```text
OTel Node SDK initialization
HTTP server and client instrumentation
Database instrumentation
Kafka instrumentation
OTLP trace exporter
Prometheus metrics exporter on port 9464
Winston JSON logs
trace_id and span_id
service.name
deployment.environment.name
```

The Helm chart must set:

```text
OTEL_SERVICE_NAME
OTEL_SERVICE_VERSION
OTEL_SERVICE_INSTANCE_ID
DEPLOYMENT_ENVIRONMENT
OTEL_EXPORTER_OTLP_ENDPOINT
OTEL_EXPORTER_OTLP_PROTOCOL
OTEL_LOGS_EXPORTER
PROMETHEUS_METRICS_PORT
```

Do not add user IDs, account numbers, PAN data or raw transaction IDs as
Prometheus labels.

---

## 32. Troubleshooting

### Argo CD application is OutOfSync

Run:

```bash
kubectl -n argocd get application <APPLICATION-NAME> -o yaml
kubectl -n argocd describe application <APPLICATION-NAME>
```

Check:

- Git revision.
- Repository URL.
- Repository path.
- Cluster destination.
- Helm values.
- CRDs.

Do not use `kubectl delete` unless the application owner approves.

---

### Prometheus is missing

Check:

```bash
kubectl -n monitoring get pods
kubectl -n monitoring get helmchart
kubectl -n argocd get applications
```

Confirm:

- Direct Terraform monitoring is disabled.
- Argo CD Prometheus application is Synced.
- Prometheus PVC is Bound.

---

### Grafana has no data

Check:

```text
Prometheus datasource health
Loki datasource health
Prometheus target UP status
Kubernetes metrics
Application metrics port 9464
NetworkPolicy rules
```

Do not use a Tempo datasource.

---

### Loki has no logs

Check:

```bash
kubectl -n logging get pods
kubectl -n logging logs daemonset/alloy --tail=300
kubectl -n logging logs deployment/loki --tail=300
```

Confirm:

- Alloy runs on all nodes.
- Loki Service DNS resolves.
- Alloy environment and cluster labels exist.
- Container log paths exist.
- Loki PVC is Bound.

---

### Collector is not exporting traces

Check:

```bash
kubectl -n monitoring logs deploy/opentelemetry-collector --tail=500
kubectl -n monitoring get svc
kubectl -n monitoring get secret
```

Confirm:

- APM TLS CA exists.
- APM secret token exists.
- APM Service name is exact.
- APM port `8200` is reachable.
- OTLP ports `4317` and `4318` are listening.
- Application OTLP endpoint is correct.

Do not disable TLS to troubleshoot in production.

---

### Elasticsearch is unhealthy

Check:

```bash
kubectl -n monitoring get elasticsearch
kubectl -n monitoring get pods
kubectl -n monitoring describe elasticsearch <ELASTICSEARCH-NAME>
kubectl -n monitoring get pvc
```

Do not delete PVCs.

Common causes:

- Insufficient CPU or memory.
- Unbound PVC.
- Storage capacity exhausted.
- Node placement in fewer zones than required.
- JVM heap sizing.
- Snapshot or disk watermark issue.

---

### Kibana is unavailable

Check:

```bash
kubectl -n monitoring get kibana
kubectl -n monitoring get pods
kubectl -n monitoring get svc
kubectl -n monitoring get ingress
```

Confirm:

- Kibana service is internal.
- Elasticsearch is healthy.
- DNS is private.
- TLS certificate is valid.
- Authorized network can reach the endpoint.

---

## 33. Rollback

Application rollout:

- Revert the application values commit.
- Sync the staging or production Argo CD application.
- Do not rebuild or republish immutable application images.

Observability rollout:

- Revert the manifest repository commit.
- Sync the observability root application.
- Verify every child application returns to Healthy and Synced.

Production:

- Stop production pruning.
- Roll back only the affected application.
- Keep Elasticsearch data unless an approved operator directs deletion.
- Keep PVCs unless replacement is explicitly approved.

Do not run destructive Kubernetes or Terraform commands for rollback unless
an approved recovery procedure requires them.

---

## 34. Definition of Done

The environment is complete only when:

```text
[ ] Argo CD reconciles the environment applications.
[ ] Prometheus collects infrastructure metrics.
[ ] Prometheus remote write succeeds and the AMP datasource returns metrics.
[ ] Grafana visualizes Prometheus metrics.
[ ] Alloy sends logs to Loki.
[ ] Grafana queries Loki logs.
[ ] OTel Collector receives OTLP traces.
[ ] Elastic APM receives those traces.
[ ] Elasticsearch indexes the traces.
[ ] Kibana displays transactions and spans.
[ ] Kibana shows service maps.
[ ] Elasticsearch is private.
[ ] Kibana is private.
[ ] A real staging end-to-end trace is demonstrated.
[ ] A real production-safe end-to-end trace is demonstrated.
[ ] PVCs are Bound.
[ ] Alerts are configured and understood.
[ ] Alerts reach the approved, non-test receiver.
[ ] S3 buckets are private and encrypted, and Pod Identity roles are least-privilege.
[ ] APM lifecycle policies appear on the APM data streams.
[ ] A daily Elasticsearch snapshot succeeds.
[ ] Snapshot restore has been tested into a non-production environment.
[ ] Kibana private DNS, trusted TLS, and the approved access path are verified.
[ ] Backup and restore objectives (RTO/RPO) are approved.
```

These changes provide deployment configuration only. Do not mark production
accepted until runtime health, real alert delivery, private access, end-to-end
trace ingestion, and a successful restore have been demonstrated.
