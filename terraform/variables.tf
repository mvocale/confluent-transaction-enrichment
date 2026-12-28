variable "confluent_cloud_api_key" {
  description = "Confluent Cloud API key (resource scope: Cloud resource management)."
  type        = string
  sensitive   = true
}

variable "confluent_cloud_api_secret" {
  description = "Confluent Cloud API secret."
  type        = string
  sensitive   = true
}

variable "prefix" {
  description = "Prefix used for every resource name."
  type        = string
  default     = "tx-enrichment"
}

variable "cloud" {
  description = "Cloud provider of the Kafka cluster and of the Flink compute pool."
  type        = string
  default     = "GCP"
}

variable "region" {
  description = "Cloud region. Flink and managed model inference must be available in it."
  type        = string
  default     = "europe-west8"
}

variable "flink_max_cfu" {
  description = "Maximum CFUs of the Flink compute pool."
  type        = number
  default     = 10
}

variable "raw_topic" {
  description = "Topic that receives the raw JSON transactions from the producers."
  type        = string
  default     = "raw-tx-json"
}
