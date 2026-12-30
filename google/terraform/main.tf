terraform {
  required_version = ">= 1.5"
  required_providers {
    google = { source = "hashicorp/google", version = ">= 6.0" }
  }
}

variable "project_id" {
  description = "Google Cloud project used for the optional Vertex AI Search / Places tests."
  type        = string
}

variable "region" {
  description = "Region of Cloud Run and Artifact Registry."
  type        = string
  default     = "europe-west8"
}

variable "image" {
  description = "Container image of the grounding service. Empty = do not deploy the service yet."
  type        = string
  default     = ""
}

variable "kafka_bootstrap" {
  type    = string
  default = ""
}

variable "kafka_api_key" {
  type      = string
  default   = ""
  sensitive = true
}

variable "kafka_api_secret" {
  type      = string
  default   = ""
  sensitive = true
}

variable "vpc_egress" {
  description = "Route the service egress through a VPC with Private Google Access (Direct VPC egress). Optional, see README."
  type        = bool
  default     = false
}

variable "data_store_id" {
  type    = string
  default = "tx-merchants-demo"
}

# Credentials: GOOGLE_OAUTH_ACCESS_TOKEN (set by scripts/google-setup.sh from gcloud) or Application Default Credentials.
provider "google" {
  project               = var.project_id
  billing_project       = var.project_id
  user_project_override = true
}

resource "google_project_service" "apis" {
  for_each           = toset(["discoveryengine.googleapis.com", "places.googleapis.com", "run.googleapis.com", "artifactregistry.googleapis.com", "cloudbuild.googleapis.com", "secretmanager.googleapis.com", "dns.googleapis.com", "compute.googleapis.com", "aiplatform.googleapis.com"])
  service            = each.value
  disable_on_destroy = false
}

# Vertex AI Search data store with structured merchant documents (loaded by scripts/google-setup.sh).
resource "google_discovery_engine_data_store" "merchants" {
  location                    = "global"
  data_store_id               = var.data_store_id
  display_name                = "Merchants (demo)"
  industry_vertical           = "GENERIC"
  content_config              = "NO_CONTENT"
  solution_types              = ["SOLUTION_TYPE_SEARCH"]
  create_advanced_site_search = false
  depends_on                  = [google_project_service.apis]
}

data "google_project" "this" {}

# ---------------------------------------------------------------------------
# Grounding service (Cloud Run): reads requests from Kafka, calls Places and Vertex AI Search
# from inside the Google Cloud perimeter, writes the answers back to Kafka.
# ---------------------------------------------------------------------------
resource "google_artifact_registry_repository" "images" {
  location      = var.region
  repository_id = "tx-enrichment"
  format        = "DOCKER"
  depends_on    = [google_project_service.apis]
}

resource "google_service_account" "grounding" {
  account_id   = "grounding-service"
  display_name = "Grounding service (Places and Vertex AI Search)"
}

resource "google_project_iam_member" "search_viewer" {
  project = var.project_id
  role    = "roles/discoveryengine.viewer"
  member  = "serviceAccount:${google_service_account.grounding.email}"
}

resource "google_project_iam_member" "vertex_user" {
  project = var.project_id
  role    = "roles/aiplatform.user"
  member  = "serviceAccount:${google_service_account.grounding.email}"
}

resource "google_secret_manager_secret" "kafka_secret" {
  secret_id = "grounding-kafka-api-secret"
  replication {
    auto {}
  }
  depends_on = [google_project_service.apis]
}

resource "google_secret_manager_secret_version" "kafka_secret" {
  count       = var.kafka_api_secret == "" ? 0 : 1
  secret      = google_secret_manager_secret.kafka_secret.id
  secret_data = var.kafka_api_secret
}

resource "google_secret_manager_secret_iam_member" "grounding_reads_secret" {
  secret_id = google_secret_manager_secret.kafka_secret.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.grounding.email}"
}

