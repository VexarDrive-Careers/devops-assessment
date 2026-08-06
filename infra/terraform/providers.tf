terraform {
  required_version = ">= 1.7.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.110"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Remote state, not local .tfstate. Using an Azure Storage backend keeps
  # state out of git and lets CI/CD apply safely from a stateless runner.
  # Bootstrap this storage account/container once by hand (or via a small
  # separate "bootstrap" stack) before pointing this backend at it - a
  # backend block cannot provision its own storage.
  backend "azurerm" {
    # Values intentionally left out here and passed via `-backend-config`
    # at `terraform init` time (see infra/terraform/README.md), so the
    # same code works across dev/staging/prod without editing this file:
    #   terraform init \
    #     -backend-config="resource_group_name=vexar-tfstate-rg" \
    #     -backend-config="storage_account_name=vexartfstate<unique>" \
    #     -backend-config="container_name=tfstate" \
    #     -backend-config="key=fleet-ping-<env>.tfstate"
  }
}

provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy    = false
      recover_soft_deleted_key_vaults = true
    }
  }
}
