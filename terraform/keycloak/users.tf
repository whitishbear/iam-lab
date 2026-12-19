# Northwind people, straight from the HR feed (hr/employees.csv).
#
#   Joiner: add a row with status "active". Terraform creates the user with
#           no password. The JML sync (project 1) then emails them a link to
#           set their own password.
#   Mover:  change dept, title, manager or roles. Groups, roles and profile
#           attributes follow on the next apply.
#   Leaver: set status to "leaver". The user is disabled and loses every group
#           and extra role, but the account stays for audit. Delete the row
#           later to remove the account for good.

locals {
  employees = csvdecode(file("${path.module}/../../hr/employees.csv"))
  users = {
    for e in local.employees : e.username => {
      first   = e.first
      last    = e.last
      dept    = e.dept
      title   = e.title
      manager = e.manager
      roles   = e.roles == "" ? [] : split(";", e.roles)
      active  = e.status != "leaver"
    }
  }
  active_users = { for k, v in local.users : k => v if v.active }
}

resource "keycloak_user" "staff" {
  for_each       = local.users
  realm_id       = keycloak_realm.northwind.id
  username       = each.key
  email          = "${each.key}@gilbertobi.com"
  email_verified = true
  first_name     = each.value.first
  last_name      = each.value.last
  enabled        = each.value.active

  # Declared in user-profile.tf. Keycloak drops attributes it doesn't know.
  attributes = {
    department = local.departments[each.value.dept]
    title      = each.value.title
    manager    = each.value.manager
  }

  # New users have no password: they set one from the welcome email.
  required_actions = ["UPDATE_PASSWORD"]

  # Keycloak clears UPDATE_PASSWORD once a user sets their own password.
  # Don't let Terraform add it back on every apply.
  lifecycle {
    ignore_changes = [required_actions]
  }

  depends_on = [keycloak_realm_user_profile.northwind]
}

# Leavers keep their account but lose every group and extra role.
resource "keycloak_user_groups" "staff" {
  for_each  = local.users
  realm_id  = keycloak_realm.northwind.id
  user_id   = keycloak_user.staff[each.key].id
  group_ids = each.value.active ? [keycloak_group.dept[each.value.dept].id] : []
}

resource "keycloak_user_roles" "extra" {
  for_each   = { for k, v in local.active_users : k => v if length(v.roles) > 0 }
  realm_id   = keycloak_realm.northwind.id
  user_id    = keycloak_user.staff[each.key].id
  role_ids   = [for r in each.value.roles : keycloak_role.realm[r].id]
  exhaustive = false
}
