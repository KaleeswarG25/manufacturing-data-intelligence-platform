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

# Event Hubs namespace
resource "azurerm_eventhub_namespace" "iot" {
  name                = "ehns-mfg-${random_integer.suffix.result}"
  location            = azurerm_resource_group.data.location
  resource_group_name = azurerm_resource_group.data.name

  sku                 = "Standard"
  capacity = 1

  tags = var.common_tags
}

# Factory telemetry event hub
resource "azurerm_eventhub" "telemetry" {
  name                = "machine-telemetry"
  namespace_id        = azurerm_eventhub_namespace.iot.id
  partition_count     = 2
  message_retention   = 1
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

output "eventhub_name" {
  value = azurerm_eventhub.telemetry.name
}

output "eventhub_namespace" {
  value = azurerm_eventhub_namespace.iot.name
}
