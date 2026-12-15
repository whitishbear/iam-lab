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