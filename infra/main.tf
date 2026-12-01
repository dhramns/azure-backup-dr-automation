data "azurerm_subscription" "current" {}

locals {
  tags = merge(var.tags, { managed_by = "terraform", purpose = "backup" })

  policy_ids = {
    daily    = azurerm_backup_policy_vm.daily.id
    critical = azurerm_backup_policy_vm.critical.id
  }
}

resource "azurerm_resource_group" "backup" {
  name     = "rg-${var.name_prefix}-backup"
  location = var.location
  tags     = local.tags
}

resource "azurerm_recovery_services_vault" "this" {
  name                         = "rsv-${var.name_prefix}"
  location                     = var.location
  resource_group_name          = azurerm_resource_group.backup.name
  sku                          = "Standard"
  storage_mode_type            = "GeoRedundant"
  cross_region_restore_enabled = true
  soft_delete_enabled          = true
  immutability                 = var.immutability
  tags                         = local.tags
}

# Standard servers: nightly, 30 days daily / 12 weeks / 12 months.
resource "azurerm_backup_policy_vm" "daily" {
  name                           = "bkpol-vm-daily"
  resource_group_name            = azurerm_resource_group.backup.name
  recovery_vault_name            = azurerm_recovery_services_vault.this.name
  policy_type                    = "V2"
  timezone                       = "GMT Standard Time"
  instant_restore_retention_days = 7

  backup {
    frequency = "Daily"
    time      = "22:00"
  }

  retention_daily {
    count = var.daily_retention_days
  }

  retention_weekly {
    count    = 12
    weekdays = ["Sunday"]
  }

  retention_monthly {
    count    = 12
    weekdays = ["Sunday"]
    weeks    = ["First"]
  }
}

# Critical servers: every 4 hours during the working day (enhanced policy).
resource "azurerm_backup_policy_vm" "critical" {
  name                           = "bkpol-vm-critical-4h"
  resource_group_name            = azurerm_resource_group.backup.name
  recovery_vault_name            = azurerm_recovery_services_vault.this.name
  policy_type                    = "V2"
  timezone                       = "GMT Standard Time"
  instant_restore_retention_days = 7

  backup {
    frequency     = "Hourly"
    time          = "06:00"
    hour_interval = 4
    hour_duration = 16
  }

  retention_daily {
    count = var.daily_retention_days
  }

  retention_monthly {
    count    = 24
    weekdays = ["Sunday"]
    weeks    = ["First"]
  }
}

resource "azurerm_backup_protected_vm" "this" {
  for_each = var.protected_vms

  resource_group_name = azurerm_resource_group.backup.name
  recovery_vault_name = azurerm_recovery_services_vault.this.name
  source_vm_id        = each.value.vm_id
  backup_policy_id    = local.policy_ids[each.value.policy]
}

resource "azurerm_monitor_diagnostic_setting" "vault" {
  count = var.log_analytics_workspace_id == null ? 0 : 1

  name                           = "diag-rsv-to-law"
  target_resource_id             = azurerm_recovery_services_vault.this.id
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  log_analytics_destination_type = "Dedicated"

  enabled_log {
    category_group = "allLogs"
  }
}

# ---------------------------------------------------------------------------
# Isolated landing area for automated restore tests
# ---------------------------------------------------------------------------

resource "random_string" "suffix" {
  length  = 8
  special = false
  upper   = false
}

resource "azurerm_resource_group" "restore_test" {
  name     = "rg-${var.name_prefix}-restore-test"
  location = var.location
  tags     = merge(local.tags, { purpose = "restore-test" })
}

# Restore staging account (required by Azure Backup even for managed disks).
resource "azurerm_storage_account" "staging" {
  name                            = "strestore${random_string.suffix.result}"
  resource_group_name             = azurerm_resource_group.restore_test.name
  location                        = var.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = true
  tags                            = merge(local.tags, { purpose = "restore-test" })
}

# ---------------------------------------------------------------------------
# Compliance: report any VM that isn't backed up
# ---------------------------------------------------------------------------

data "azurerm_policy_definition" "vm_backup" {
  display_name = "Azure Backup should be enabled for Virtual Machines"
}

resource "azurerm_subscription_policy_assignment" "vm_backup_audit" {
  count = var.assign_backup_audit_policy ? 1 : 0

  name                 = "audit-vm-backup"
  display_name         = "Audit: Azure Backup should be enabled for Virtual Machines"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = data.azurerm_policy_definition.vm_backup.id
}
