terraform {
  required_version = ">= 1.5"
  required_providers {
    confluent = {
      source  = "confluentinc/confluent"
      version = ">= 2.30.0"
    }
    time = {
      source  = "hashicorp/time"
      version = ">= 0.11.0"
    }
  }
}

# Cloud API key/secret are read from the environment:
#   export TF_VAR_confluent_cloud_api_key=...
#   export TF_VAR_confluent_cloud_api_secret=...
provider "confluent" {
  cloud_api_key    = var.confluent_cloud_api_key
  cloud_api_secret = var.confluent_cloud_api_secret
}
