name_prefix  = "platform-prod"
location     = "uksouth"
immutability = "Unlocked"

protected_vms = {
  web01 = {
    vm_id  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-app-prod/providers/Microsoft.Compute/virtualMachines/vm-web01"
    policy = "daily"
  }
  sql01 = {
    vm_id  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-data-prod/providers/Microsoft.Compute/virtualMachines/vm-sql01"
    policy = "critical"
  }
}

tags = {
  owner       = "platform-team"
  cost_centre = "cc-1001"
}
