# Offline check of expiry parsing and selection: python test_ttlreport.py (or pytest)
import datetime
import sys
import types

sys.modules.setdefault("boto3", types.SimpleNamespace(client=None))
from ttlreport import classify, instance_id, parse_expiry, stoppable  # noqa: E402

TODAY = datetime.date(2026, 12, 5)
ARN = "arn:aws:ec2:ap-south-1:123456789012:instance/"


def r(arn, **tags):
    return {"ResourceARN": arn, "Tags": [{"Key": k.replace("_", "-"), "Value": v} for k, v in tags.items()]}


def test_parse():
    assert parse_expiry("2026-12-01") == datetime.date(2026, 12, 1)
    assert parse_expiry("2026-12-01T18:00:00Z") == datetime.date(2026, 12, 1)
    assert parse_expiry("7d") is None


def test_classify():
    res = [r(ARN + "i-old", expires_on="2026-12-01"), r(ARN + "i-new", expires_on="2027-01-01"),
           r(ARN + "i-today", ttl="2026-12-05"), r("arn:aws:s3:::scratch", ttl="soon"),
           r(ARN + "i-old", expires_on="2026-12-01")]  # listed twice (two tag keys): counted once
    expired, unreadable = classify(res, ["expires-on", "ttl"], TODAY)
    assert [a for a, _, _ in expired] == [ARN + "i-old"]
    assert unreadable == [("arn:aws:s3:::scratch", "ttl", "soon")]


def test_stop_rules():
    assert instance_id(ARN + "i-1") == "i-1" and instance_id("arn:aws:s3:::b") is None
    assert stoppable({"State": {"Name": "running"}})
    assert not stoppable({"State": {"Name": "stopped"}})
    assert not stoppable({"State": {"Name": "running"}, "InstanceLifecycle": "spot"})
    assert not stoppable({"State": {"Name": "running"}, "Tags": [{"Key": "aws:autoscaling:groupName", "Value": "g"}]})


if __name__ == "__main__":
    test_parse(); test_classify(); test_stop_rules(); print("ok")
