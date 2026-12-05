data "azurerm_client_config" "current" {}

locals {
  # Registry names are global and alphanumeric: derived from the subscription to stay stable.
  acr_name = "elastictriage${substr(replace(var.subscription_id, "-", ""), 0, 8)}"

  tags = {
    app        = var.name
    managed-by = "terraform"
  }

  apps = var.native_image == null ? {} : merge(
    {
      native = { name = "${var.name}-native", min = 0, max = var.max_replicas }
    },
    # Pinned capacity for the fixed-versus-elastic benchmark. Billed while it exists.
    var.fixed_capacity_app ? {
      fixed = { name = "${var.name}-fixed", min = 1, max = 1 }
    } : {},
  )
}

resource "azurerm_resource_group" "this" {
  name     = "rg-${var.name}"
  location = var.location
  tags     = local.tags
}

resource "azurerm_container_registry" "this" {
  name                = local.acr_name
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = local.tags
}

resource "azurerm_log_analytics_workspace" "this" {
  name                = "log-${var.name}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  sku                 = "PerGB2018"
  retention_in_days   = 30
  # Caps ingestion, hence the bill, if logs ever run away.
  daily_quota_gb = 1
  tags           = local.tags
}

resource "azurerm_container_app_environment" "this" {
  name                       = "cae-${var.name}"
  resource_group_name        = azurerm_resource_group.this.name
  location                   = azurerm_resource_group.this.location
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id
  tags                       = local.tags

  # Azure adds this profile to every new environment. Consumption only, no dedicated nodes:
  # billed per second of replica use, nothing when scaled to zero.
  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }
}

# User-assigned, so the pull permission exists before the first revision starts.
resource "azurerm_user_assigned_identity" "runtime" {
  name                = "id-${var.name}-runtime"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tags                = local.tags
}

resource "azurerm_role_assignment" "acr_pull" {
  scope                = azurerm_container_registry.this.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.runtime.principal_id
  principal_type       = "ServicePrincipal"
}

# Role assignments take a minute to propagate; the first image pull would fail before that.
resource "time_sleep" "acr_pull_propagation" {
  create_duration = "60s"
  depends_on      = [azurerm_role_assignment.acr_pull]
}

resource "azurerm_container_app" "this" {
  for_each                     = local.apps
  name                         = each.value.name
  resource_group_name          = azurerm_resource_group.this.name
  container_app_environment_id = azurerm_container_app_environment.this.id
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  tags                         = local.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.runtime.id]
  }

  registry {
    server   = azurerm_container_registry.this.login_server
    identity = azurerm_user_assigned_identity.runtime.id
  }

  ingress {
    external_enabled = true
    target_port      = 8080
    transport        = "auto"
    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    min_replicas = each.value.min
    max_replicas = each.value.max

    http_scale_rule {
      name                = "http-concurrency"
      concurrent_requests = tostring(var.concurrent_requests)
    }

    container {
      name   = "app"
      image  = var.native_image
      cpu    = var.cpu
      memory = var.memory

      # No request before the rules are compiled.
      startup_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/readyz"
        interval_seconds        = 1
        timeout                 = 1
        failure_count_threshold = 30
      }

      readiness_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/readyz"
        interval_seconds        = 5
        timeout                 = 2
        failure_count_threshold = 3
        success_count_threshold = 1
      }

      liveness_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/healthz"
        interval_seconds        = 15
        timeout                 = 2
        failure_count_threshold = 3
      }
    }
  }

  lifecycle {
    # Releases are rolled out by `make azure-deploy` (new revision by digest, then smoke test).
    ignore_changes = [template[0].container[0].image]
  }

  depends_on = [time_sleep.acr_pull_propagation]
}

resource "azurerm_consumption_budget_subscription" "this" {
  name            = "budget-${var.name}"
  subscription_id = "/subscriptions/${data.azurerm_client_config.current.subscription_id}"
  amount          = var.budget_amount
  time_grain      = "Monthly"

  time_period {
    start_date = coalesce(var.budget_start_date, formatdate("YYYY-MM-01'T'00:00:00Z", plantimestamp()))
  }

  dynamic "notification" {
    for_each = {
      "50"  = "Actual"
      "90"  = "Actual"
      "100" = "Forecasted"
    }
    content {
      enabled        = true
      threshold      = tonumber(notification.key)
      threshold_type = notification.value
      operator       = "GreaterThanOrEqualTo"
      contact_roles  = ["Owner"]
      contact_emails = var.budget_contact_emails
    }
  }

  lifecycle {
    ignore_changes = [time_period]
  }
}
