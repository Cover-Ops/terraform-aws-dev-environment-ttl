variable "project" {
  description = "Short name of the product or company, used in names and the Project tag (lowercase, digits, hyphens)."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,30}$", var.project))
    error_message = "Use 2-31 characters: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "environment" {
  description = "Which environment this is: production, staging or development."
  type        = string
  validation {
    condition     = contains(["production", "staging", "development"], var.environment)
    error_message = "Use production, staging or development."
  }
}

variable "owner" {
  description = "Who answers for spend on what this kit manages: a team or a person's email. Goes in the Owner tag."
  type        = string
  validation {
    condition     = length(trimspace(var.owner)) > 0
    error_message = "Name an owner; an empty Owner tag tells nobody who pays."
  }
}

variable "cost_centre" {
  description = "Cost centre or budget line for the CostCentre tag, e.g. engineering."
  type        = string
  default     = "engineering"
}

variable "report_emails" {
  description = "Who gets the daily report. Each address must confirm the AWS subscription email once."
  type        = list(string)
  validation {
    condition     = length(var.report_emails) > 0
    error_message = "Give at least one email address."
  }
  validation {
    # SNS only tells you an address is wrong after apply, when the confirmation mail never arrives.
    condition     = alltrue([for e in var.report_emails : can(regex("^[^@\\s]+@[^@\\s.]+\\.[^@\\s]+$", e))])
    error_message = "Each entry must be an email address, e.g. platform@acme.example."
  }
}

variable "regions" {
  description = "Regions to check, e.g. [\"ap-south-1\", \"ap-south-2\"]. [] means the region the kit is applied in."
  type        = list(string)
  default     = []
  validation {
    condition     = alltrue([for r in var.regions : can(regex("^[a-z]{2}(-gov)?-[a-z]+-[0-9]$", r))])
    error_message = "Use region codes like ap-south-1 or us-east-1."
  }
}

variable "ttl_tag_keys" {
  description = "Tag keys that hold an expiry date (YYYY-MM-DD). A resource is expired the day after that date."
  type        = list(string)
  default     = ["expires-on", "ttl"]
  validation {
    condition     = length(var.ttl_tag_keys) >= 1 && length(var.ttl_tag_keys) <= 5
    error_message = "Give 1 to 5 tag keys."
  }
  validation {
    # Each key becomes an IAM condition and a statement id, so a stray character or a repeat
    # either makes IAM refuse the policy or silently drops one of the keys.
    condition     = alltrue([for k in var.ttl_tag_keys : can(regex("^[A-Za-z0-9][A-Za-z0-9_.:/=+@-]{0,127}$", k)) && !startswith(lower(k), "aws:")])
    error_message = "Each tag key: 1-128 characters starting with a letter or digit, from letters, digits and _ . : / = + - @, not the reserved aws: prefix."
  }
  validation {
    condition     = length(distinct([for k in var.ttl_tag_keys : lower(replace(k, "/[^A-Za-z0-9]+/", ""))])) == length(var.ttl_tag_keys)
    error_message = "Tag keys must be distinct, and must still differ once punctuation is stripped (they name the IAM statements)."
  }
}

variable "stop_expired_instances" {
  description = "Stop running EC2 instances whose expiry date has passed (never terminate; Spot and Auto Scaling instances are skipped). false only reports."
  type        = bool
  default     = false
}

variable "schedule" {
  description = "When the report runs (EventBridge Scheduler expression, Asia/Kolkata time)."
  type        = string
  default     = "cron(0 9 * * ? *)"
  validation {
    condition     = can(regex("^(cron|rate|at)\\(.+\\)$", var.schedule))
    error_message = "Use an EventBridge Scheduler expression: cron(...), rate(...) or at(...)."
  }
}

variable "extra_tags" {
  description = "More tags to add to everything this kit creates."
  type        = map(string)
  default     = {}
}
