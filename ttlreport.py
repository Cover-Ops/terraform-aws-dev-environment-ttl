"""CoverOps kit aws-dev-environment-ttl: report resources whose expiry tag (e.g. expires-on=2026-12-31) has passed.

Env: TOPIC_ARN, REGIONS (comma-separated), TAG_KEYS (comma-separated, e.g. "expires-on,ttl"),
STOP ("true" = stop expired running EC2 instances). Nothing is ever deleted or terminated.
Tag values are dates: YYYY-MM-DD (or a full ISO date-time); anything else is listed as unreadable.
"""
import datetime
import os

import boto3


def parse_expiry(value):
    try:
        return datetime.date.fromisoformat(value.strip()[:10])
    except ValueError:
        return None


def classify(resources, keys, today):
    """(expired, unreadable): lists of (arn, key, value) for resources carrying one of the keys."""
    expired, unreadable, seen = [], [], set()
    for r in resources:
        arn = r["ResourceARN"]
        if arn in seen:
            continue
        tags = {t["Key"]: t["Value"] for t in r.get("Tags", [])}
        for k in keys:
            if k in tags:
                seen.add(arn)
                d = parse_expiry(tags[k])
                if d is None:
                    unreadable.append((arn, k, tags[k]))
                elif d < today:
                    expired.append((arn, k, tags[k]))
                break
    return expired, unreadable


def instance_id(arn):
    return arn.split(":instance/")[1] if ":instance/" in arn else None


def stoppable(instance):
    """Running, not Spot, not in an Auto Scaling group (the group would replace it)."""
    tags = {t["Key"] for t in instance.get("Tags", [])}
    return (instance["State"]["Name"] == "running" and instance.get("InstanceLifecycle") != "spot"
            and "aws:autoscaling:groupName" not in tags)


def handler(event, context):
    keys = [k for k in os.environ["TAG_KEYS"].split(",") if k]
    stop = os.environ.get("STOP") == "true"
    today = datetime.datetime.now(datetime.timezone.utc).date()
    lines, failed, n_expired = [], [], 0
    for region in [r for r in os.environ["REGIONS"].split(",") if r]:
        tagging = boto3.client("resourcegroupstaggingapi", region_name=region)
        res = []
        for k in keys:
            for page in tagging.get_paginator("get_resources").paginate(TagFilters=[{"Key": k}]):
                res += page["ResourceTagMappingList"]
        expired, unreadable = classify(res, keys, today)
        n_expired += len(expired)
        stopped = {}
        ids = [i for i in (instance_id(a) for a, _, _ in expired) if i]
        if stop and ids:
            ec2 = boto3.client("ec2", region_name=region)
            insts = [i for rv in ec2.describe_instances(InstanceIds=ids)["Reservations"] for i in rv["Instances"]]
            for i in insts:
                if not stoppable(i):
                    stopped[i["InstanceId"]] = f"not stopped ({i['State']['Name']}, spot or Auto Scaling)"
                    continue
                try:
                    ec2.stop_instances(InstanceIds=[i["InstanceId"]])
                    stopped[i["InstanceId"]] = "STOPPED"
                except Exception as e:  # keep going; report at the end
                    failed.append(f"{i['InstanceId']}: {e}")
                    stopped[i["InstanceId"]] = f"stop failed: {type(e).__name__}"
        for arn, k, v in expired:
            note = stopped.get(instance_id(arn) or "", "")
            lines.append(f"EXPIRED {arn} ({k}={v})" + (f" -> {note}" if note else ""))
        for arn, k, v in unreadable:
            lines.append(f"UNREADABLE {arn} ({k}={v!r}, use YYYY-MM-DD)")
    head = (f"{n_expired} resources are past their expiry date.\n"
            + ("Expired running EC2 instances were stopped (never terminated).\n" if stop else
               "Report only: nothing was changed. Delete or extend each one, or set stop_expired_instances = true.\n"))
    body = head + "\n" + ("\n".join("  - " + l for l in lines) if lines else "Nothing expired.")
    boto3.client("sns").publish(TopicArn=os.environ["TOPIC_ARN"], Subject=f"Expired dev resources: {n_expired}", Message=body)
    print(body)
    if failed:
        raise RuntimeError(f"{len(failed)} instances not stopped: " + "; ".join(failed))
    return {"expired": n_expired}
