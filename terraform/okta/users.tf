# A small slice of Northwind in Okta: the people in hr/cloud-pilot.txt, with
# their details from hr/employees.csv. Okta has no realm roles, so departments
# and roles are both groups:
#   nw-dept-<key>   one per department
#   nw-role-<role>  one per Northwind role (everyone gets nw-role-employee)

variable "northwind_initial_password" {
  description = "Temporary password for the pilot users. Okta makes them change it at first sign-in."
  type        = string
  sensitive   = true
}

variable "email_domain" {
  description = "Domain for logins and emails. Mail to it is caught by Cloudflare Email Routing."
  type        = string
  default     = "gilbertobi.com"
}

locals {
  employees = { for e in csvdecode(file("${path.module}/../../hr/employees.csv")) : e.username => e }
  # trimspace also drops Windows line endings; # lines are comments.
  pilot = toset([
    for line in split("\n", file("${path.module}/../../hr/cloud-pilot.txt")) :
    trimspace(line) if trimspace(line) != "" && !startswith(trimspace(line), "#")
  ])

  departments = {
    epd       = "EPD"
    marketing = "Marketing"
    customer  = "Customer Team"
    ga        = "G&A"
    sales     = "Sales"
  }
  roles = ["employee", "manager", "hr-admin", "it-admin", "finance-approver"]

  users = {
    for u in local.pilot : u => {
      first  = local.employees[u].first
      last   = local.employees[u].last
      dept   = local.employees[u].dept
      title  = local.employees[u].title
      active = local.employees[u].status != "leaver"
      roles  = distinct(concat(["employee"], local.employees[u].roles == "" ? [] : split(";", local.employees[u].roles)))
    }
  }
}

resource "okta_user" "pilot" {
  for_each   = local.users
  login      = "${each.key}@${var.email_domain}"
  email      = "${each.key}@${var.email_domain}"
  first_name = each.value.first
  last_name  = each.value.last
  department = local.departments[each.value.dept]
  title      = each.value.title
  # Leavers in hr/employees.csv are suspended: no sign-in, account kept.
  status = each.value.active ? "ACTIVE" : "SUSPENDED"

  # The okta provider has no write-only password argument yet, so this
  # temporary password sits in the local state file (never committed).
  # It stops working once the user sets their own at first sign-in.
  password                  = var.northwind_initial_password
  expire_password_on_create = true

  lifecycle {
    ignore_changes = [password]
  }
}

resource "okta_group" "dept" {
  for_each    = local.departments
  name        = "nw-dept-${each.key}"
  description = "Northwind department: ${each.value}"
}

resource "okta_group" "role" {
  for_each    = toset(local.roles)
  name        = "nw-role-${each.key}"
  description = "Northwind role: ${each.key}"
}

resource "okta_group_memberships" "dept" {
  for_each = {
    for k, v in local.departments : k => [for u, d in local.users : okta_user.pilot[u].id if d.dept == k]
    if anytrue([for d in values(local.users) : d.dept == k])
  }
  group_id = okta_group.dept[each.key].id
  users    = each.value
}

resource "okta_group_memberships" "role" {
  for_each = {
    for r in local.roles : r => [for u, d in local.users : okta_user.pilot[u].id if contains(d.roles, r)]
    if anytrue([for d in values(local.users) : contains(d.roles, r)])
  }
  group_id = okta_group.role[each.key].id
  users    = each.value
}
