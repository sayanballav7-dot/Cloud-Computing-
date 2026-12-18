import json
import os


def lambda_handler(event, context):
    return {
        "statusCode": 200,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(
            {
                "message": "Hybrid Cloud App (Lambda)",
                "version": os.environ.get("APP_VERSION", "dev"),
                "target": os.environ.get("DEPLOY_TARGET", "aws-lambda"),
            }
        ),
    }
