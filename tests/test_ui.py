"""Tests for the project-7 additions: the static chat UI and its security headers."""

from tests.conftest import KEYS, headers


def test_ui_served_without_auth(client):
    r = client.get("/")
    assert r.status_code == 200
    assert r.headers["content-type"].startswith("text/html")
    assert 'id="ask-form"' in r.text and 'id="api-key"' in r.text
    assert '<script src="/static/app.js"></script>' in r.text


def test_ui_has_security_headers(client):
    r = client.get("/")
    csp = r.headers["content-security-policy"]
    assert "default-src 'self'" in csp and "frame-ancestors 'none'" in csp
    assert r.headers["x-content-type-options"] == "nosniff"
    assert r.headers["referrer-policy"] == "no-referrer"


def test_static_assets_served(client):
    js = client.get("/static/app.js")
    assert js.status_code == 200 and "javascript" in js.headers["content-type"]
    css = client.get("/static/style.css")
    assert css.status_code == 200 and css.headers["content-type"].startswith("text/css")
    assert "content-security-policy" in js.headers
    assert client.get("/static/missing.js").status_code == 404


def test_js_calls_query_with_api_key_header_and_avoids_innerhtml(client):
    js = client.get("/static/app.js").text
    assert 'fetch("/query"' in js
    assert '"X-API-Key": apiKey' in js
    assert "innerHTML" not in js  # server text is rendered with textContent only


def test_ui_does_not_embed_demo_keys(client):
    page = client.get("/").text + client.get("/static/app.js").text
    for key in KEYS.values():
        assert key not in page


def test_ui_route_not_in_openapi_schema(client):
    paths = client.get("/openapi.json").json()["paths"]
    assert "/" not in paths and "/query" in paths


def test_csp_not_applied_to_api_routes(client):
    assert "content-security-policy" not in client.get("/health").headers


def test_query_response_has_fields_the_ui_renders(client):
    """The JS reads answer, abstained, citations[chunk_id,title,section], request_id, provider, latency_ms.total_ms."""
    body = client.post(
        "/query", json={"question": "How long do we have to respond to a chargeback?"}, headers=headers("support")
    ).json()
    assert isinstance(body["answer"], str) and body["answer"]
    assert isinstance(body["abstained"], bool)
    assert body["request_id"] and body["provider"] == "local"
    assert "total_ms" in body["latency_ms"]
    for c in body["citations"]:
        assert {"chunk_id", "title", "section"} <= set(c)
