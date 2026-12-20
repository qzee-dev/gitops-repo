locals {
  common_tags = {
    Owner       = var.owner
    ManagedBy   = "Terraform"
    Environment = var.environment
    CostCenter  = var.cost_center
    Project     = var.project_name
  }


  ingress_requires_aws_load_balancer = var.ingress_controller == "alb" || (
    var.ingress_controller != "none" && var.ingress_service_type == "LoadBalancer"
  )

  application_hostname = length(trimspace(coalesce(var.application_hostname, ""))) > 0 ? trimspace(coalesce(var.application_hostname, "")) : "app.${var.ingress_domain_suffix}"
  api_hostname         = length(trimspace(coalesce(var.api_hostname, ""))) > 0 ? trimspace(coalesce(var.api_hostname, "")) : "api.${var.ingress_domain_suffix}"
  grafana_hostname     = length(trimspace(coalesce(var.grafana_hostname, ""))) > 0 ? trimspace(coalesce(var.grafana_hostname, "")) : "grafana.${var.ingress_domain_suffix}"
  prometheus_hostname  = length(trimspace(coalesce(var.prometheus_hostname, ""))) > 0 ? trimspace(coalesce(var.prometheus_hostname, "")) : "prometheus.${var.ingress_domain_suffix}"
  kibana_hostname      = length(trimspace(coalesce(var.kibana_hostname, ""))) > 0 ? trimspace(coalesce(var.kibana_hostname, "")) : "kibana.${var.ingress_domain_suffix}"

  needs_aws_load_balancer_controller = var.enable_aws_load_balancer_controller ||
    (var.enable_argocd && var.ingress_controller == "alb") ||
    local.ingress_requires_aws_load_balancer
  needs_pod_identity_agent           = var.enable_pod_identity_agent || local.needs_aws_load_balancer_controller || var.enable_route53_dns01
}
