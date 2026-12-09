"""Sample Lambda handler.

Works for direct invocation, Lambda Function URLs and API Gateway HTTP APIs
(payload format 2.0): it returns a JSON greeting plus a few request details.
"""

import json
import logging
import os

logger = logging.getLogger()
logger.setLevel(os.environ.get("LOG_LEVEL", "INFO"))

GREETING = os.environ.get("GREETING", "Hello from Lambda")


def lambda_handler(event, context):
    http = (event.get("requestContext") or {}).get("http") or {}
    body = {
        "message": GREETING,
        "function": context.function_name,
        "request_id": context.aws_request_id,
        "method": http.get("method"),
        "path": http.get("path") or event.get("rawPath"),
        "query": event.get("queryStringParameters") or {},
    }
    logger.info("request handled", extra={"path": body["path"], "method": body["method"]})

    return {
        "statusCode": 200,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(body),
    }
