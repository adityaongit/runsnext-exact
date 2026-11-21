#!/usr/bin/env bash
set -euo pipefail

exec python3 - "$@" <<'PY'
import datetime
import hashlib
import hmac
import http.client
import json
import os
import sys
import uuid
from urllib.parse import urlsplit

if len(sys.argv) != 2 or sys.argv[1] not in ("workflow-start", "approval-ready"):
    sys.exit("Usage: circleci-signal.sh workflow-start|approval-ready")

kind = sys.argv[1]
try:
    endpoint = urlsplit(os.environ["RUNSNEXT_WEBHOOK_URL"])
    secret = os.environ["RUNSNEXT_WEBHOOK_SECRET"]
    workflow = str(uuid.UUID(os.environ["CIRCLE_WORKFLOW_ID"]))
    suffix = "start" if kind == "workflow-start" else f"approval:{os.environ['CIRCLE_JOB']}"
    endpoint_id = endpoint.path.removeprefix("/v1/webhooks/")
    if (endpoint.scheme != "https" or not endpoint.hostname or not secret
            or endpoint.username is not None or endpoint.password is not None
            or endpoint.query or endpoint.fragment
            or not endpoint.path.startswith("/v1/webhooks/")):
        raise ValueError
    uuid.UUID(endpoint_id)
    port = endpoint.port
except (KeyError, ValueError):
    sys.exit("Set a valid runsnext HTTPS webhook URL and signing secret in the CircleCI project.")

body = json.dumps({
    "id": f"{workflow}:{suffix}",
    "type": kind,
    "happenedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="milliseconds"),
    "workflowId": workflow,
}, separators=(",", ":")).encode()
signature = hmac.new(secret.encode(), body, hashlib.sha256).hexdigest()
connection = http.client.HTTPSConnection(endpoint.hostname, port, timeout=8)
try:
    connection.request("POST", endpoint.path, body, {
        "Content-Type": "application/json",
        "X-Runsnext-Signature": f"v1={signature}",
    })
    response = connection.getresponse()
    if response.status != 202:
        sys.exit(f"runsnext signal rejected (HTTP {response.status}).")
except (OSError, http.client.HTTPException):
    sys.exit("Could not deliver the runsnext signal.")
finally:
    connection.close()
PY
