# Kubernetes configuration wiring

This document explains how every Terraform root, module, Helm release,
Kubernetes resource, and environment setting under `gitops-repo/k8s/` is
connected.

## 1. Repository map

```text
k8s/
├── dev/terraform/
│   ├── main.tf                     Calls modules/platform
│   ├── variable.tf                 Dev inputs
│   ├── terraform.tfvars            Current dev values
│   ├── provider.tf                 AWS, EKS, Helm, Kubernetes providers
│   ├── data.tf                     Reads the existing cluster and AWS account
│   ├── output.tf                   Cluster and enabled-add-on outputs
│   ├── backend.hcl.example         Dev S3 state key
│   └── ingress-dns01/              Separate alternative dev root
├── staging/terraform/
│   ├── main.tf                     Calls modules/platform
│   ├── variables.tf                Staging inputs
│   ├── terraform.tfvars.example    Staging configuration template
│   └── backend.hcl.example         Staging S3 state key
├── production/terraform/
│   ├── main.tf                     Calls modules/platform
│   ├── variables.tf                Production inputs
│   ├── terraform.tfvars.example    Production configuration template
│   └── backend.hcl.example         Production S3 state key
└── modules/
    ├── platform/                   Composition and dependency layer
    ├── addons/                     Pod Identity, AWS LBC, cert-manager, KEDA,
    │                               and frontend add-ons
    ├── envoy-gateway/              Envoy Gateway and route Helm release
    ├── ingress-nginx/              Community NGINX and routes
    ├── f5-nginx-ingress/           F5 NGINX and routes
    ├── aws-alb-controller/         AWS ALB ingress routes
    ├── argocd-platform/            Argo CD namespace, Helm release, and IAM
    └── charts/                     Local frontend and routes Helm charts
```

## 2. Complete wiring

```mermaid
flowchart TD
    DevVars["dev terraform.tfvars"] --> DevRoot["dev/terraform/main.tf"]
    StageVars["staging tfvars example"] --> StageRoot["staging/terraform/main.tf"]
    ProdVars["production tfvars example"] --> ProdRoot["production/terraform/main.tf"]

    DevRoot --> Platform["modules/platform"]
    StageRoot --> Platform
    ProdRoot --> Platform

    Platform --> Validate["Configuration preconditions"]
    Platform --> PodIdentity["Pod Identity Agent"]
    Platform --> AWSPod["AWS Load Balancer Controller"]
    Platform --> KEDA["KEDA"]
    Platform --> Cert["cert-manager"]
    Platform --> Frontend["Frontend Helm chart"]
    Platform --> Argo["Argo CD module"]
    Platform --> Envoy["Envoy Gateway module"]
    Platform --> Nginx["Community NGINX module"]
    Platform --> F5["F5 NGINX module"]
    Platform --> ALB["AWS ALB route module"]

    Validate --> ExistingEKS["Existing EKS cluster"]
    PodIdentity --> ExistingEKS
    AWSPod --> ExistingEKS
    KEDA --> ExistingEKS
    Cert --> ExistingEKS
    Frontend --> ExistingEKS
    Argo --> ExistingEKS
    Envoy --> ExistingEKS
    Nginx --> ExistingEKS
    F5 --> ExistingEKS
    ALB --> ExistingEKS

    Frontend --> FrontendChart["Deployment + ClusterIP Service"]
    Envoy --> EnvoyResources["GatewayClass + Gateway + HTTPRoutes"]
    Nginx --> NginxResources["Ingress resources"]
    F5 --> F5Resources["Ingress resources"]
    ALB --> ALBResources["AWS ALB Ingress resources"]
```

Each environment root passes its own inputs to `modules/platform`. The platform
root is a composition layer only: it does not create a state boundary. Each
environment root owns every child resource in that environment's state.

## 3. Environment roots

