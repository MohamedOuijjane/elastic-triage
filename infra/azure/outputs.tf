output "resource_group" {
  description = "Resource group of every resource."
  value       = azurerm_resource_group.this.name
}

output "acr_name" {
  description = "Container registry name."
  value       = azurerm_container_registry.this.name
}

output "acr_login_server" {
  description = "Registry host to tag and push images to."
  value       = azurerm_container_registry.this.login_server
}

output "environment" {
  description = "Container Apps environment."
  value       = azurerm_container_app_environment.this.name
}

output "apps" {
  description = "Container App names, by key."
  value       = { for key, app in azurerm_container_app.this : key => app.name }
}

output "urls" {
  description = "Public URL of each Container App."
  value       = { for key, app in azurerm_container_app.this : key => "https://${app.ingress[0].fqdn}" }
}

output "github_variables" {
  description = "Repository variables of the release workflow (identifiers, not secrets)."
  value = {
    AZURE_CLIENT_ID       = azurerm_user_assigned_identity.deploy.client_id
    AZURE_TENANT_ID       = azurerm_user_assigned_identity.deploy.tenant_id
    AZURE_SUBSCRIPTION_ID = var.subscription_id
    AZURE_RESOURCE_GROUP  = azurerm_resource_group.this.name
    AZURE_ACR_NAME        = azurerm_container_registry.this.name
  }
}
