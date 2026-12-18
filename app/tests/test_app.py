import json

from app import app


def client():
    app.config["TESTING"] = True
    return app.test_client()


def test_health():
    r = client().get("/health")
    assert r.status_code == 200
    assert r.data == b"OK"


def test_home_reports_version_and_target():
    r = client().get("/")
    assert r.status_code == 200
    body = json.loads(r.data)
    assert body["message"] == "Hybrid Cloud App"
    assert "version" in body and "target" in body
