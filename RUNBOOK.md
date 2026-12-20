# Infrastructure runbook

This runbook covers the three Kubernetes Terraform environments in this
repository: **dev, staging, and production**. Run one environment at a time,
from that environment's Terraform root.

The repository manages ECR infrastructure and bootstraps add-ons and ingress
on existing EKS clusters. It does not create the clusters, VPCs, worker nodes,
or application Deployments, and it is not the application source or GitOps
manifest source of truth.

Observability components are also outside this Terraform source of truth:
Prometheus, Grafana, Fluent Bit, Elasticsearch, Kibana, OpenTelemetry
Collector, and Jaeger are deployed through the
`fintech-enterprise-gitops-manifest` Argo CD observability roots.

## What each environment does

| Environment | Terraform root | State | Default ingress | Application delivery |
| --- | --- | --- | --- | --- |
| Dev | `k8s/dev/terraform/` | S3 key `dev/terraform.tfstate` | `f5-nginx` | The source repository's manual workflow updates an existing `Deployment` in namespace `dev` |
| Staging | `k8s/staging/terraform/` | S3 key `staging/terraform.tfstate` | `alb` | Staging Argo CD syncs the staging ApplicationSet |
| Production | `k8s/production/terraform/` | S3 key `production/terraform.tfstate` | `envoy` | Production Argo CD syncs the production ApplicationSet after approval |

Each root manages its own cluster add-ons and selected ingress through the
shared `k8s/modules/platform` code. A child module is not a separate state:
its resources belong to the environment root that called it. Never configure
two roots to manage the same cluster resource.

The release flow is:

