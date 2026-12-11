# CoverOps Marketplace kit: dev environment expiry (TTL) report.
# Tag what you spin up for a demo or a test with expires-on=YYYY-MM-DD. Every morning an email lists
# everything whose date has passed, in any service the Resource Groups Tagging API covers. Report only
# by default; with stop_expired_instances = true expired running EC2 instances are stopped. Nothing is
# ever deleted or terminated. Apache 2.0.

data "aws_caller_identity" "this" {}
data "aws_partition" "this" {}
data "aws_region" "this" {}

locals {
  tags = merge(var.extra_tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    CostCentre  = var.cost_centre
    ManagedBy   = "terraform"
    Kit         = "coverops/aws-dev-environment-ttl"
  })
  name    = "${var.project}-${var.environment}-dev-ttl"
  regions = length(var.regions) > 0 ? var.regions : [data.aws_region.this.region]
}

resource "aws_sns_topic" "report" {
  name = local.name
  tags = local.tags
}

resource "aws_sns_topic_subscription" "email" {
  for_each  = toset(var.report_emails)
  topic_arn = aws_sns_topic.report.arn
  protocol  = "email"
  endpoint  = each.value
}

data "archive_file" "fn" {
  type        = "zip"
  source_file = "${path.module}/ttlreport.py"
  output_path = "${path.root}/.terraform/ttlreport.zip"
}

resource "aws_cloudwatch_log_group" "fn" {
  name              = "/aws/lambda/${local.name}"
  retention_in_days = 30
  tags              = local.tags
}

data "aws_iam_policy_document" "fn_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "fn" {
  name               = local.name
  assume_role_policy = data.aws_iam_policy_document.fn_trust.json
  tags               = local.tags
}

data "aws_iam_policy_document" "fn" {
  statement {
    sid       = "ReadOnly"
    actions   = ["tag:GetResources", "ec2:DescribeInstances"]
    resources = ["*"]
  }

  # Only when you opt in, and only instances that carry one of the expiry tags. Never terminate.
  dynamic "statement" {
    for_each = var.stop_expired_instances ? var.ttl_tag_keys : []
    content {
      sid       = "StopExpired${replace(title(replace(statement.value, "/[^A-Za-z0-9]+/", " ")), " ", "")}"
      actions   = ["ec2:StopInstances"]
      resources = ["arn:${data.aws_partition.this.partition}:ec2:*:${data.aws_caller_identity.this.account_id}:instance/*"]
      condition {
        test     = "Null"
        variable = "aws:ResourceTag/${statement.value}"
        values   = ["false"]
      }
    }
  }

  statement {
    sid       = "SendReport"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.report.arn]
  }

  statement {
    sid       = "OwnLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.fn.arn}:*"]
  }
}

resource "aws_iam_role_policy" "fn" {
  name   = "dev-ttl"
  role   = aws_iam_role.fn.id
  policy = data.aws_iam_policy_document.fn.json
}

resource "aws_lambda_function" "fn" {
  function_name    = local.name
  role             = aws_iam_role.fn.arn
  runtime          = "python3.13"
  architectures    = ["arm64"]
  handler          = "ttlreport.handler"
  filename         = data.archive_file.fn.output_path
  source_code_hash = data.archive_file.fn.output_base64sha256
  memory_size      = 128
  timeout          = 300

  environment {
    variables = {
      TOPIC_ARN = aws_sns_topic.report.arn
      REGIONS   = join(",", local.regions)
      TAG_KEYS  = join(",", var.ttl_tag_keys)
      STOP      = tostring(var.stop_expired_instances)
    }
  }

  tags       = local.tags
  depends_on = [aws_cloudwatch_log_group.fn, aws_iam_role_policy.fn]
}

data "aws_iam_policy_document" "scheduler_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.this.account_id]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  name               = "${local.name}-scheduler"
  assume_role_policy = data.aws_iam_policy_document.scheduler_trust.json
  tags               = local.tags
}

resource "aws_iam_role_policy" "scheduler" {
  name = "invoke"
  role = aws_iam_role.scheduler.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "lambda:InvokeFunction", Resource = aws_lambda_function.fn.arn }]
  })
}

# Schedules cannot carry tags; their group can.
resource "aws_scheduler_schedule_group" "this" {
  name = local.name
  tags = local.tags
}

resource "aws_scheduler_schedule" "daily" {
  name                         = "daily"
  group_name                   = aws_scheduler_schedule_group.this.name
  schedule_expression          = var.schedule
  schedule_expression_timezone = "Asia/Kolkata"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.fn.arn
    role_arn = aws_iam_role.scheduler.arn
    retry_policy {
      maximum_event_age_in_seconds = 3600
      maximum_retry_attempts       = 2
    }
  }
}
