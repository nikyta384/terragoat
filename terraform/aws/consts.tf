
data "aws_caller_identity" "current" {}

variable "company_name" {
  default = "acme"
}

variable "environment" {
  default = "dev"
}

locals {
  resource_prefix = {
    value = "${data.aws_caller_identity.current.account_id}-${var.company_name}-${var.environment}"
  }
}



variable "profile" {
  default = "default"
}

variable "region" {
  default = "us-west-2"
}

variable ami {
  type    = string
  default = "ami-09a5b0b7edf08843d"
}

variable "dbname" {
  type        = string
  description = "Name of the Database"
  default     = "db1"
}

variable "neptune-dbname" {
  type        = string
  description = "Name of the Neptune graph database"
  default     = "neptunedb1"
}

variable "es_allowed_role_arns" {
  type        = list(string)
  description = "Full ARNs of the IAM roles allowed to access the Elasticsearch domain"

  validation {
    condition = length(var.es_allowed_role_arns) > 0 && alltrue([
      for arn in var.es_allowed_role_arns : can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:role/[A-Za-z0-9+=,.@_/-]+$", arn))
    ])
    error_message = "Specify at least one full IAM role ARN. Wildcards and the account root are not allowed."
  }
}

variable "vault_addr" {
  type        = string
  description = "Vault address reachable from the web server, for example https://vault.example.com:8200"
}

variable "vault_role" {
  type        = string
  description = "Vault AWS auth role bound to the web server IAM role"
}
