resource "kubernetes_namespace" "argocd" {
  metadata {
    name = "argocd"

    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      environment                    = var.environment
      owner                          = var.owner
      "cost-center"                  = var.cost_center
    }
  }

  resource "kubernetes_manifest" "argocd_server_certificate" {
    manifest = {
      apiVersion = "cert-manager.io/v1"
      kind       = "Certificate"
      metadata = {
        name      = "argocd-server"
        namespace = kubernetes_namespace.argocd.metadata[0].name
      }
      spec = {
        secretName = "argocd-server-tls"
        issuerRef = {
          name = var.certificate_cluster_issuer
          kind = "ClusterIssuer"
        }
        dnsNames = [var.argocd_domain]
      }
    }

    depends_on = [kubernetes_namespace.argocd]
  }
}

resource "helm_release" "argocd" {
  name       = "argocd"
  namespace  = kubernetes_namespace.argocd.metadata[0].name
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.argocd_chart_version

  create_namespace = false

  values = [
    templatefile("${path.module}/argocd-values.yaml.tftpl", {
      argocd_domain = var.argocd_domain
    })
  ]

  depends_on = [
    kubernetes_namespace.argocd,
    kubernetes_manifest.argocd_server_certificate,
  ]
}
