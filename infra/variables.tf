variable "subscription_id" {
  type    = string
  default = null
}

variable "name_prefix" {
  description = "Prefix for resource names, e.g. platform-prod."
  type        = string
}

variable "location" {
  type    = string
  default = "uksouth"
}

variable "immutability" {
  description = "Vault immutability: Disabled, Unlocked (reversible) or Locked (irreversible - protects against ransomware deleting backups)."
  type        = string
  default     = "Unlocked"

  validation {
    condition     = contains(["Disabled", "Unlocked", "Locked"], var.immutability)
    error_message = "immutability must be Disabled, Unlocked or Locked."
  }
}

variable "daily_retention_days" {
  type    = number
  default = 30
}

variable "protected_vms" {
  description = "VMs to protect, keyed by a friendly name. policy is 'daily' or 'critical' (every 4h)."
  type = map(object({
    vm_id  = string
    policy = string
  }))
  default = {}

  validation {
    condition     = alltrue([for v in values(var.protected_vms) : contains(["daily", "critical"], v.policy)])
    error_message = "policy must be 'daily' or 'critical'."
  }
}

variable "log_analytics_workspace_id" {
  description = "Send vault diagnostics (jobs, alerts, policies) here. Null to skip."
  type        = string
  default     = null
}

variable "assign_backup_audit_policy" {
  description = "Assign the built-in 'Azure Backup should be enabled for Virtual Machines' audit policy to the subscription."
  type        = bool
  default     = true
}

variable "tags" {
  type    = map(string)
  default = {}
}
