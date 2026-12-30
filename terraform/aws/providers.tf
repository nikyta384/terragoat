
provider "aws" {
  profile = var.profile
  region  = var.region
}

provider "aws" {
  alias      = "plain_text_access_keys_provider"
  region     = "us-west-1"
  access_key = "AKIAIOSFODNN7EXAMPLE"
  secret_key = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
}

# Address and token come from VAULT_ADDR and VAULT_TOKEN of whoever runs plan
provider "vault" {}

ephemeral "vault_kv_secret_v2" "db" {
  mount = "secret"
  name  = "terragoat/db"
}

terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.89.0"
    }
    vault = {
      source  = "hashicorp/vault"
      version = ">= 5.0.0"
    }
  }

  backend "s3" {
    encrypt = true
  }
}
