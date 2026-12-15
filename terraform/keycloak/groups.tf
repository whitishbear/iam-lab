locals {
  departments = {
    epd       = "EPD"
    marketing = "Marketing"
    customer  = "Customer Team"
    ga        = "G&A"
    sales     = "Sales"
  }
}

resource "keycloak_group" "dept" {
  for_each = local.departments
  realm_id = keycloak_realm.northwind.id
  name     = each.value
}

resource "keycloak_group_roles" "dept" {
  for_each = local.departments
  realm_id = keycloak_realm.northwind.id
  group_id = keycloak_group.dept[each.key].id
  role_ids = [keycloak_role.realm["employee"].id]
}