1. [`qzee-dev/fintech-platform`](https://github.com/qzee-dev/fintech-platform)
   builds and publishes immutable images to ECR.
2. Its manual dev workflow deploys a verified image digest to an existing dev
   Deployment.
3. Its staging and production promotion workflows update values in
   [`qzee-dev/fintech-enterprise-gitops-manifest`](https://github.com/qzee-dev/fintech-enterprise-gitops-manifest).
4. Staging and production Argo CD instances sync only their respective
   ApplicationSets and clusters.

## Before you start

1. Install Terraform **1.10 or later** and confirm with `terraform version`.
   All three roots use S3's native state locking, supported from Terraform
   1.10.
2. Configure AWS credentials for the intended account and confirm the active
   identity with `aws sts get-caller-identity`.
3. Ensure that identity can read the target EKS cluster and manage the
   resources in the plan. The runner must be able to reach the EKS Kubernetes
   API for Helm and Kubernetes resources.
4. Collect the target cluster name, AWS region, VPC ID, and finance-approved
   cost center. Collect ingress domains, certificates, Route 53 details, and
   operational secrets only for the features you intend to enable.
5. Confirm the selected environment, state location, and current ownership of
   the cluster resources. Do not use another environment's variables, state,
   or credentials.

Keep credentials and secrets out of source control. The dev
`k8s/dev/terraform/terraform.tfvars` is tracked, so do not put secrets in it;
provide sensitive values through a protected runner environment or secret
store. Replace every `REPLACE_WITH_...` placeholder in dev's file and in the
staging/production examples before planning. Staging and production can use
local `terraform.tfvars` files created from their examples; those files are
ignored by Git, but must still be kept secure.

The tfvars files list the environment's infrastructure identity, add-on
selections, and ingress settings. Required infrastructure values include
`aws_region`, `cluster_name`, `vpc_id`, and the approved `cost_center`.
Ingress-enabled environments also need `ingress_domain_suffix`. Features add
their own requirements: Route 53 DNS-01 needs `route53_zone_id` and
`acme_email`; ALB application ingress needs `ingress_alb_certificate_arn`;
Argo CD needs its domain and ACM certificate ARN. Monitoring needs a
Grafana password of at least 16 characters, provided as
`TF_VAR_grafana_admin_password`, never in a tracked file.

## Run an environment

Use the procedure for exactly one environment. The examples create and apply
a saved plan so the reviewed plan is the one applied. Treat the plan file as
sensitive, do not commit it, and remove it after a successful apply.

### Dev

Dev uses the S3 key `dev/terraform.tfstate`, separate from staging and
production. Configure its backend and credentials independently.

1. Change to the dev root and create the local backend configuration:

   ```sh
   cd k8s/dev/terraform
   cp backend.hcl.example backend.hcl
   ```

2. Edit `backend.hcl` and replace the bucket placeholder with the approved
   state bucket. Set `region` to that bucket's AWS region and keep the key as
   `dev/terraform.tfstate`; do not use either staging or production key.
3. Edit the tracked `terraform.tfvars`: replace all `REPLACE_WITH_...`
   placeholders with the actual dev `cluster_name`, `vpc_id`, approved
   `cost_center`, Route 53 zone, operations email, and domain values. The
   selected F5 NGINX ingress currently needs `ingress_domain_suffix`,
   `grafana_hostname`, `prometheus_hostname`, and `kibana_hostname`. Set the
   Kibana hostname beneath the suffix and set `enable_efk = true` for the
   dev-first rollout. Set Grafana and Prometheus to full
   hostnames beneath the suffix, for example
   `grafana.dev.example.com` and `prometheus.dev.example.com` when the suffix
   is `dev.example.com`. Supply
   `TF_VAR_grafana_admin_password` from a protected secret source.
4. Initialize with the dev backend, then format-check and validate. For a new
   root with no existing state, run:

   ```sh
   terraform init -backend-config=backend.hcl
   ```

   If this root has existing local state, follow
   [Moving existing state to S3](#moving-existing-state-to-s3) before
   initializing.

   Then run:

   ```sh
   terraform fmt -check
   terraform validate
   ```

5. Create and inspect a plan:

   ```sh
   terraform plan -out=dev.tfplan
   terraform show dev.tfplan
   ```

6. Confirm the AWS account, dev cluster, state key, tags, resource changes,
   and any replacements or deletions. Apply only if the plan is expected:

   ```sh
   terraform apply dev.tfplan
   ```

7. Remove the local plan file after the apply:

   ```sh
   rm dev.tfplan
   ```

Dev Terraform does not deploy the application. For an application release,
use the source repository's manual workflow; it requires the existing dev
`Deployment` in namespace `dev`.

The dev ingress routes the frontend at `app.<ingress_domain_suffix>` and
monitoring at the configured `grafana_hostname` and
`prometheus_hostname`. Terraform creates the Kubernetes routes, not the
application DNS records. Create DNS records for these names pointing to the
F5 NGINX load balancer separately. Its `internal` scheme means the endpoints
are reachable only from networks that can access that load balancer. DNS-01
creates ACME validation records through cert-manager; it does not create the
application's A/alias/CNAME records.

### Staging

Staging uses the S3 key `staging/terraform.tfstate`. Configure its backend
separately from production.

1. Change to the staging root and create the local backend configuration:

   ```sh
   cd k8s/staging/terraform
   cp backend.hcl.example backend.hcl
   ```

2. Edit `backend.hcl` and replace the bucket placeholder with the approved
   state bucket. Set `region` to that bucket's AWS region. Keep the configured
   key as `staging/terraform.tfstate`; do not use the production key.
3. Create `terraform.tfvars` from the example and fill in the staging cluster,
   VPC, region, cost center, domains, certificates, and settings for the
   features to enable. Keep secrets secure:

   ```sh
   cp terraform.tfvars.example terraform.tfvars
   ```
4. Initialize this root with its backend, then format-check and validate:

   ```sh
   terraform init -backend-config=backend.hcl
   terraform fmt -check
   terraform validate
   ```

5. Create and inspect a plan:

   ```sh
   terraform plan -out=staging.tfplan
   terraform show staging.tfplan
   ```

6. Confirm the AWS account, staging cluster, state key, tags, and every
   replacement or deletion. Apply only the reviewed plan:

   ```sh
   terraform apply staging.tfplan
   ```

7. Remove the local plan file after the apply:

   ```sh
   rm staging.tfplan
   ```

Keep `enable_efk = false` in staging until dev has been validated and the
staging rollout is approved. Staging's example includes its intended EFK
capacity and hostname for a later enablement.

Staging's default application ingress is ALB, and staging Argo CD also uses an
AWS Load Balancer Controller-managed ALB. Argo CD syncs the staging
ApplicationSet from the GitOps manifest repository.

With monitoring and ingress enabled, staging's routes chart uses
`grafana.<ingress_domain_suffix>` and
`prometheus.<ingress_domain_suffix>`; the frontend uses
`app.<ingress_domain_suffix>`. Create DNS records for these names pointing to
the ALB separately. The ACM certificate configured for application ingress
must cover the application and monitoring hostnames. The ALB scheme is
`internal` by default, so clients need network access to it.

### Production

Production uses the separate S3 key `production/terraform.tfstate`. Use
production-specific credentials, values, and approvals.

1. Change to the production root and create the local backend configuration:

   ```sh
   cd k8s/production/terraform
   cp backend.hcl.example backend.hcl
   ```

2. Edit `backend.hcl` and replace the bucket placeholder with the approved
   state bucket. Set `region` to that bucket's AWS region. Keep the configured
   key as `production/terraform.tfstate`; do not use the staging key.
3. Create `terraform.tfvars` from the example and fill in the production
   cluster, VPC, region, cost center, domains, certificates, and settings for
   the features to enable. Keep secrets in a protected secret source:

   ```sh
   cp terraform.tfvars.example terraform.tfvars
   ```
4. Initialize this root with its backend, then format-check and validate:

   ```sh
   terraform init -backend-config=backend.hcl
   terraform fmt -check
   terraform validate
   ```

5. Create and inspect a plan:

   ```sh
   terraform plan -out=production.tfplan
   terraform show production.tfplan
   ```

6. Confirm the AWS account, production cluster, state key, tags, and every
   replacement or deletion. Obtain the required production approval; apply
   only the reviewed plan:

   ```sh
   terraform apply production.tfplan
   ```

7. Remove the local plan file after the apply:

   ```sh
   rm production.tfplan
   ```

Keep `enable_efk = false` in production until dev and staging are validated,
production capacity and costs are approved, and Elasticsearch snapshots and
restore have been tested. Production's example includes intended EFK capacity
and hostname for a later, separately approved enablement.

Production's default application ingress is Envoy, and production Argo CD uses
an AWS Load Balancer Controller-managed ALB. Argo CD syncs the production
ApplicationSet after the required promotion approval.

With monitoring and ingress enabled, production's routes chart uses
`grafana.<ingress_domain_suffix>` and
`prometheus.<ingress_domain_suffix>`; the frontend uses
`app.<ingress_domain_suffix>`. Create DNS records for these names pointing to
the Envoy ingress load balancer separately. The default load balancer scheme
is `internal`, so clients need network access to it. When DNS-01 TLS is
enabled, cert-manager requests a wildcard certificate for the configured
domain suffix, but it does not create these application DNS records.

The checked-in production tfvars example points `acme_server` at Let's Encrypt
staging. Keep that endpoint for certificate testing; change it to the
approved production ACME directory before expecting publicly trusted
certificates.

## Ingress controller migration runbook

Use this procedure to change `ingress_controller` between `none`, `envoy`,
`nginx`, `f5-nginx`, and `alb`. This changes platform edge routing. It does not
change application workload definitions in
`fintech-enterprise-gitops-manifest`.

### Source-of-truth responsibilities

| Repository | Owns |
| --- | --- |
| `gitops-repo` | EKS add-ons, ingress controller, edge routes, certificates, load balancers, DNS integration |
| `fintech-enterprise-gitops-manifest` | Application images, Helm values, Deployments, Services, scaling, NetworkPolicies |
| `fintech-platform` | Service source code and immutable image promotion |

The manifest repository remains the application source of truth. The platform
repository chooses how the edge exposes application Services.

### Inputs

Set these in the selected environment root:

```hcl
ingress_controller    = "envoy" # none, envoy, nginx, f5-nginx, or alb
ingress_domain_suffix = "staging.example.com"
application_hostname  = "app.staging.example.com"
api_hostname          = "api.staging.example.com"
ingress_service_type  = "LoadBalancer"
```

For ALB, also set `ingress_alb_certificate_arn`. For DNS-01 TLS, set
`enable_cert_manager`, `enable_route53_dns01`, `route53_zone_id`, and
`acme_email`.

The routes chart creates these application routes:

- Web: `application_hostname`
- API Gateway: `api_hostname`
- Grafana and Prometheus: configured platform hostnames

When `application_hostname` or `api_hostname` is `null`, the platform derives
`app.<ingress_domain_suffix>` and `api.<ingress_domain_suffix>`.

### Cutover procedure

1. Confirm that staging and production ApplicationSet applications are healthy
   and that `staging-web`, `staging-api-gateway`, `production-web`, and
   `production-api-gateway` Services exist.
2. Confirm DNS ownership and that the new certificate covers every public
   hostname. For ALB, the certificate ARN must be in the target AWS region.
3. Confirm network access to ingress namespaces and update application
   `networkPolicy.ingressNamespaces` or `networkPolicy.ingressCidrs` in the
   manifest repository if the controller namespace or source CIDR is new.
4. Update one environment root and create a plan:

   ```sh
   cd k8s/<environment>/terraform
   terraform plan -out=<environment>-controller.tfplan
   terraform show <environment>-controller.tfplan
   ```

5. Review controller install/uninstall, Helm replacements, route kind changes,
   load balancer changes, certificate changes, and AWS Load Balancer Controller
   dependencies. The ALB controller is required for ALB routes and Argo CD
   exposure. Envoy, community NGINX, and F5 NGINX remain supported with AWS
   managed `LoadBalancer` Services.
6. Apply only after staging validation:

   ```sh
   terraform apply <environment>-controller.tfplan
   rm <environment>-controller.tfplan
   ```

7. Create or update external DNS records to point the web and API hostnames at
   the new ingress load balancer.
8. Validate in the target environment:

   ```sh
   kubectl get gatewayclass,gateways,httproutes -A
   kubectl get ingress -A
   kubectl get pods,svc -n edge-gateway
   kubectl get pods,svc -n staging-web
   kubectl get pods,svc -n staging-api-gateway
   curl -vk --resolve app.staging.example.com:443:<LB_IP> \
     https://app.staging.example.com/
   curl -vk --resolve api.staging.example.com:443:<LB_IP> \
     https://api.staging.example.com/health
   ```

9. Confirm the response host, TLS certificate, web application, API health,
   pod readiness, and application logs. Verify no NetworkPolicy drop entries or
   403/502/503 responses.

### Controller-specific checks

- `alb`: keep `ingress_service_type = "LoadBalancer"`; verify the AWS Load
  Balancer Controller, ACM certificate, target groups, and ALB security rules.
- `envoy`: verify GatewayClass `envoy`, the Envoy Gateway proxy Service, and
  HTTPRoutes.
- `nginx`: verify the `nginx` IngressClass and namespace `ingress-nginx`.
- `f5-nginx`: verify the `f5-nginx` IngressClass and namespace
  `f5-nginx-ingress`.
- `none`: verify that no application edge route is expected. Re-enable a
  controller before restoring public access.

### Rollback

1. Restore the previous `ingress_controller`, hostname, certificate, and
   `ingress_service_type` values.
2. Run `terraform plan` and inspect replacements and destructive changes.
3. Apply the reviewed plan.
4. Restore the previous DNS record before or at the controller cutover, based
   on DNS TTL and the approved maintenance window.
5. Confirm both web and API health and application NetworkPolicies. If a route
   was removed, remove stale DNS or certificate records only after clients stop
   using the old endpoint.

## After applying

Confirm Terraform completed successfully and that the resulting resources
match the reviewed plan. Verify the configured add-ons and ingress are healthy
in the target cluster. For staging and production, also confirm the correct
Argo CD instance is reachable and syncing only its environment's
ApplicationSet. Application delivery is separate from Terraform: dev uses
the source repository's manual workflow, while staging and production use
their GitOps promotion workflows.

## Monitoring and observability operations

Monitoring is an independent opt-in add-on. When `enable_monitoring = true`,
the environment root installs kube-prometheus-stack, Tempo, and the
OpenTelemetry Collector in namespace `monitoring`. EFK has its own flag,
namespace, storage, and lifecycle; enabling one does not enable the other.

### Data path and current limits

| Data | Source and path | Destination | Current retention/storage |
| --- | --- | --- | --- |
| Traces | service OTLP to Collector `4317` gRPC or `4318` HTTP/protobuf | Tempo, viewed in Grafana | 24 hours, local backend, 20Gi PVC |
| Metrics | service OTLP to Collector; Prometheus scrapes its exporter on `8889` every 30 seconds | Prometheus and Grafana | 15 days, 20Gi PVC |
| Logs | JSON to container stdout/stderr; Fluent Bit tails container logs | Elasticsearch and Kibana | EFK ILM deletes `logs-*` after 14 days |

The Collector and OTLP ports are internal ClusterIP services. The Collector
does not export logs: set `OTEL_LOGS_EXPORTER=none` and write structured JSON
to stdout/stderr for Fluent Bit. Services should set `service.name`,
`service.version`, `service.namespace=fintech-platform`, the actual
`deployment.environment.name`, and `service.instance.id` resource attributes.
See the [observability contract](docs/OBSERVABILITY.md) for per-service
instrumentation and data-hygiene requirements.

Tempo's PVC persists across a pod replacement, but local storage is not a
backup or HA design. No Tempo or Prometheus snapshot schedule is configured.
Before production reliance, approve recovery procedures and a durable
object-storage/HA design for traces. The monitoring module provides chart
defaults and the Tempo datasource; it does not define application-specific
dashboards, alert rules, or Alertmanager notification receivers. Configure
and test notification routes before relying on alerts.

For dashboard implementation details, see [docs/GRAFANA_DASHBOARD_RUNBOOK.md](docs/GRAFANA_DASHBOARD_RUNBOOK.md). It contains the exact Grafana workflow, validation steps, and PromQL examples used for the Fintech Platform Overview dashboard.

### Enable and deploy

1. In the intended environment tfvars, set `enable_monitoring = true`. Check
   the environment README and confirm capacity for Prometheus (20Gi PVC),
   Grafana (10Gi PVC), Tempo (20Gi PVC), and two Collector replicas (100m
   CPU/128Mi memory requests and 500m CPU/512Mi memory limits each). Confirm
   the default StorageClass can provision the claims.
2. Provide `TF_VAR_grafana_admin_password` from a protected secret source. It
   must be at least 16 characters. Do not put it in tracked tfvars or plans.
   Terraform marks it sensitive in output, but the Helm release and Terraform
   state still contain sensitive configuration; restrict state access.
3. Use the environment-specific S3 backend and follow that environment's
   saved-plan procedure above. Run `terraform fmt -check`, `terraform
   validate`, create and inspect a saved plan, then apply only that plan.
   Check for the expected Helm releases, PVCs, monitoring routes, and any
   unexpected replacements or removals.
4. Monitoring routes are only created when monitoring and ingress are both
   enabled. Terraform does not create DNS records. Create Grafana and
   Prometheus records separately and restrict access to authorized networks.
   Tempo and the Collector have no public routes. Browser telemetry is not
   wired to the internal Collector; do not expose it without a separate
   authenticated and rate-limited design.

### Verify the stack

Run checks using the intended cluster context:

```sh
kubectl -n monitoring get pods,svc,pvc
kubectl -n monitoring get prometheus,prometheusrule
kubectl -n monitoring get pods -o wide
```

Confirm Prometheus, Grafana, Tempo, and both Collector replicas are Ready and
the claims are Bound. If pods are pending or restarting, inspect the pod,
StorageClass, EBS CSI driver, quota, and namespace events. Inspect recent
Collector startup/export errors with:

```sh
kubectl -n monitoring logs deploy/opentelemetry-collector --all-containers=true --since=15m
```

Use the configured internal ingress or temporary local port-forwarding for
the UIs; stop port-forwards when finished and do not bind them publicly:

```sh
kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80
kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090:9090
```

Grafana's initial username is `admin`; use the password supplied through the
protected Terraform variable. Verify its Prometheus datasource and the
`Tempo` datasource at `http://tempo.monitoring.svc.cluster.local:3100`. In
Prometheus, check **Status > Targets** and verify
`opentelemetry-collector` is UP. Application metric names depend on the app
SDK and semantic-convention version; agree on them before building dashboards
or alert expressions.

For an end-to-end check, deploy an instrumented in-cluster service and make a
representative request. Then verify each independent path:

1. Find the trace in Grafana's Tempo datasource using service/resource
   attributes.
2. Confirm the Collector Prometheus target is UP and the service metrics are
   present using their agreed names.
3. Confirm the service wrote a JSON log to stdout/stderr, Fluent Bit shipped
   it, and the record is searchable in Kibana. Trace/span IDs appear only
   when the log was emitted within an active span.

Terraform success and healthy Helm pods do not prove app instrumentation,
metric naming, browser telemetry, log redaction, or alert delivery.

### Troubleshooting

| Symptom | Checks |
| --- | --- |
| Collector has no incoming data | Check app exporter errors, internal Collector DNS/port/protocol, and Collector logs. Do not use `localhost` from a workload pod. |
| Traces are missing | Check OTLP trace export, Collector/Tempo pod health, connectivity to `tempo.monitoring.svc.cluster.local:4317`, and Grafana's Tempo datasource. |
| Application metrics are missing | Check OTLP metric export, resource attributes, Prometheus target health on `8889`, then search the SDK's actual metric name. Workloads do not expose a separate scrape port here. |
| Logs are missing | Check app stdout/stderr, Fluent Bit DaemonSet/logs, its API-key Secret and CA mount, Elasticsearch health, and Kibana time range. OTLP logs are not exported. |
| Grafana/Prometheus is unreachable | Check ingress controller, route resources, DNS, TLS/ACM, and internal network access. Terraform does not create application DNS records. |
| PVCs are Pending | Check StorageClass, EBS CSI, AZ constraints, node/volume quotas, and cluster events. Do not delete claims as a first troubleshooting step. |
| Alerts have no notification | Alertmanager is enabled, but this repo does not configure an application notification receiver. Configure and test the approved receiver separately. |

### Change, upgrade, or disable

Chart versions are pinned in `k8s/modules/addons/monitoring/variables.tf` and
the platform module. Upgrade in dev first; inspect rendered changes and the
saved Terraform plan, validate datasource health and telemetry, then promote
through the staging/production approvals. Do not permanently patch
Helm-managed resources by hand. Before disabling monitoring, review the plan
and decide how required data will be retained. PVC retention is not a backup.

## EFK logging operations

The EFK add-on is an isolated stack per EKS environment: ECK manages
Elasticsearch and Kibana in the `logging` namespace, while Fluent Bit runs as
a DaemonSet and ships container logs to that environment's Elasticsearch.
Terraform currently enables this stack only in dev. Enabling it in staging or
production is a separate rollout, not a side effect of dev.

Application logs must be structured JSON written to stdout/stderr. Fluent Bit
tails those container logs, merges JSON fields, adds Kubernetes metadata, and
sends them over TLS to Elasticsearch. This is separate from OTLP traces and
metrics. The Collector does not export logs; do not set
`OTEL_LOGS_EXPORTER=otlp` or expect OTLP log records to appear in Kibana.

### Capacity and data lifecycle

| Environment | Initial status | Elasticsearch | Elasticsearch per-node resources | Kibana resources | Retention |
| --- | --- | --- | --- | --- | --- |
| Dev | Enabled for validation | 1 node × 20Gi | 2 CPU, 4Gi memory | 500m CPU, 1Gi memory | 14 days |
| Staging | Disabled | 3 nodes × 50Gi | 2 CPU, 4Gi memory | 500m CPU, 1Gi memory | 14 days |
| Production | Disabled | 3 nodes × 100Gi | 2 CPU, 4Gi memory | 500m CPU, 1Gi memory | 14 days |

An empty `elasticsearch_storage_class` uses the cluster's default
StorageClass. Fluent Bit requests 100m CPU/128Mi memory and is limited to
500m CPU/512Mi memory per cluster node. Verify available node capacity,
persistent-volume quotas, EBS limits, and cost before enabling each
environment. Elasticsearch resource requests equal its limits.

The stack applies a 14-day Elasticsearch ILM delete policy to `logs-*`
indices. This retention policy is not a backup. Terraform does not configure
an Elasticsearch snapshot repository or schedule. Before staging or
production enablement, configure snapshots to durable storage, verify a
restore into an isolated target, and obtain the relevant operational
approval. Fluent Bit captures application container logs, which may contain
sensitive data; applications must not write credentials or secrets to logs.
Kibana currently relies on the Elasticsearch `elastic` account, so restrict
network access and use that superuser only for initial validation; production
requires an approved identity/access design before broad access is granted.

### Dev-first rollout

1. In `k8s/dev/terraform/terraform.tfvars`, set `enable_efk = true`, retain the
   agreed dev sizing, and replace the Kibana hostname placeholder with a name
   under `ingress_domain_suffix` (by default
   `kibana.<ingress_domain_suffix>`). Confirm the selected ingress, DNS, and
   TLS inputs are correct. DNS records are not created by this Terraform
   configuration.
2. From the dev root, initialize the configured S3 backend, then run
   `terraform fmt -check`, `terraform validate`, and create a saved plan.
   Inspect that the plan is for the intended cluster and adds the ECK
   operator, Elasticsearch/Kibana resources, Fluent Bit, routing, and
   persistent volume claims. Review all changes before applying.
3. Apply only the reviewed saved plan. Then check readiness:

   ```sh
   kubectl -n logging get pods,pvc
   kubectl -n logging get elasticsearch,kibana
   ```

   Wait for Elasticsearch and Kibana to become healthy and Fluent Bit pods to
   be ready on the nodes. If pods are pending, inspect resource requests,
   StorageClass provisioning, and the Elasticsearch/Kibana operator events.
4. Retrieve the generated `elastic` password securely from the
   `elasticsearch-es-elastic-user` Secret in namespace `logging`; do not
   commit it, put it in tfvars, or paste it into tickets. Sign in at
   `https://<kibana_hostname>` and confirm expected indices and recent logs.
   Use the dev ingress only from networks authorized to reach its load
   balancer. To retrieve the password, run the following only in a trusted
   terminal and do not capture its output in logs or support tickets:

   ```sh
   kubectl -n logging get secret elasticsearch-es-elastic-user -o jsonpath='{.data.elastic}' | base64 --decode
   ```

5. Check `kubectl -n logging get daemonsets,pods,secrets` for Fluent Bit
   readiness and the generated `efk-fluent-bit-api-key` Secret. Inspect
   Fluent Bit pod logs and Elasticsearch health/indices for successful
   ingestion. Remember log content can be sensitive. Confirm old test data is
   subject to the 14-day ILM policy.
6. Observe dev storage, CPU, memory, ingest rate, and retention through a
   representative period. Address capacity or access issues before proposing
   another environment.

### Enabling staging or production later

After dev validation, agree on the environment-specific hostname, DNS and
TLS, resource and storage budgets, log sensitivity, retention, access
controls, snapshots, restore tests, and an operational owner. Change only
that environment's `enable_efk` to `true`, use its documented capacity, and
follow the same saved-plan review and apply process. Staging is three
Elasticsearch nodes × 50Gi; production is three × 100Gi. Do not copy dev
state, credentials, API keys, or log data into another environment.

Do not disable EFK or destroy its namespace as a cleanup shortcut. First
decide whether the indexed logs must be retained or restored elsewhere, take
and verify a snapshot if required, and review the plan's workload and
persistent-volume effects. The local Helm chart installs a restricted
Fluent Bit API key and retention policy through a Kubernetes hook Job; check
the `logging` namespace events and Elasticsearch health if the install or
upgrade does not complete.

## Review the plan carefully

Do not apply if the plan targets the wrong AWS account, cluster, region, or
state key. Check environment tags and understand every resource replacement
and deletion. In particular:

- The AWS Load Balancer Controller and EKS Pod Identity Agent may be enabled
  automatically as dependencies of ingress, Argo CD, or Route 53 DNS-01.
- Disabling add-ons or changing `ingress_controller` can remove live
  resources. Review KEDA changes especially carefully because its CRDs can
  contain live `ScaledObject` resources.
- The cluster, VPC, worker nodes, and application Deployments are managed
  outside these platform roots.
- The current ingress options do **not** attach to a network-owned shared
  NLB. Envoy, NGINX, and F5 NGINX request their own NLB; ALB uses the AWS Load
  Balancer Controller. A shared-NLB design requires implementation and
  testing before changing these settings. See the [Kubernetes architecture
  guide](k8s/README.md).

## Shared-NLB migration runbook

Use this procedure only after the network owner and the platform owner have
approved the target-routing design. This change removes AWS-created load
balancers; it does not create or attach a shared network load balancer
automatically.

### 1. Decide the routing contract

Before changing Terraform, record the following decisions in the change
ticket:

| Decision | Owner | Required value |
| --- | --- | --- |
| Environment selection | Network team | Listener port, SNI, or HTTP Layer 7 routing |
| Target type | Network team | Pod IP or node IP |
| Shared entry point | Network team | Private ALB or NLB, plus listener details |
| Target registration | Network team | Nodes, pods, or a central proxy |
| Target health check | Network team | HTTP or HTTPS path and port |
| TLS termination | Network team and certificate owner | Shared proxy, ingress, or ACM/ACM Private CA |
| Private DNS | DNS owner | One private hostname for each approved endpoint |
| Network authorization | Security/network team | CIDRs, security groups, Transit Gateway, VPN, and Direct Connect |
| Argo CD exposure | Platform owner | Keep private ALB for now or route it through the ingress |

A shared NLB cannot route HTTP by `Host` header. If the shared entry point is
an NLB, it must use separate listener ports, SNI, or a private ALB/L7 proxy in
front of the environment ingress.

### 2. Prepare the environment ingress

Keep the existing `LoadBalancer` value until target registration is ready:

```hcl
ingress_service_type = "LoadBalancer"
```

After the network team has a healthy shared-NLB target path, change the selected
ingress gateway to `ClusterIP`:

```hcl
ingress_service_type = "ClusterIP"
```

For this repository, `ClusterIP` is the preferred target mode because the
shared network entry point owns external traffic. `NodePort` is allowed for
node-IP target designs, but it requires node security-group and health-check
approval.

Supported combinations:

| Ingress | Shared-NLB Service | AWS Load Balancer Controller |
| --- | --- | --- |
| `envoy` | `ClusterIP` or `NodePort` | Disabled only after AWS-LBC resources are gone |
| `nginx` | `ClusterIP` or `NodePort` | Disabled only after AWS-LBC resources are gone |
| `f5-nginx` | `ClusterIP` or `NodePort` | Disabled only after AWS-LBC resources are gone |
| `alb` | AWS Load Balancer only | Required |
| `none` | No platform ingress | Required only for separate resources |

Do not use `TargetGroupBinding` alone as the target-registration method if the
goal is to remove AWS Load Balancer Controller. AWS Load Balancer Controller
owns and reconciles `TargetGroupBinding`.

### 3. Add the environment routes

Create or confirm these hostnames before exposing private operations:

```text
app.<environment>.<domain>
grafana.<environment>.<domain>
prometheus.<environment>.<domain>
jaeger.<environment>.<domain>
argocd.<environment>.<domain>
kibana.<environment>.<domain>
```

The public application hostname may be internet-facing. Operations hostnames
must be private and restricted to approved corporate networks.

For NGINX or F5 NGINX, routes remain Kubernetes `Ingress` resources. For
Envoy, routes remain Gateway API `HTTPRoute` resources. For ALB, AWS Load
Balancer Controller remains responsible for the route.

Do not publish private Grafana, Prometheus, Jaeger, Kibana, or Argo CD
hostnames in public DNS.

### 4. Move certificates

For public application traffic:

1. Keep a public Route 53 hosted zone for DNS-01 or an approved corporate
   certificate process.
2. Keep cert-manager enabled while DNS-01 certificates are required.
3. Confirm the certificate Secret is generated in the workload namespace.
4. Use staging Let's Encrypt certificates for validation before production.

For private operations traffic:

1. Use an approved corporate/private certificate or a permitted public
   certificate.
2. Terminate TLS at the ingress or the shared private ALB/proxy.
3. Keep private hostnames out of public DNS.
4. Confirm certificate trust from every approved network.

Do not put private keys or ACM certificate private material in Terraform
variables or Git.

### 5. Move Argo CD

The current Argo CD module creates an internal AWS ALB. Do not set
`enable_argocd = false` only to remove AWS Load Balancer Controller; this
destroys the environment's Argo CD deployment.

During migration, choose one of these safe states:

- **Temporary:** Keep `enable_argocd = true` and keep the internal ALB. This
  retains AWS Load Balancer Controller in the environment.
- **Shared ingress:** Disable the Argo CD ALB ingress in a future
  implementation and create an Ingress/HTTPRoute through the selected
  environment ingress instead. Then remove AWS Load Balancer Controller only
  when no remaining resource uses it.

Until the shared-ingress implementation is enabled, the documented Argo CD
cutover is not complete. Do not change both ingress and Argo CD in an
uncontrolled first apply.

### 6. Get the initial password

Run from an approved private workstation or cluster runner:

```sh
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 --decode
echo
```

Immediately after first login:

1. Change or rotate the admin password.
2. Configure SSO or OIDC.
3. Create least-privilege Argo CD roles.
4. Disable the initial admin account after SSO works.
5. Store break-glass credentials in the approved secrets system.

Never put the password in Terraform variables, state output, CI logs, support
tickets, or Git.

### 7. Apply one environment at a time

Back up state and run each environment from its own directory:

```sh
cd k8s/dev/terraform
terraform init -backend-config=backend.hcl
terraform plan -out="$HOME/dev.shared-nlb.tfplan"
terraform show -no-color "$HOME/dev.shared-nlb.tfplan" > "$HOME/dev.shared-nlb.plan.txt"
```

Review the plan for replacements or deletions. Confirm resources will remain
in the dev state and that no staging or production resource is targeted.

Apply only after network target health is confirmed:

```sh
terraform apply "$HOME/dev.shared-nlb.tfplan"
terraform output
```

Repeat separately for staging and production. Do not run multiple environment
roots concurrently.

### 8. Validate before DNS cutover

Check the ingress:

```sh
kubectl get pods -n f5-nginx-ingress
kubectl get pods -n ingress-nginx
kubectl get pods -n envoy-gateway-system
kubectl get service -A
kubectl get ingress -A
kubectl get httproute -A
kubectl get endpointslices -A
```

From an approved private network or private runner, test the backend by
internal Kubernetes DNS or by port forwarding first:

```sh
kubectl -n dev port-forward service/frontend 8080:80
curl --fail http://127.0.0.1:8080/
```

Validate target health and routing from the network team before changing DNS:

```text
1. Shared entry-point listener is healthy.
2. Environment target group reports healthy targets.
3. Target group routes to the ingress Gateway/Ingress controller.
4. Kubernetes Ingress/HTTPRoute selects the correct Service.
5. Service selects the correct pod endpoints.
6. Pod responds through its health endpoint.
```

Then test a private hostname only after private DNS is available:

```sh
curl --fail -I https://app.dev.example.com/
curl --fail -I https://grafana.dev.example.com/
curl --fail -I https://argocd.dev.example.com/
```

### 9. Remove AWS Load Balancer Controller safely

Only disable AWS Load Balancer Controller after all of these are true:

- The ingress `LoadBalancer` Service is no longer requested.
- No ALB Ingress resource remains.
- Argo CD is no longer using AWS-LBC-managed ALB ingress.
- No `TargetGroupBinding` or AWS-LBC-created resource remains in the state.
- The shared network entry point has healthy targets.
- Private DNS and TLS are validated.
- A rollback plan is ready.

Set one or more values only in the reviewed environment:

```hcl
ingress_service_type                  = "ClusterIP"
enable_aws_load_balancer_controller = false
```

The platform's derived dependency logic will also check Argo CD and ingress
selection. If `enable_argocd = true` or `ingress_controller = "alb"`, the AWS
Load Balancer Controller remains required.

For all environments, run `terraform plan` and inspect the
`enabled_addons` output before apply.

### 10. Rollback

If traffic becomes unavailable:

1. Stop further environment promotions.
2. Restore the previous Terraform variables or saved plan.
3. Restore `ingress_service_type = "LoadBalancer"` if direct AWS ingress was the
   previous configuration.
4. Restore AWS Load Balancer Controller if ALB or direct NLB resources are
   enabled.
5. Restore private DNS or the central proxy rule.
6. Re-run `terraform plan`, confirm it matches the rollback intent, and apply.
7. Verify pods, Services, endpoints, ingress/HTTPRoutes, load balancers, DNS,
   and HTTPS.

Do not restore an old configuration by manually deleting AWS or Kubernetes
resources outside Terraform. Restore ownership through the environment
Terraform state and then reconcile.

## State and migration procedures

### Moving existing state to S3

The S3 backend examples use separate keys, encryption, and S3 lock files.
The approved bucket must already exist in the region configured in
`backend.hcl`. Enable bucket versioning and configure environment-scoped IAM
access to each environment's state object and lock file before initializing.
The dev, staging, and production backend examples use different keys
(`dev/terraform.tfstate`, `staging/terraform.tfstate`, and
`production/terraform.tfstate`) so their state stays isolated.

For dev's existing local state, back up `terraform.tfstate` securely before
changing backends. State can contain sensitive values; keep the backup
outside the repository in a protected location. Confirm the
`dev/terraform.tfstate` destination key is empty. From
`k8s/dev/terraform/`, run:

```sh
cp terraform.tfstate "$HOME/dev-terraform.tfstate.backup"
terraform init -migrate-state -backend-config=backend.hcl
```

Confirm the migration when prompted, then verify it with `terraform state
list`. Never migrate one environment's state into another environment's key.
For staging or production, if a local state is being migrated, follow the
same backup and empty-destination precautions using that environment's state
file and backend key. For a new root with no existing state, use
`terraform init -backend-config=backend.hcl` instead. Do not use
`-migrate-state` as a routine initialization option.

### One-time dev resource-address migration

The dev configuration moved several resources from root-level addresses into
`module.platform`. Only do this if `terraform state list` shows an old address
that still needs to be managed at the corresponding new address. Back up the
dev state securely first, skip absent old addresses and destinations already
in use, and run these commands from `k8s/dev/terraform/`:

```sh
terraform state mv 'aws_eks_addon.pod_identity_agent' 'module.platform.module.pod_identity_agent[0].aws_eks_addon.this'
terraform state mv 'aws_iam_policy.aws_load_balancer_controller' 'module.platform.module.aws_load_balancer_controller[0].aws_iam_policy.this'
terraform state mv 'aws_iam_role.aws_load_balancer_controller' 'module.platform.module.aws_load_balancer_controller[0].aws_iam_role.this'
terraform state mv 'aws_iam_role_policy_attachment.aws_load_balancer_controller' 'module.platform.module.aws_load_balancer_controller[0].aws_iam_role_policy_attachment.this'
terraform state mv 'aws_eks_pod_identity_association.aws_load_balancer_controller' 'module.platform.module.aws_load_balancer_controller[0].aws_eks_pod_identity_association.this'
terraform state mv 'helm_release.aws_load_balancer_controller' 'module.platform.module.aws_load_balancer_controller[0].helm_release.this'
terraform state mv 'kubernetes_namespace.keda' 'module.platform.module.keda[0].kubernetes_namespace.this'
terraform state mv 'helm_release.keda' 'module.platform.module.keda[0].helm_release.this'
```

The destination module must be enabled in the dev configuration, and the
resource must remain owned by this root. Run `terraform plan` after the moves.
Do not apply if the plan unexpectedly replaces live add-ons or ingress
resources.

The optional `k8s/dev/terraform/ingress-dns01/` directory is a separate
standalone dev root with its own local state. Use it instead of the main dev
ingress path, not alongside it, if both would manage the same ingress,
cert-manager, or Pod Identity resources.

Terraform's `.terraform/` directory and `modules/modules.json` are generated
local initialization files. They are not Terraform state and should not be
edited or committed.

## ECR operations

ECR repositories and the image-publisher role are managed from `Ecr-Repo/`.
Supply an approved `cost_center`, initialize, validate, and review the plan
before applying. Images use immutable release tags; do not overwrite or retag
an existing image. The source workflow's publisher role is separate from
environment deployment roles.

Related operational docs:

- [ECR setup](Ecr-Repo/README.md)
- [Kubernetes architecture](k8s/README.md)
- [Dev environment](k8s/dev/README.md)
- [Staging environment](k8s/staging/README.md)
- [Production environment](k8s/production/README.md)
- [Source deployment runbook](https://github.com/qzee-dev/fintech-platform/blob/main/docs/DEPLOYMENT.md)
- [GitOps manifest runbook](https://github.com/qzee-dev/fintech-enterprise-gitops-manifest/blob/main/RUNBOOK.md)
