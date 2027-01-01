data "azurerm_client_config" "current" {}

resource "random_integer" "suffix" {
  min = 1000
  max = 9999
}

resource "azurerm_resource_group" "data" {
  name     = var.resource_group_name
  location = var.location
  tags     = var.common_tags
}

# ADLS Gen2
resource "azurerm_storage_account" "lake" {
  name                     = "stmfgdata${random_integer.suffix.result}"
  resource_group_name      = azurerm_resource_group.data.name
  location                 = azurerm_resource_group.data.location
  account_tier             = "Standard"
  account_replication_type = "LRS"
  account_kind             = "StorageV2"

  is_hns_enabled                  = true
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false

  tags = var.common_tags
}

resource "azurerm_role_assignment" "lake_contributor" {
  scope                = azurerm_storage_account.lake.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_storage_data_lake_gen2_filesystem" "layers" {
  for_each = toset(["bronze", "silver", "gold"])

  name               = each.key
  storage_account_id = azurerm_storage_account.lake.id

  depends_on = [
    azurerm_role_assignment.lake_contributor
  ]
}

# Azure Data Factory
resource "azurerm_data_factory" "adf" {
  name                = "adf-mfg-${random_integer.suffix.result}"
  location            = azurerm_resource_group.data.location
  resource_group_name = azurerm_resource_group.data.name

  identity {
    type = "SystemAssigned"
  }

  tags = var.common_tags
}

resource "azurerm_role_assignment" "adf_storage" {
  scope                = azurerm_storage_account.lake.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_data_factory.adf.identity[0].principal_id
}

resource "azurerm_data_factory_linked_service_data_lake_storage_gen2" "adls" {
  name                 = "ls_adls_medallion"
  data_factory_id      = azurerm_data_factory.adf.id
  url                  = azurerm_storage_account.lake.primary_dfs_endpoint
  use_managed_identity = true

  depends_on = [
    azurerm_role_assignment.adf_storage
  ]
}

# Azure Databricks
resource "azurerm_databricks_workspace" "dbw" {
  name                = "dbw-mfg-${random_integer.suffix.result}"
  resource_group_name = azurerm_resource_group.data.name
  location            = azurerm_resource_group.data.location
  sku                 = "premium"

  tags = var.common_tags
}

# Azure Data Explorer
resource "azurerm_kusto_cluster" "adx" {
  name                = "adxmfg${random_integer.suffix.result}"
  location            = azurerm_resource_group.data.location
  resource_group_name = azurerm_resource_group.data.name

  sku {
    name     = "Dev(No SLA)_Standard_D11_v2"
    capacity = 1
  }

  tags = var.common_tags
}

resource "azurerm_kusto_database" "telemetry" {
  name                = "db-mfg-telemetry"
  resource_group_name = azurerm_resource_group.data.name
  location            = azurerm_resource_group.data.location
  cluster_name        = azurerm_kusto_cluster.adx.name

  hot_cache_period   = "P7D"
  soft_delete_period = "P30D"
}

# Stream Analytics
resource "azurerm_stream_analytics_job" "telemetry" {
  name                                     = "asa-mfg-telemetry"
  resource_group_name                      = azurerm_resource_group.data.name
  location                                 = azurerm_resource_group.data.location
  compatibility_level                      = "1.2"
  data_locale                              = "en-US"
  events_late_arrival_max_delay_in_seconds = 5
  events_out_of_order_max_delay_in_seconds = 5
  events_out_of_order_policy               = "Adjust"
  output_error_policy                      = "Drop"
  streaming_units                          = 1
  sku_name                                 = "Standard"
  transformation_query                     = file("${path.module}/streaming/queries/telemetry-alerts.sql")

  identity {
    type = "SystemAssigned"
  }

  tags = var.common_tags
}

# Event Hubs namespace
resource "azurerm_eventhub_namespace" "iot" {
  name                = "ehns-mfg-${random_integer.suffix.result}"
  location            = azurerm_resource_group.data.location
  resource_group_name = azurerm_resource_group.data.name

  sku      = "Standard"
  capacity = 1

  tags = var.common_tags
}

# Factory telemetry event hub
resource "azurerm_eventhub" "telemetry" {
  name              = "machine-telemetry"
  namespace_id      = azurerm_eventhub_namespace.iot.id
  partition_count   = 2
  message_retention = 1
}

# Dedicated producer policy
resource "azurerm_eventhub_authorization_rule" "producer" {
  name                = "telemetry-producer"
  namespace_name      = azurerm_eventhub_namespace.iot.name
  eventhub_name       = azurerm_eventhub.telemetry.name
  resource_group_name = azurerm_resource_group.data.name

  listen = false
  send   = true
  manage = false
}

resource "azurerm_eventhub_consumer_group" "stream_analytics" {
  name                = "stream-analytics-cg"
  namespace_name      = azurerm_eventhub_namespace.iot.name
  eventhub_name       = azurerm_eventhub.telemetry.name
  resource_group_name = azurerm_resource_group.data.name
}

resource "azurerm_role_assignment" "stream_analytics_receiver" {
  scope                = azurerm_eventhub.telemetry.id
  role_definition_name = "Azure Event Hubs Data Receiver"
  principal_id         = azurerm_stream_analytics_job.telemetry.identity[0].principal_id
}

resource "azurerm_stream_analytics_stream_input_eventhub_v2" "telemetry" {
  name                         = "telemetry-input"
  stream_analytics_job_id      = azurerm_stream_analytics_job.telemetry.id
  eventhub_consumer_group_name = azurerm_eventhub_consumer_group.stream_analytics.name
  eventhub_name                = azurerm_eventhub.telemetry.name
  servicebus_namespace         = azurerm_eventhub_namespace.iot.name
  authentication_mode          = "Msi"

  serialization {
    type     = "Json"
    encoding = "UTF8"
  }

  depends_on = [
    azurerm_role_assignment.stream_analytics_receiver
  ]
}

resource "azurerm_eventhub" "telemetry_alerts" {
  name              = "telemetry-alerts"
  namespace_id      = azurerm_eventhub_namespace.iot.id
  partition_count   = 2
  message_retention = 1
}

resource "azurerm_role_assignment" "stream_analytics_sender" {
  scope                = azurerm_eventhub.telemetry_alerts.id
  role_definition_name = "Azure Event Hubs Data Sender"
  principal_id         = azurerm_stream_analytics_job.telemetry.identity[0].principal_id
}

resource "azurerm_stream_analytics_output_eventhub" "telemetry" {
  name                      = "telemetry-output"
  stream_analytics_job_name = azurerm_stream_analytics_job.telemetry.name
  resource_group_name       = azurerm_resource_group.data.name
  eventhub_name             = azurerm_eventhub.telemetry_alerts.name
  servicebus_namespace      = azurerm_eventhub_namespace.iot.name
  authentication_mode       = "Msi"
  partition_key             = "deviceId"

  serialization {
    type     = "Json"
    encoding = "UTF8"
    format   = "LineSeparated"
  }

  depends_on = [
    azurerm_role_assignment.stream_analytics_sender
  ]
}
