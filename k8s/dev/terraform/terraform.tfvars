# Existing dev infrastructure and required FinOps value.
aws_region   = "us-east-1"
cluster_name = "REPLACE_WITH_DEV_EKS_CLUSTER_NAME"
vpc_id       = "REPLACE_WITH_DEV_VPC_ID"
cost_center  = "REPLACE_WITH_APPROVED_COST_CENTER"

# Environment identity and resource ownership.
environment   = "dev"
owner         = "qzee-dev"
project_name  = "fintech-platform"
app_namespace = "dev"

# Add-ons. The AWS Load Balancer Controller and Pod Identity Agent are also
# required automatically by the selected ingress and Route 53 DNS-01 setup.
enable_pod_identity_agent                  = true
enable_aws_load_balancer_controller        = true
aws_load_balancer_controller_chart_version = "1.13.4"
enable_keda                                = true
keda_chart_version                         = "2.21.0"
enable_cert_manager                        = true
cert_manager_chart_version                 = "1.17.2"
enable_route53_dns01                       = true
route53_zone_id                            = "REPLACE_WITH_DEV_ROUTE53_ZONE_ID"
acme_email                                 = "operations@example.com"
acme_server                                = "https://acme-staging-v02.api.letsencrypt.org/directory"
enable_frontend                            = true
frontend_image                             = "nginx:1.29.2-alpine"
frontend_replicas                          = 2

# Dev ingress.
ingress_controller           = "f5-nginx"
ingress_domain_suffix        = "dev.example.com"
# Optional explicit hostnames. Null keeps the suffix-derived names.
application_hostname         = null
grafana_hostname             = null
prometheus_hostname          = null
kibana_hostname              = null
ingress_load_balancer_scheme = "internal"
ingress_alb_certificate_arn  = ""
# Default: keep AWS-managed load balancers.
# Shared-NLB migration: set "ClusterIP" or "NodePort" only after the network
# owner has implemented target registration and routing.
ingress_service_type = "LoadBalancer"

# Dev application deployments use the manual release workflow, not Argo CD.
enable_argocd              = false
argocd_domain              = "argocd.dev.example.com"

