# Same Phase 2 Edge-first pattern as dev. Do not terraform apply this folder on the laptop.

locals {
  env    = "prod"
  domain = "asrax.in"
}

resource "terraform_data" "env_folder_guard" {
  input = local.env
  lifecycle {
    precondition {
      condition     = local.env == "prod"
      error_message = "kind-fleet/prod/edge must set local.env = \"prod\". Do not apply prod edge on the laptop."
    }
  }
}

variable "tunnel_id" {
  type    = string
  default = ""
}

variable "cloudflare_api_token" {
  type      = string
  sensitive = true
  default   = ""
}

variable "cloudflare_account_id" {
  type      = string
  sensitive = true
  default   = ""
}

variable "kubeapi_kind_api_origin" {
  description = "Tunnel origin for kubeapi-prod.asrax.in — HTTP kubeapi-proxy on am-prod-apps (not 127.0.0.1 / direct kube HTTPS)."
  type        = string
  default     = "http://kubeapi-proxy.infra.svc.cluster.local:80"
}

variable "kubeapi_http_host_header" {
  type    = string
  default = "kubernetes.default.svc"
}

variable "enable_kubeapi_ingress" {
  type    = bool
  default = true
}

provider "kubernetes" {
  config_path    = "/data/am-state/kubeconfig.am-prod-infra.yaml"
  config_context = "kind-am-prod-infra"
}

provider "helm" {
  kubernetes {
    config_path    = "/data/am-state/kubeconfig.am-prod-infra.yaml"
    config_context = "kind-am-prod-infra"
  }
}

provider "kubectl" {
  config_path      = "/data/am-state/kubeconfig.am-prod-infra.yaml"
  config_context   = "kind-am-prod-infra"
  load_config_file = true
}

provider "cloudflare" {
  api_token = var.cloudflare_api_token
}

module "edge" {
  source                = "../../../modules/core/edge"
  environment           = local.env
  root_domain           = local.domain
  namespace             = "infra"
  tunnel_id             = var.tunnel_id
  cloudflare_account_id = var.cloudflare_account_id
  # nonsensitive: boolean gate only — token/account stay sensitive on the provider
  manage_cloudflare     = nonsensitive(var.tunnel_id != "" && var.cloudflare_api_token != "" && var.cloudflare_account_id != "")
  # Prod uses bare product hosts (vault.asrax.in, …). Do NOT list grafana/loki/prometheus —
  # those are the shared obs hub (laptop interim → VPS2), owned by the Grafana host tunnel only.
  https_names = [
    "qa",
    "vault",
    "minio",
    "s3",
    "influx",
    "traefik",
    "pgadmin",
    "mongo-express",
    "kafka-ui",
    "redis-ui",
    "auth",
    "argocd",
    "temporal",
    "lago",
    "n8n",
    "growthbook",
    "openproject",
    "litellm",
    "langfuse",
    "novu",
    "bytebase",
    "data",
    # Product UIs on apps Traefik (via apps-traefik-bridge on infra)
    "am",
    "corp",
    "asrax",
  ]
  bare_https_names = []
  # Apex company profile (same asrax-ui as asrax.asrax.in)
  extra_fqdns = ["asrax.in"]
  # DNS for these hosts is owned by terraform/kind-fleet/prod/cloudflare-lb (DR primary / Contabo fallback).
  # Tunnel ingress still includes them via https_names / extra_fqdns.
  skip_dns_names = [
    "vault",
    "minio",
    "s3",
    "influx",
    "traefik",
    "pgadmin",
    "mongo-express",
    "kafka-ui",
    "redis-ui",
    "auth",
    "argocd",
    "temporal",
    "lago",
    "n8n",
    "growthbook",
    "openproject",
    "litellm",
    "langfuse",
    "novu",
    "bytebase",
    "data",
    "am",
    "corp",
    "asrax",
    "asrax.in",
  ]
  # Additive Kind API hostname (DNS owned by kind-fleet/prod/argo-kubeapi).
  extra_origin_ingress = var.enable_kubeapi_ingress && var.kubeapi_kind_api_origin != "" ? {
    "kubeapi-prod.asrax.in" = var.kubeapi_kind_api_origin
  } : {}
  extra_origin_http_host_header = var.enable_kubeapi_ingress && var.kubeapi_kind_api_origin != "" ? {
    "kubeapi-prod.asrax.in" = var.kubeapi_http_host_header
  } : {}
}

output "traefik_origin" { value = module.edge.traefik_origin }
output "https_fqdn" { value = module.edge.https_fqdn }
