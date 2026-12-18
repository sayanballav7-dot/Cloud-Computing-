"""Sample web app for the hybrid cloud project.

The same container image runs on AWS (EC2 behind an ALB, deployed by CodeDeploy)
and on-prem (Kubernetes, deployed by Argo CD). DEPLOY_TARGET tells it which side
it is running on, so you can see where a request was served from.
"""
import os
import socket

from flask import Flask, jsonify

app = Flask(__name__)

APP_VERSION = os.environ.get("APP_VERSION", "dev")
DEPLOY_TARGET = os.environ.get("DEPLOY_TARGET", "local")


@app.route("/")
def home():
    return jsonify(
        message="Hybrid Cloud App",
        version=APP_VERSION,
        target=DEPLOY_TARGET,
        host=socket.gethostname(),
    )


@app.route("/health")
def health():
    return "OK", 200


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "8080")))