# Direct VPC egress. Without it, Cloud Run reaches Google APIs from the internet side and a VPC Service
# Controls perimeter rejects the call (403, "prohibited by organization's policy"). With the VPC and
# Private Google Access the traffic is recognised as coming from this project.
resource "google_compute_network" "grounding" {
  count = var.vpc_egress ? 1 : 0
  name                    = "tx-enrichment-grounding"
  auto_create_subnetworks = false
  depends_on              = [google_project_service.apis]
}

resource "google_compute_subnetwork" "grounding" {
  count = var.vpc_egress ? 1 : 0
  name                     = "tx-enrichment-grounding"
  region                   = var.region
  network                  = google_compute_network.grounding[0].id
  ip_cidr_range            = "10.20.0.0/24"
  private_ip_google_access = true
}

# Google APIs are resolved to private.googleapis.com (199.36.153.8/30), reachable through Private Google Access.
# Only private ranges are routed through the VPC, so the public Kafka endpoint is reached directly.
resource "google_dns_managed_zone" "googleapis" {
  count = var.vpc_egress ? 1 : 0
  name       = "tx-enrichment-googleapis"
  dns_name   = "googleapis.com."
  visibility = "private"
  private_visibility_config {
    networks {
      network_url = google_compute_network.grounding[0].id
    }
  }
  depends_on = [google_project_service.apis]
}

resource "google_dns_record_set" "private_vip" {
  count = var.vpc_egress ? 1 : 0
  managed_zone = google_dns_managed_zone.googleapis[0].name
  name         = "private.googleapis.com."
  type         = "A"
  ttl          = 300
  rrdatas      = ["199.36.153.8", "199.36.153.9", "199.36.153.10", "199.36.153.11"]
}

resource "google_dns_record_set" "wildcard" {
  count = var.vpc_egress ? 1 : 0
  managed_zone = google_dns_managed_zone.googleapis[0].name
  name         = "*.googleapis.com."
  type         = "CNAME"
  ttl          = 300
  rrdatas      = ["private.googleapis.com."]
}

resource "google_cloud_run_v2_service" "grounding" {
  count               = var.image == "" ? 0 : 1
  name                = "grounding-service"
  location            = var.region
  ingress             = "INGRESS_TRAFFIC_INTERNAL_ONLY"
  deletion_protection = false

  template {
    service_account = google_service_account.grounding.email
    # A Kafka consumer cannot scale to zero: one always-on instance with CPU always allocated.
    scaling {
      min_instance_count = 1
      max_instance_count = 1
    }
    dynamic "vpc_access" {
      for_each = var.vpc_egress ? [1] : []
      content {
        network_interfaces {
          network    = google_compute_network.grounding[0].id
          subnetwork = google_compute_subnetwork.grounding[0].id
        }
        egress = "PRIVATE_RANGES_ONLY"
      }
    }
    containers {
      image = var.image
      resources {
        limits   = { cpu = "1", memory = "512Mi" }
        cpu_idle = false
      }
      env {
        name  = "KAFKA_BOOTSTRAP"
        value = var.kafka_bootstrap
      }
      env {
        name  = "KAFKA_API_KEY"
        value = var.kafka_api_key
      }
      env {
        name = "KAFKA_API_SECRET"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.kafka_secret.secret_id
            version = "latest"
          }
        }
      }
      env {
        name  = "GCP_PROJECT"
        value = var.project_id
      }
      env {
        name  = "GCP_PROJECT_NUMBER"
        value = data.google_project.this.number
      }
      env {
        name  = "DATA_STORE_ID"
        value = google_discovery_engine_data_store.merchants.data_store_id
      }
    }
  }
  depends_on = [google_secret_manager_secret_version.kafka_secret, google_secret_manager_secret_iam_member.grounding_reads_secret, google_dns_record_set.wildcard]
}

output "image_repository" { value = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.images.repository_id}" }
output "project_id" { value = var.project_id }
output "project_number" { value = data.google_project.this.number }
output "data_store_id" { value = google_discovery_engine_data_store.merchants.data_store_id }
