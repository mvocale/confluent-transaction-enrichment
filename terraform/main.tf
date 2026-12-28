data "confluent_organization" "this" {}

resource "confluent_environment" "this" {
  display_name = "${var.prefix}-demo"

  stream_governance {
    package = "ESSENTIALS"
  }
}

# Standard cluster, single zone.
resource "confluent_kafka_cluster" "this" {
  display_name = "${var.prefix}-cluster"
  availability = "SINGLE_ZONE"
  cloud        = var.cloud
  region       = var.region
  standard {}

  environment {
    id = confluent_environment.this.id
  }
}

data "confluent_schema_registry_cluster" "this" {
  environment {
    id = confluent_environment.this.id
  }
  depends_on = [confluent_kafka_cluster.this]
}

data "confluent_flink_region" "this" {
  cloud  = var.cloud
  region = var.region
}

resource "confluent_flink_compute_pool" "this" {
  display_name = "${var.prefix}-pool"
  cloud        = var.cloud
  region       = var.region
  max_cfu      = var.flink_max_cfu

  environment {
    id = confluent_environment.this.id
  }
}

# One service account for the demo. EnvironmentAdmin keeps the demo simple;
# use narrower roles (FlinkDeveloper, DeveloperRead/Write, ...) in production.
resource "confluent_service_account" "app" {
  display_name = "${var.prefix}-app"
  description  = "Runs the Flink statements and the demo producer"
}

resource "confluent_role_binding" "app_env_admin" {
  principal   = "User:${confluent_service_account.app.id}"
  role_name   = "EnvironmentAdmin"
  crn_pattern = confluent_environment.this.resource_name
}

# Role bindings take a short time to propagate.
resource "time_sleep" "rbac" {
  depends_on      = [confluent_role_binding.app_env_admin]
  create_duration = "60s"
}

resource "confluent_api_key" "kafka" {
  display_name = "${var.prefix}-kafka"
  owner {
    id          = confluent_service_account.app.id
    api_version = confluent_service_account.app.api_version
    kind        = confluent_service_account.app.kind
  }
  managed_resource {
    id          = confluent_kafka_cluster.this.id
    api_version = confluent_kafka_cluster.this.api_version
    kind        = confluent_kafka_cluster.this.kind
    environment {
      id = confluent_environment.this.id
    }
  }
  depends_on = [time_sleep.rbac]
}

resource "confluent_api_key" "schema_registry" {
  display_name = "${var.prefix}-sr"
  owner {
    id          = confluent_service_account.app.id
    api_version = confluent_service_account.app.api_version
    kind        = confluent_service_account.app.kind
  }
  managed_resource {
    id          = data.confluent_schema_registry_cluster.this.id
    api_version = data.confluent_schema_registry_cluster.this.api_version
    kind        = data.confluent_schema_registry_cluster.this.kind
    environment {
      id = confluent_environment.this.id
    }
  }
  depends_on = [time_sleep.rbac]
}

resource "confluent_api_key" "flink" {
  display_name = "${var.prefix}-flink"
  owner {
    id          = confluent_service_account.app.id
    api_version = confluent_service_account.app.api_version
    kind        = confluent_service_account.app.kind
  }
  managed_resource {
    id          = data.confluent_flink_region.this.id
    api_version = data.confluent_flink_region.this.api_version
    kind        = data.confluent_flink_region.this.kind
    environment {
      id = confluent_environment.this.id
    }
  }
  depends_on = [time_sleep.rbac]
}

# Input topic: plain JSON produced by the clients (jr in this demo).
resource "confluent_kafka_topic" "raw" {
  topic_name       = var.raw_topic
  partitions_count = 3

  kafka_cluster {
    id = confluent_kafka_cluster.this.id
  }
  rest_endpoint = confluent_kafka_cluster.this.rest_endpoint
  credentials {
    key    = confluent_api_key.kafka.id
    secret = confluent_api_key.kafka.secret
  }
}

# Flink tables (DDL only). The pipelines are run by scripts/ so they can be
# started, stopped and replayed one at a time.
locals {
  ddl_files = {
    "01-raw-tx"         = "${path.module}/../sql/01-raw-tx.sql"
    "02-enriched-tx"    = "${path.module}/../sql/02-enriched-tx.sql"
    "03-merchant-cache" = "${path.module}/../sql/03-merchant-cache.sql"
    "04-dlq-tx"         = "${path.module}/../sql/04-dlq-tx.sql"
    "05-ai-out"         = "${path.module}/../sql/05-ai-out.sql"
    "06-probe"          = "${path.module}/../sql/06-probe.sql"
    "07-lat-out"        = "${path.module}/../sql/07-lat-out.sql"
    "08-grounding-req"  = "${path.module}/../sql/08-grounding-request.sql"
    "09-grounding-resp" = "${path.module}/../sql/09-grounding-response.sql"
  }
}

resource "confluent_flink_statement" "ddl" {
  for_each = local.ddl_files

  statement_name = "${var.prefix}-ddl-${each.key}"
  statement      = file(each.value)
  properties = {
    "sql.current-catalog"  = confluent_environment.this.display_name
    "sql.current-database" = confluent_kafka_cluster.this.display_name
  }

  organization {
    id = data.confluent_organization.this.id
  }
  environment {
    id = confluent_environment.this.id
  }
  compute_pool {
    id = confluent_flink_compute_pool.this.id
  }
  principal {
    id = confluent_service_account.app.id
  }
  rest_endpoint = data.confluent_flink_region.this.rest_endpoint
  credentials {
    key    = confluent_api_key.flink.id
    secret = confluent_api_key.flink.secret
  }

  depends_on = [confluent_kafka_topic.raw]
}
