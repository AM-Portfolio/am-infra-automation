# n8n runtime prerequisites on am-prod-apps (Helm workload owned by Argo n8n-prod).
# Secret n8n-secrets must be copied from the former platform/infra NS with the SAME
# N8N_ENCRYPTION_KEY — do not regenerate. Seed via kubectl or terraform import.

resource "kubernetes_namespace" "n8n" {
  metadata {
    name = "n8n"
    labels = {
      environment = local.env
      managed-by  = "terraform"
      role        = "n8n"
    }
  }

  depends_on = [module.cluster, null_resource.kubeconfig_asrax]
}

# NodePort for infra Traefik cross-cluster bridge (n8n.asrax.in → apps :30567).
resource "kubernetes_service_v1" "n8n_nodeport" {
  metadata {
    name      = "n8n-nodeport"
    namespace = kubernetes_namespace.n8n.metadata[0].name
    labels    = { app = "n8n" }
  }
  spec {
    type = "NodePort"
    selector = {
      "app.kubernetes.io/name"      = "n8n"
      "app.kubernetes.io/instance"  = "n8n"
      "app.kubernetes.io/component" = "main"
    }
    port {
      name        = "http"
      port        = 5678
      target_port = 5678
      node_port   = 30567
    }
  }

  depends_on = [kubernetes_namespace.n8n]
}

output "n8n_namespace" {
  value = kubernetes_namespace.n8n.metadata[0].name
}

output "n8n_node_port" {
  value = 30567
}
