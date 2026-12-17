variable "northwind_initial_password" {
  description = "Shared starting password for every Northwind user. Users must change it at first sign-in."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "northwind_initial_password_version" {
  description = "Bump this to push a new starting password to every existing user."
  type        = number
  default     = 1
}

locals {
  employees = csvdecode(file("${path.module}/../../hr/employees.csv"))
  users = {
    for e in local.employees : e.username => {
      first = e.first
      last  = e.last
      dept  = e.dept
      roles = e.roles == "" ? [] : split(";", e.roles)
    }
  }
}

resource "keycloak_user" "staff" {
  for_each         = local.users
  realm_id         = keycloak_realm.northwind.id
  username         = each.key
  email            = "${each.key}@gilbertobi.com"
  email_verified   = true
  first_name       = each.value.first
  last_name        = each.value.last
  required_actions = ["UPDATE_PASSWORD"]

  initial_password {
    value_wo         = var.northwind_initial_password
    value_wo_version = var.northwind_initial_password_version
    temporary        = true
  }

  # Keycloak clears UPDATE_PASSWORD once a user sets their own password.
  # Don't let Terraform add it back on every apply.
  lifecycle {
    ignore_changes = [required_actions]
  }
}

resource "keycloak_user_groups" "staff" {
  for_each  = local.users
  realm_id  = keycloak_realm.northwind.id
  user_id   = keycloak_user.staff[each.key].id
  group_ids = [keycloak_group.dept[each.value.dept].id]
}

resource "keycloak_user_roles" "extra" {
  for_each   = { for k, v in local.users : k => v if length(v.roles) > 0 }
  realm_id   = keycloak_realm.northwind.id
  user_id    = keycloak_user.staff[each.key].id
  role_ids   = [for r in each.value.roles : keycloak_role.realm[r].id]
  exhaustive = false
}