| Item | Development | Staging | Production |
|---|---|---|---|
| Terraform directory | `k8s/dev/terraform` | `k8s/staging/terraform` | `k8s/production/terraform` |
| S3 state key | `dev/terraform.tfstate` | `staging/terraform.tfstate` | `production/terraform.tfstate` |
| Default ingress | `f5-nginx` | `alb` | `envoy` |
| Default Argo CD | Disabled | Enabled | Enabled |
| Application delivery | Manual digest workflow | Enterprise GitOps | Enterprise GitOps |
| Frontend namespace | `dev` | `staging` | `production` |
| AWS observability ownership | Outside this Terraform root | Outside this Terraform root | Outside this Terraform root |

Never initialize one environment using another environment's backend key.

## 4. Provider wiring

Every main environment provider uses AWS authentication and reads an existing
EKS cluster.

- AWS provider region: `var.aws_region`
- Existing cluster lookup: `aws_eks_cluster.this`
- Kubernetes authentication: `aws eks get-token`
- Helm authentication: the same EKS token command
- AWS default tags: `Owner`, `ManagedBy`, `Environment`, `CostCenter`, and
  `Project`

Required Terraform provider versions are:

- Terraform `>= 1.10.0`
- AWS `~> 6.0`
- Helm `~> 2.12`
- Kubernetes `~> 2.30`

The dev root adds a current AWS account data source and cluster endpoint
outputs.

## 5. Platform input wiring

These common values flow from each environment root to `modules/platform`:

| Input | Purpose |
|---|---|
| `environment` | Namespace and resource environment label |
| `cluster_name` | Existing EKS cluster name |
| `aws_region` | AWS region |
| `vpc_id` | Existing cluster VPC |
| `owner` | AWS and Kubernetes owner label |
| `cost_center` | Finance cost-center tag |
| `project_name` | Project label |
| `app_namespace` | Frontend workload namespace |

### Add-on inputs

| Input | Default behavior |
|---|---|
| `enable_pod_identity_agent` | May be enabled directly |
| `enable_aws_load_balancer_controller` | May be enabled directly |
| `aws_load_balancer_controller_chart_version` | Pinned AWS chart |
| `enable_keda` | Controls KEDA namespace and Helm release |
| `keda_chart_version` | Pinned KEDA chart |
| `enable_cert_manager` | Controls cert-manager and CRDs |
| `cert_manager_chart_version` | Pinned cert-manager chart |
| `enable_route53_dns01` | Creates Route 53 role and Pod Identity association |
| `route53_zone_id` | Public hosted zone for DNS-01 validation |
| `acme_email` | ACME account notification email |
| `acme_server` | Certificate authority endpoint |
| `enable_frontend` | Controls frontend Deployment and Service |
| `frontend_image` | Frontend container image |
| `frontend_replicas` | Frontend replica count |

### Ingress inputs

| Input | Allowed values / purpose |
|---|---|
| `ingress_controller` | `none`, `envoy`, `nginx`, `f5-nginx`, or `alb` |
| `ingress_domain_suffix` | Base DNS suffix |
| `ingress_load_balancer_scheme` | `internal` or `internet-facing` |
| `ingress_service_type` | `LoadBalancer`, `ClusterIP`, or `NodePort` |
| `ingress_alb_certificate_arn` | ACM certificate ARN for ALB ingress |

The platform supports explicit hostname overrides and otherwise derives these
hostnames:

- `app.<ingress_domain_suffix>`
- `grafana.<ingress_domain_suffix>`
- `prometheus.<ingress_domain_suffix>`
- `kibana.<ingress_domain_suffix>`

Set the optional variables in an environment tfvars file for separate public
and private DNS:

```hcl
application_hostname = "app.example.com"
grafana_hostname     = "grafana.internal.example.com"
prometheus_hostname  = "prometheus.internal.example.com"
kibana_hostname      = "kibana.internal.example.com"
```

Use `null` or omit a variable to retain the suffix-derived fallback. The
platform passes these resolved hostnames to Envoy, NGINX, F5 NGINX, and ALB
modules. Monitoring and logging routes remain disabled by the current platform
call.

### Argo CD inputs

| Input | Purpose |
|---|---|
| `enable_argocd` | Creates the Argo CD namespace and Helm release |
| `argocd_domain` | Private Argo CD DNS hostname |
| `argocd_domain` | Private DNS hostname for the F5 NGINX ingress |

