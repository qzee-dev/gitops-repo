variable "environment" {
  type    = string
  default = "production"
}

variable "aws_region" {
  type = string
}

variable "cluster_name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "owner" {
  type    = string
  default = "qzee-dev"
}

variable "cost_center" {
  type = string
}

variable "project_name" {
  type    = string
  default = "fintech-platform"
}

variable "app_namespace" {
  type    = string
  default = "production"
}

variable "enable_pod_identity_agent" {
  type    = bool
  default = false
}


variable "enable_aws_load_balancer_controller" {
  type    = bool
  default = false
}

variable "aws_load_balancer_controller_chart_version" {
  type    = string
  default = "1.13.4"
}

variable "enable_keda" {
  type    = bool
  default = true
}

variable "keda_chart_version" {
  type    = string
  default = "2.21.0"
}

variable "enable_cert_manager" {
  type    = bool
  default = true
}

variable "cert_manager_chart_version" {
  type    = string
  default = "1.17.2"
}

variable "enable_route53_dns01" {
  type    = bool
  default = true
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


variable "enable_frontend" {
  type    = bool
  default = true
}

variable "frontend_image" {
  type    = string
  default = "nginx:1.29.2-alpine"
}

variable "frontend_replicas" {
  type    = number
  default = 2
}

variable "ingress_controller" {
  type    = string
  default = "envoy"

  validation {
    condition     = contains(["none", "envoy", "nginx", "f5-nginx", "alb"], var.ingress_controller)
    error_message = "ingress_controller must be none, envoy, nginx, f5-nginx, or alb."
  }
}

variable "ingress_domain_suffix" {
  type    = string
  default = ""
}

variable "application_hostname" {
  description = "Optional explicit public application hostname"
  type        = string
  default     = null
  nullable    = true
}

variable "api_hostname" {
  description = "Optional explicit public API Gateway hostname"
  type        = string
  default     = null
  nullable    = true
}

variable "grafana_hostname" {
  description = "Optional explicit private Grafana hostname"
  type        = string
  default     = null
  nullable    = true
}

variable "prometheus_hostname" {
  description = "Optional explicit private Prometheus hostname"
  type        = string
  default     = null
  nullable    = true
}

variable "kibana_hostname" {
  description = "Optional explicit private Kibana hostname"
  type        = string
  default     = null
  nullable    = true
}

variable "ingress_load_balancer_scheme" {
  type    = string
  default = "internal"

  validation {
    condition     = contains(["internal", "internet-facing"], var.ingress_load_balancer_scheme)
    error_message = "ingress_load_balancer_scheme must be internal or internet-facing."
  }
}

variable "ingress_service_type" {
  description = "Ingress gateway Service type; ClusterIP or NodePort for a network-owned shared NLB"
  type        = string
  default     = "LoadBalancer"

  validation {
    condition     = contains(["LoadBalancer", "ClusterIP", "NodePort"], var.ingress_service_type)
    error_message = "ingress_service_type must be LoadBalancer, ClusterIP, or NodePort."
  }
}

variable "ingress_alb_certificate_arn" {
  type    = string
  default = ""
}

variable "enable_argocd" {
  type    = bool
  default = true
}

variable "argocd_domain" {
  type    = string
  default = ""
}

