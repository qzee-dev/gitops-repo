variable "environment" {
  type = string
}

variable "cluster_name" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "app_namespace" {
  type = string
}

variable "domain_suffix" {
  type = string
}

variable "application_hostname" {
  type    = string
  default = ""
}

variable "api_hostname" {
  type    = string
  default = ""
}

variable "grafana_hostname" {
  type = string
}

variable "prometheus_hostname" {
  type = string
}

variable "load_balancer_scheme" {
  type = string
}

variable "route53_zone_id" {
  type    = string
  default = ""
}

variable "acme_email" {
  type    = string
  default = ""
}

variable "acme_server" {
  type    = string
  default = "https://acme-staging-v02.api.letsencrypt.org/directory"
}

variable "enable_tls" {
  type = bool
}

variable "frontend_enabled" {
  type = bool
}

variable "monitoring_enabled" {
  type = bool
}

variable "logging_enabled" {
  type = bool
}

variable "kibana_hostname" {
  type = string
}

variable "argocd_enabled" {
  type    = bool
  default = false
}

variable "argocd_hostname" {
  type    = string
  default = ""
}

variable "f5_nginx_ingress_chart_version" {
  type    = string
  default = "0.18.1"
}

variable "ingress_service_type" {
  type    = string
  default = "LoadBalancer"

  validation {
    condition     = contains(["LoadBalancer", "ClusterIP", "NodePort"], var.ingress_service_type)
    error_message = "ingress_service_type must be LoadBalancer, ClusterIP, or NodePort."
  }
}
