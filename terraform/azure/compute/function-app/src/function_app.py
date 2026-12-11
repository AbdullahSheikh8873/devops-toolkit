"""Sample Azure Function (Python v2 programming model).

GET /api/hello?name=Ada  ->  {"message": "Hello, Ada!", ...}
"""
import json
import logging
import os
from datetime import datetime, timezone

import azure.functions as func

app = func.FunctionApp(http_auth_level=func.AuthLevel.FUNCTION)


@app.route(route="hello", methods=["GET", "POST"])
def hello(req: func.HttpRequest) -> func.HttpResponse:
    name = req.params.get("name")
    if not name:
        try:
            name = req.get_json().get("name")
        except ValueError:
            name = None
    name = name or "world"

    logging.info("hello called for %s", name)
    body = {
        "message": f"Hello, {name}!",
        "time": datetime.now(timezone.utc).isoformat(),
        "instance": os.environ.get("WEBSITE_INSTANCE_ID", "local")[:12],
    }
    return func.HttpResponse(json.dumps(body), mimetype="application/json")


@app.route(route="health", auth_level=func.AuthLevel.ANONYMOUS, methods=["GET"])
def health(req: func.HttpRequest) -> func.HttpResponse:
    return func.HttpResponse("ok")
