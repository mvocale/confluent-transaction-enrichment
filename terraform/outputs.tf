output "organization_id" {
  value = data.confluent_organization.this.id
}
output "environment_id" {
  value = confluent_environment.this.id
}
output "environment_name" {
  value = confluent_environment.this.display_name
}
output "cluster_id" {
  value = confluent_kafka_cluster.this.id
}
output "cluster_name" {
  value = confluent_kafka_cluster.this.display_name
}
output "bootstrap_endpoint" {
  value = replace(confluent_kafka_cluster.this.bootstrap_endpoint, "SASL_SSL://", "")
}
output "schema_registry_url" {
  value = data.confluent_schema_registry_cluster.this.rest_endpoint
}
output "compute_pool_id" {
  value = confluent_flink_compute_pool.this.id
}
output "flink_rest_endpoint" {
  value = data.confluent_flink_region.this.rest_endpoint
}
output "raw_topic" {
  value = var.raw_topic
}
output "kafka_api_key" {
  value     = confluent_api_key.kafka.id
  sensitive = true
}
output "kafka_api_secret" {
  value     = confluent_api_key.kafka.secret
  sensitive = true
}
output "flink_api_key" {
  value     = confluent_api_key.flink.id
  sensitive = true
}
output "flink_api_secret" {
  value     = confluent_api_key.flink.secret
  sensitive = true
}
output "service_account_id" {
  value = confluent_service_account.app.id
}
