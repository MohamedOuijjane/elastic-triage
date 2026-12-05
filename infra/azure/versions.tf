terraform {
  required_version = ">= 1.9"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.40"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.13"
    }
  }

  # Local state: a single operator on a trial subscription. Kept out of git by .gitignore.
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
  # Providers are registered once by `make azure-apply`, so that a plan changes nothing.
  resource_provider_registrations = "none"
}
