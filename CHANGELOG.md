# Changelog

Semantic versions. Every release lists its sandbox test result.

## Unreleased
- `ttl_tag_keys` entries are validated: AWS's tag character rules, no reserved `aws:` prefix, and no two keys that collapse to the same IAM statement id once punctuation is stripped. `expires-on` and `expires.on` together used to produce two statements both called `StopExpiredExpiresOn`, which IAM refuses.
- `report_emails` entries must look like email addresses, and `regions` entries like region codes: SNS and EventBridge only report a typo long after apply, when the confirmation mail never arrives. `schedule` must be a `cron(...)`, `rate(...)` or `at(...)` expression, and `owner` may not be blank.
- `terraform test` suite (plan only, no credentials, no resources, no cost): the default role can only read, publish and write its own logs; no Terminate or Delete action ever appears; opting in adds `ec2:StopInstances` only on this account's instances carrying an expiry tag.
- `examples/basic` declares its own `required_version` and provider range, so it stands alone as a root module.
- Sandbox test: **not run** (no AWS account touched in this change).

## 0.1.0 (2026-12-05)
- First release: a daily email of resources whose expires-on or ttl tag date has passed, across services, plus unreadable values. Report only; stop_expired_instances = true stops expired running EC2 instances (never Spot or Auto Scaling ones). Nothing is ever deleted or terminated.
- Sandbox test: **not run yet**.