The Argo CD Helm template creates a `f5-nginx` ingress, terminates the public
side of the connection with the cert-manager DNS-01 certificate, and proxies
to the Argo CD server over HTTPS. It preserves two server and repository-server
replicas.

## 6. Configuration preconditions

The platform stops Terraform if these combinations are invalid:

1. Route 53 DNS-01 is enabled but cert-manager, hosted-zone ID, or ACME email
   is missing.
2. An ingress is selected but `ingress_domain_suffix` is empty.
3. `ingress_controller = "alb"` but an ACM certificate ARN is missing.
4. Argo CD is enabled but F5 NGINX, internal LoadBalancer ingress,
   cert-manager, or Route 53 DNS-01 is not configured.
5. `ingress_controller = "alb"` does not use `ingress_service_type =
   "LoadBalancer"`.

## 7. Derived add-on dependencies

The platform dependency logic is defined in
`modules/platform/locals.tf`.

AWS Load Balancer Controller is needed when:

- `enable_aws_load_balancer_controller = true`, or
- `enable_argocd = true`, or
- ingress is `alb`, or
- another ingress is selected while `ingress_service_type = "LoadBalancer"`

Pod Identity Agent is needed when:

- `enable_pod_identity_agent = true`, or
- AWS Load Balancer Controller is needed, or
- Route 53 DNS-01 is enabled

This derived behavior means turning one standalone flag off does not remove a
required dependency while Argo CD or AWS-created ingress still uses it.

## 8. Module resource map

### Pod Identity Agent

Creates the `eks-pod-identity-agent` managed EKS add-on.

### AWS Load Balancer Controller

Creates:

- IAM policy
- IAM role trusted by EKS Pod Identity
- Role policy attachment
- Pod Identity association for `kube-system/aws-load-balancer-controller`
- AWS Load Balancer Controller Helm release

### cert-manager

Creates:

- Optional Route 53 IAM role
- Optional Route 53 change/list/get policy
- Optional cert-manager Pod Identity association
- cert-manager Helm release with CRDs
- ClusterIssuer and certificates through the route chart

### KEDA

Creates:

- `keda` namespace
- KEDA Helm release
- CRD installation

The Helm release has `prevent_destroy` because KEDA CRDs may contain live
application `ScaledObject` resources.

### Frontend

Deploys the local `modules/charts/frontend` Helm chart:

- `Deployment/frontend`
- `Service/frontend`, type `ClusterIP`
- Default image `nginx:1.29.2-alpine`
- Default 2 replicas

The frontend Service is separate from the ingress gateway and is used as the
route backend.

### Envoy Gateway

Creates:

- Envoy Gateway Helm release
- `GatewayClass/envoy`
- `EnvoyProxy` configuration
- `Gateway/edge`
- `HTTPRoute/frontend`
- Optional HTTP-to-HTTPS redirect
- Optional wildcard certificate

`Gateway/edge` uses port 80 and optionally port 443. The Envoy proxy Service
type follows `ingress_service_type`.

### Community NGINX

Creates:

- community ingress-nginx Helm release
- `IngressClass/nginx`
- frontend and optional monitoring/logging Ingress resources
- TLS certificate resources when enabled

The controller Service follows `ingress_service_type`.

### F5 NGINX

Creates:

- F5 ingress-nginx Helm release
- `IngressClass/f5-nginx`
- frontend and optional monitoring/logging Ingress resources
- TLS certificate resources when enabled

The controller Service follows `ingress_service_type`.

### AWS ALB Controller routes

Creates ALB `Ingress` resources. It always requires AWS Load Balancer
Controller. The application route uses:

- ingress class `alb`
- ACM certificate ARN
- internal or internet-facing scheme
- IP target type
- HTTPS listener and HTTP redirect

### Argo CD

Creates:

- `argocd` namespace
- Argo CD Helm release
- F5 NGINX Kubernetes ingress
- cert-manager `Certificate` using the existing DNS-01 `ClusterIssuer`
- network policy
- internal HTTPS endpoint

Argo CD does not use the selected application ingress module.

## 9. Kubernetes route resources

