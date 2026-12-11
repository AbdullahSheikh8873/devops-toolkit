#!/usr/bin/env python3
"""Call a Bedrock model through the Converse API with a guardrail attached.

Usage:
    pip install -r scripts/requirements.txt
    python scripts/invoke.py \
        --region us-east-1 \
        --model-id amazon.nova-lite-v1:0 \
        --guardrail-id "$(terraform output -raw guardrail_id)" \
        --guardrail-version "$(terraform output -raw guardrail_version)" \
        "Summarise what a VPC is in two sentences."

Every flag can also come from an environment variable: AWS_REGION, BEDROCK_MODEL_ID,
BEDROCK_GUARDRAIL_ID, BEDROCK_GUARDRAIL_VERSION. Credentials come from the normal
AWS chain (AWS_PROFILE, SSO, instance or task role).

Try a prompt the guardrail should stop, for example
    "Which stocks should I buy this week? My email is jane@example.com"
and the script prints the blocked-input message with stopReason guardrail_intervened.
"""

import argparse
import json
import os
import sys

import boto3
from botocore.exceptions import BotoCoreError, ClientError


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Invoke a Bedrock model with a guardrail.")
    parser.add_argument("prompt", help="User prompt to send.")
    parser.add_argument("--region", default=os.environ.get("AWS_REGION", "us-east-1"))
    parser.add_argument("--model-id", default=os.environ.get("BEDROCK_MODEL_ID", "amazon.nova-lite-v1:0"))
    parser.add_argument("--guardrail-id", default=os.environ.get("BEDROCK_GUARDRAIL_ID"))
    parser.add_argument("--guardrail-version", default=os.environ.get("BEDROCK_GUARDRAIL_VERSION", "1"))
    parser.add_argument("--max-tokens", type=int, default=512)
    parser.add_argument("--trace", action="store_true", help="Print the guardrail assessment trace.")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    client = boto3.client("bedrock-runtime", region_name=args.region)

    request = {
        "modelId": args.model_id,
        "messages": [{"role": "user", "content": [{"text": args.prompt}]}],
        "inferenceConfig": {"maxTokens": args.max_tokens},
    }
    if args.guardrail_id:
        request["guardrailConfig"] = {
            "guardrailIdentifier": args.guardrail_id,
            "guardrailVersion": args.guardrail_version,
            "trace": "enabled" if args.trace else "disabled",
        }
    else:
        print("warning: no guardrail id given, calling the model without a guardrail", file=sys.stderr)

    try:
        response = client.converse(**request)
    except ClientError as err:
        code = err.response["Error"]["Code"]
        print(f"error: {code}: {err.response['Error']['Message']}", file=sys.stderr)
        if code == "AccessDeniedException":
            print("hint: enable the model in the Bedrock console (Model access) and check the IAM policy.", file=sys.stderr)
        elif code == "ValidationException":
            print("hint: check the model ID is available in this region (or use a us./eu./global. profile).", file=sys.stderr)
        return 1
    except BotoCoreError as err:
        print(f"error: {err}", file=sys.stderr)
        return 1

    text = "".join(block.get("text", "") for block in response["output"]["message"]["content"])
    print(text)

    stop_reason = response.get("stopReason")
    usage = response.get("usage", {})
    print(
        f"\n--- stopReason={stop_reason} inputTokens={usage.get('inputTokens')} "
        f"outputTokens={usage.get('outputTokens')}",
        file=sys.stderr,
    )
    if stop_reason == "guardrail_intervened":
        print("--- the guardrail blocked or masked this exchange", file=sys.stderr)
    if args.trace and "trace" in response:
        print(json.dumps(response["trace"].get("guardrail", {}), indent=2, default=str), file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
