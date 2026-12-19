# Keycloak 24+ only keeps user attributes that the realm's user profile
# declares. Project 1 adds three HR attributes, so the JML sync can copy them
# to the SCIM app. Admins can see and edit them; users can see but not change
# them (HR owns these fields).
#
# This resource owns the whole user profile, so the four built-in attributes
# are declared here too, with Keycloak's default rules.

locals {
  hr_attributes = {
    department = "Department"
    title      = "Job title"
    manager    = "Manager (username)"
  }
}

resource "keycloak_realm_user_profile" "northwind" {
  realm_id = keycloak_realm.northwind.id


  attribute {
    name         = "username"
    display_name = "$${username}"
    validator {
      name   = "length"
      config = { min = "3", max = "255" }
    }
    validator { name = "username-prohibited-characters" }
    validator { name = "up-username-not-idn-homograph" }
    permissions {
      view = ["admin", "user"]
      edit = ["admin", "user"]
    }
  }

  attribute {
    name               = "email"
    display_name       = "$${email}"
    required_for_roles = ["user"]
    validator { name = "email" }
    validator {
      name   = "length"
      config = { max = "255" }
    }
    permissions {
      view = ["admin", "user"]
      edit = ["admin", "user"]
    }
  }

  attribute {
    name               = "firstName"
    display_name       = "$${firstName}"
    required_for_roles = ["user"]
    validator {
      name   = "length"
      config = { max = "255" }
    }
    validator { name = "person-name-prohibited-characters" }
    permissions {
      view = ["admin", "user"]
      edit = ["admin", "user"]
    }
  }

  attribute {
    name               = "lastName"
    display_name       = "$${lastName}"
    required_for_roles = ["user"]
    validator {
      name   = "length"
      config = { max = "255" }
    }
    validator { name = "person-name-prohibited-characters" }
    permissions {
      view = ["admin", "user"]
      edit = ["admin", "user"]
    }
  }

  dynamic "attribute" {
    for_each = local.hr_attributes
    content {
      name         = attribute.key
      display_name = attribute.value
      group        = "hr"
      validator {
        name   = "length"
        config = { max = "255" }
      }
      permissions {
        view = ["admin", "user"]
        edit = ["admin"]
      }
    }
  }

  group {
    name                = "user-metadata"
    display_header      = "User metadata"
    display_description = "Attributes, which refer to user metadata"
  }

  group {
    name                = "hr"
    display_header      = "HR record"
    display_description = "Set by the HR feed (hr/employees.csv). Only admins can change these."
  }
}