The local `modules/charts/routes` chart receives one selected controller and
creates only the matching resource type.

| Controller | Resource |
|---|---|
| `envoy` | `GatewayClass`, `Gateway`, `HTTPRoute` |
| `nginx` | Kubernetes `Ingress` |
| `f5-nginx` | Kubernetes `Ingress` |
| `alb` | AWS-LBC-managed Kubernetes `Ingress` |
| `none` | No ingress module or route resources |

The frontend route sends `/` to:

- Service: `frontend`
- Namespace: environment application namespace
- Port: `80`

## 10. TLS wiring

For cert-manager with DNS-01:

1. The Pod Identity role may query and change TXT records in Route 53.
2. cert-manager receives a certificate-issuer role association.
3. The routes chart creates `letsencrypt-dns01`.
4. The chart creates the appropriate certificate Secret.
5. Envoy, NGINX, or F5 NGINX references that Secret.

Certificates are staged with the staging Let's Encrypt server until the
operator changes `acme_server` to a production certificate authority.

ALB certificates do not use cert-manager. They use `ingress_alb_certificate_arn`
from ACM.

Argo CD uses the `letsencrypt-dns01` ClusterIssuer for a
`argocd-server-tls` Kubernetes Secret and is exposed only by the existing
internal F5 NGINX LoadBalancer.

## 11. Shared-NLB state

The existing repository still has AWS-managed load-balancer behavior:

- Envoy, community NGINX, and F5 NGINX: AWS NLB through a `LoadBalancer`
  Service
- ALB: AWS Application Load Balancer through AWS Load Balancer Controller
- Argo CD: internal F5 NGINX Ingress

`ingress_service_type = "ClusterIP"` or `"NodePort"` removes a new AWS NLB
Service for Envoy, NGINX, and F5 NGINX, but it does not create or attach the
network-owned shared NLB. Target registration must be implemented by the
network team.

The staging and production environment roots now expose
`ingress_service_type`, defaulting to `LoadBalancer`. Development has the same
option. The safe default preserves existing behavior.

For the cutover procedure, use
[SHARED_NLB_IMPLEMENTATION_RUNBOOK.md](SHARED_NLB_IMPLEMENTATION_RUNBOOK.md).

## 12. Standalone dev DNS-01 root

`k8s/dev/terraform/ingress-dns01/` is an independent Terraform root. It is not
called by `modules/platform`.

It creates:

- cert-manager Route 53 IAM role
- cert-manager Route 53 IAM policy
- cert-manager Pod Identity association
- community ingress-nginx Helm release
- cert-manager Helm release

It owns an independent Terraform state. It must not run at the same time as
the main dev platform root when both would manage cert-manager or ingress.
Use it only as an alternative dev implementation.

## 13. State ownership

| Resource ownership | Owner |
|---|---|
| EKS cluster, VPC, worker nodes | AWS landing-zone Terraform |
| Environment add-ons and ingress | This environment Terraform root |
| Terraform state | S3 key for that environment |
| Route 53 public DNS records | DNS owner |
| Shared private entry point | Network owner |
| Target registration | Network owner or approved automation |
| Application workloads | Application or GitOps deployment process |
| Observability workloads | GitOps manifest repository |
| Private operations DNS | DNS/network owner |

## 14. Safe operating sequence

1. Copy `backend.hcl.example` to `backend.hcl`.
2. Set the environment-specific S3 key.
3. Set actual cluster, VPC, cost-center, domain, and certificate values.
4. Review the current ingress and Argo CD settings.
5. Run `terraform init -backend-config=backend.hcl`.
6. Run `terraform fmt -check`.
7. Run `terraform validate`.
8. Run `terraform plan -var-file=terraform.tfvars`.
9. Review resource removals carefully.
10. Apply only after the change is approved.

## 15. Resources intentionally not created

This repository does not create:

- AWS accounts
- VPCs or subnets
- EKS clusters
- worker nodes
- Route 53 hosted zones
- private DNS records
- public DNS records
- the shared NLB
- shared-NLB listeners or target groups
- application database resources
- observability resources
- application container images
