locals {
  roles = ["employee", "manager", "hr-admin", "it-admin", "finance-approver"]
}

resource "keycloak_role" "realm" {
  for_each = toset(local.roles)
  realm_id = keycloak_realm.northwind.id
  name     = each.value
}