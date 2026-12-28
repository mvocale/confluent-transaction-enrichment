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

variable "data_store_id" {
  type    = string
  default = "tx-enrichment-merchants"
}

# Credentials: GOOGLE_OAUTH_ACCESS_TOKEN (set by scripts/google-setup.sh from gcloud) or Application Default Credentials.
provider "google" {
  project               = var.project_id
  billing_project       = var.project_id
  user_project_override = true
}

resource "google_project_service" "apis" {
  for_each           = toset(["discoveryengine.googleapis.com", "places.googleapis.com"])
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

output "project_id" { value = var.project_id }
output "project_number" { value = data.google_project.this.number }
output "data_store_id" { value = google_discovery_engine_data_store.merchants.data_store_id }
