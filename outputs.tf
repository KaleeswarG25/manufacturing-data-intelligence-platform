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

output "eventhub_name" {
  value = azurerm_eventhub.telemetry.name
}

output "eventhub_namespace" {
  value = azurerm_eventhub_namespace.iot.name
}

output "eventhub_alerts_name" {
  value = azurerm_eventhub.telemetry_alerts.name
}

output "stream_analytics_job_name" {
  value = azurerm_stream_analytics_job.telemetry.name
}
