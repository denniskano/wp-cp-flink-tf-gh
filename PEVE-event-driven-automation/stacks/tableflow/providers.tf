terraform {
  required_version = ">= 1.5.0"

  required_providers {
    confluent = {
      source  = "confluentinc/confluent"
      # azure ADLS Gen2 ≥2.54; unity ≥2.64; biglake_metastore y GCS ≥2.87
      version = ">= 2.87.0"
    }
  }

  backend "azurerm" {
    # key, storage_account_name, container, access_key: terraform init -backend-config
  }
}

provider "confluent" {
  cloud_api_key        = var.confluent_cloud_api_key
  cloud_api_secret     = var.confluent_cloud_api_secret
  tableflow_api_key    = var.tableflow_api_key
  tableflow_api_secret = var.tableflow_api_secret
}
