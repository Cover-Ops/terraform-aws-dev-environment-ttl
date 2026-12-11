# A daily report of development resources past their expires-on date, in Mumbai. Report only.
locals {
  project     = "acme"
  environment = "development"
  owner       = "platform@acme.example"
}

provider "aws" {
  region = "ap-south-1"

  default_tags {
    tags = {
      Project     = local.project
      Environment = local.environment
      Owner       = local.owner
      CostCentre  = "engineering"
      ManagedBy   = "terraform"
    }
  }
}

module "dev_ttl" {
  source = "../.."
  # After publishing: source = "github.com/Cover-Ops/terraform-aws-dev-environment-ttl?ref=v0.1.0"

  project                = local.project
  environment            = local.environment
  owner                  = local.owner
  report_emails          = [local.owner]
  stop_expired_instances = false
}
