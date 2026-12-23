"""Authentication tests."""

from __future__ import annotations


def test_health_is_public(app_client):
    client = app_client["client"]
    r = client.get("/health")
    assert r.status_code == 200
    assert r.json() == {"ok": True}


def test_ping_requires_auth(app_client):
    client = app_client["client"]
    token = app_client["settings"].token

    # No token -> 401 {"error":"unauthorized"}
    r = client.get("/api/ping")
    assert r.status_code == 401
    assert r.json() == {"error": "unauthorized"}

    # Wrong token -> 401
    r = client.get("/api/ping", headers={"X-Api-Token": "wrong"})
    assert r.status_code == 401
    assert r.json() == {"error": "unauthorized"}

    # Header token -> 200
    r = client.get("/api/ping", headers={"X-Api-Token": token})
    assert r.status_code == 200
    assert r.json()["ok"] is True

    # Query token -> 200
    r = client.get("/api/ping?token=" + token)
    assert r.status_code == 200
    assert r.json()["ok"] is True


def test_ping_shape(app_client):
    client = app_client["client"]
    token = app_client["settings"].token
    r = client.get("/api/ping", headers={"X-Api-Token": token})
    body = r.json()
    assert body["ok"] is True
    assert body["serverName"] == "Test Server"
    assert body["version"] == 1
    assert isinstance(body["trackCount"], int)
