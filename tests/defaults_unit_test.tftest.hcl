# Plan only, with throwaway credentials and the account lookups answered locally:
# no AWS call, no resources, no cost. Needs Terraform 1.7+ (the module itself runs on 1.6).
provider "aws" {
  region                      = "ap-south-1"
  access_key                  = "mock_access_key"
  secret_key                  = "mock_secret_key"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

override_data {
  target = data.aws_caller_identity.this
  values = {
    account_id = "123456789012"
  }
}

override_data {
  target = data.aws_partition.this
  values = {
    partition = "aws"
  }
}

# The topic ARN feeds both the function's environment and its send-report permission; without a
# known value the whole environment map is unknown at plan time and nothing can be asserted.
override_resource {
  target          = aws_sns_topic.report
  override_during = plan
  values = {
    arn = "arn:aws:sns:ap-south-1:123456789012:acme-development-dev-ttl"
  }
}

override_resource {
  target          = aws_cloudwatch_log_group.fn
  override_during = plan
  values = {
    arn = "arn:aws:logs:ap-south-1:123456789012:log-group:/aws/lambda/acme-development-dev-ttl"
  }
}

variables {
  project       = "acme"
  environment   = "development"
  owner         = "platform@acme.example"
  report_emails = ["platform@acme.example"]
}

run "reports_only_by_default" {
  command = plan

  # The whole promise of the default: no permission to stop, terminate or delete anything. The
  # rendered JSON is not readable at plan time (the document depends on resources that do not
  # exist yet), so assert on the statements the module configures.
  assert {
    condition = !anytrue([
      for s in data.aws_iam_policy_document.fn.statement :
      anytrue([for a in s.actions : !can(regex("^(tag:GetResources|ec2:DescribeInstances|sns:Publish|logs:(CreateLogStream|PutLogEvents))$", a))])
    ])
    error_message = "With stop_expired_instances = false the role must only read tags and instances, publish the report and write its own logs."
  }

  assert {
    condition     = aws_lambda_function.fn.environment[0].variables["STOP"] == "false"
    error_message = "The function must be told not to stop anything by default."
  }

  assert {
    condition     = aws_lambda_function.fn.environment[0].variables["TAG_KEYS"] == "expires-on,ttl"
    error_message = "Both default expiry tag keys should reach the function."
  }

  assert {
    condition     = aws_lambda_function.fn.environment[0].variables["REGIONS"] == "ap-south-1"
    error_message = "With regions = [] the function should check the region the kit is applied in."
  }

  assert {
    condition     = aws_cloudwatch_log_group.fn.name == "/aws/lambda/acme-development-dev-ttl"
    error_message = "The log group must match the function name, or the function cannot write to it."
  }

  assert {
    condition     = length(aws_sns_topic_subscription.email) == 1
    error_message = "One subscription per address in report_emails."
  }
}

run "opting_in_can_stop_only_tagged_instances" {
  command = plan

  variables {
    stop_expired_instances = true
    ttl_tag_keys           = ["expires-on"]
  }

  assert {
    condition = anytrue([
      for s in data.aws_iam_policy_document.fn.statement : contains(s.actions, "ec2:StopInstances")
    ])
    error_message = "stop_expired_instances = true needs ec2:StopInstances."
  }

  # Never terminate, whatever the switch says.
  assert {
    condition = !anytrue([
      for s in data.aws_iam_policy_document.fn.statement :
      anytrue([for a in s.actions : can(regex("Terminate|Delete", a))])
    ])
    error_message = "This kit never deletes or terminates: no such action belongs in the policy."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.fn.statement :
      alltrue([for r in s.resources : endswith(r, ":123456789012:instance/*")])
      && anytrue([for c in s.condition : c.variable == "aws:ResourceTag/expires-on"])
      if contains(s.actions, "ec2:StopInstances")
    ])
    error_message = "Stopping must be limited to this account's instances that carry an expiry tag."
  }

  assert {
    condition     = aws_lambda_function.fn.environment[0].variables["STOP"] == "true"
    error_message = "The function must be told the switch is on."
  }
}

run "rejects_tag_keys_that_iam_would_not_accept" {
  command = plan

  variables {
    ttl_tag_keys = ["expires on"]
  }

  expect_failures = [var.ttl_tag_keys]
}

run "rejects_tag_keys_that_name_the_same_iam_statement" {
  command = plan

  variables {
    ttl_tag_keys = ["expires-on", "expires.on"]
  }

  expect_failures = [var.ttl_tag_keys]
}

run "rejects_something_that_is_not_an_email" {
  command = plan

  variables {
    report_emails = ["platform.acme.example"]
  }

  expect_failures = [var.report_emails]
}
