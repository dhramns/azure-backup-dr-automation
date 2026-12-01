output "vault_name" {
  value = azurerm_recovery_services_vault.this.name
}

output "vault_resource_group" {
  value = azurerm_resource_group.backup.name
}

output "restore_test_resource_group" {
  value = azurerm_resource_group.restore_test.name
}

output "staging_storage_account_name" {
  value = azurerm_storage_account.staging.name
}

output "backup_policy_ids" {
  value = local.policy_ids
}
