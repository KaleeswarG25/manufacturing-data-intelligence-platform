output "resource_group" {
  value = azurerm_resource_group.data.name
}

output "storage_account" {
  value = azurerm_storage_account.lake.name
}

output "adf_name" {
  value = azurerm_data_factory.adf.name
}

output "databricks_url" {
  value = azurerm_databricks_workspace.dbw.workspace_url
}

output "adx_uri" {
  value = azurerm_kusto_cluster.adx.uri
}
