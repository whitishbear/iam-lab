# A small slice of Northwind in Entra ID: the people in hr/cloud-pilot.txt,
# with their details from hr/employees.csv, and one security group per
# department. Roles are app roles on each app (see one-app.tf), because
# assigning groups to apps needs Entra ID P1.

variable "northwind_initial_password" {
  description = "Temporary password for the pilot users. Entra makes them change it at first sign-in."
  type        = string
  sensitive   = true
}

variable "email_domain" {
  description = "Verified custom domain of the tenant, used for UPNs and mail."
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

resource "azuread_user" "pilot" {
  for_each            = local.users
  user_principal_name = "${each.key}@${var.email_domain}"
  mail                = "${each.key}@${var.email_domain}"
  display_name        = "${each.value.first} ${each.value.last}"
  given_name          = each.value.first
  surname             = each.value.last
  department          = local.departments[each.value.dept]
  job_title           = each.value.title
  # Leavers in hr/employees.csv are blocked from sign-in, account kept.
  account_enabled = each.value.active

  # The azuread provider has no write-only password argument, so this
  # temporary password sits in the local state file (never committed).
  # It stops working once the user sets their own at first sign-in.
  password              = var.northwind_initial_password
  force_password_change = true

  lifecycle {
    ignore_changes = [password]
  }
}

resource "azuread_group" "dept" {
  for_each         = local.departments
  display_name     = "Northwind ${each.value}"
  description      = "Northwind department: ${each.value}"
  security_enabled = true
  members          = [for u, d in local.users : azuread_user.pilot[u].object_id if d.dept == each.key]
}
