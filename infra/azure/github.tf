# Release pipeline identity: GitHub Actions signs in with its OIDC token, exchanged for a
# short-lived Azure token. No client secret or certificate exists anywhere.
#
# Federated credentials match the token subject exactly (no wildcard), so the pipeline runs in
# a GitHub environment whose deployment rule only admits v* tags: the subject is then the same
# for every release.

resource "azurerm_user_assigned_identity" "deploy" {
  name                = "id-${var.name}-deploy"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "github" {
  name                      = "github-${var.github_environment}"
  user_assigned_identity_id = azurerm_user_assigned_identity.deploy.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = "https://token.actions.githubusercontent.com"
  subject                   = "repo:${var.github_repository}:environment:${var.github_environment}"
}

# Least privilege: push images, roll out revisions, and hand the runtime identity to the apps.
resource "azurerm_role_assignment" "deploy" {
  for_each = {
    acr_push      = { scope = azurerm_container_registry.this.id, role = "AcrPush" }
    apps          = { scope = azurerm_resource_group.this.id, role = "Container Apps Contributor" }
    identity_user = { scope = azurerm_user_assigned_identity.runtime.id, role = "Managed Identity Operator" }
  }
  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = azurerm_user_assigned_identity.deploy.principal_id
  principal_type       = "ServicePrincipal"
}
