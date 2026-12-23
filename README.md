# Dev environment expiry (TTL) report

A CoverOps Marketplace kit. The demo environment built "for a week" still runs six months later. Tag what you spin up with **`expires-on=YYYY-MM-DD`** and every morning this kit emails everything whose date has passed, across every service the AWS Resource Groups Tagging API covers (EC2, RDS, S3, Lambda, ECS, EKS and more). It reports by default; it can **stop** expired EC2 instances if you switch that on, and it **never deletes or terminates** anything. Terraform ≥ 1.6 or OpenTofu ≥ 1.6, AWS provider 6.x. Apache 2.0.

> Status: **v0.1.0, tested on 2026-12-11**: applied, re-planned with no changes and destroyed on a sandbox AWS account (ap-south-1), nothing left behind. Run `terraform plan` before you apply it to your account.

## What it creates

| Resource | Why | Cost |
|---|---|---|
| Lambda function (Python, arm64, 128 MB) | Finds resources with an expiry tag in the past; stops EC2 only if you opt in | Free tier (one short run a day) |
| IAM role: read tags and instances; `ec2:StopInstances` only with `stop_expired_instances = true` and only on instances carrying an expiry tag | Least privilege, and no delete or terminate permission at all | Free |
| SNS topic + email subscription per address | Delivers the report | Free tier |
| EventBridge Scheduler schedule, daily 09:00 IST | Runs it | Free |
| CloudWatch log group, 30 days | Each run's report | Free tier |

**Estimated monthly cost: ₹0** (estimate, at AWS list prices: inside the free tiers). The saving is whatever expired resources cost until someone notices.

## Mandatory tags
Everything the kit creates carries `Project`, `Environment`, `Owner`, `CostCentre`, `ManagedBy` and `Kit`.

## Before you apply
- Agree the rule with the team: every temporary resource gets `expires-on` (or `ttl`) set to a date, `YYYY-MM-DD`. A resource is listed from the day after that date. Values that are not dates are listed as unreadable so they get fixed.
- Keep `stop_expired_instances = false` at first. When on, only **running** EC2 instances with an expired tag are **stopped**; Spot instances and instances in Auto Scaling groups are skipped (the group would replace them). Disks stay and keep billing.
- Confirm the AWS subscription email for each address in `report_emails`.

## Use

```hcl
module "dev_ttl" {
  source = "github.com/Cover-Ops/terraform-aws-dev-environment-ttl?ref=v0.1.0"

  project       = "acme"
  environment   = "development"
  owner         = "platform@acme.example"
  report_emails = ["platform@acme.example"]
}
```

Then tag: `expires-on = "2026-12-31"`. Full example: [`examples/basic`](examples/basic).

## Inputs

| Name | Description | Default |
|---|---|---|
| `project` | Short name of the product or company, used in names and the Project tag (lowercase, digits, hyphens). | required |
| `environment` | Which environment this is: production, staging or development. | required |
| `owner` | Who answers for spend on what this kit manages: a team or a person's email. Goes in the Owner tag. | required |
| `cost_centre` | Cost centre or budget line for the CostCentre tag, e.g. engineering. | `engineering` |
| `report_emails` | Who gets the daily report. Each address must confirm the AWS subscription email once. | required |
| `regions` | Regions to check, e.g. ["ap-south-1", "ap-south-2"]. [] means the region the kit is applied in. | `[]` |
| `ttl_tag_keys` | Tag keys that hold an expiry date (YYYY-MM-DD). A resource is expired the day after that date. 1 to 5 distinct keys, no `aws:` prefix. | `["expires-on", "ttl"]` |
| `stop_expired_instances` | Stop running EC2 instances whose expiry date has passed (never terminate; Spot and Auto Scaling instances are skipped). false only reports. | `false` |
| `schedule` | When the report runs (EventBridge Scheduler expression, Asia/Kolkata time). | `cron(0 9 * * ? *)` |
| `extra_tags` | More tags to add to everything this kit creates. | `{}` |

## Outputs
`tags`, `function_name`, `report_topic_arn`.

## Before you destroy
Destroy stops the reports. Instances it stopped stay stopped; start them by hand if needed.

## Good to know
- Extend a resource by changing its tag to a later date.
- The Tagging API only sees resources that carry at least one tag, which every tagged resource does.
- `python test_ttlreport.py` checks the date parsing and selection offline.
- `terraform test` checks the Terraform side the same way: no AWS credentials, no resources, no cost. It asserts that the default role can only read, publish and write its own logs, that no Terminate or Delete action ever appears, and that opting in adds `ec2:StopInstances` only on this account's instances carrying an expiry tag. Needs Terraform 1.7+ (the module itself runs on 1.6).

## Support
Open an issue on GitHub. Want Coverops engineers to apply it for you? See the setup service on marketplace.coverops.dev.
