output "tags" {
  description = "The mandatory tags. Pass them to your provider's default_tags so everything you build carries them."
  value       = local.tags
}

output "function_name" {
  description = "The report function. Run it from the Lambda console (Test) for a report now."
  value       = aws_lambda_function.fn.function_name
}

output "report_topic_arn" {
  description = "SNS topic the daily report is sent to."
  value       = aws_sns_topic.report.arn
}
