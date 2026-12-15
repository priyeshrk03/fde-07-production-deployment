#!/usr/bin/env bash
# Black-box smoke test against a running instance (container, compose or uvicorn).
#   BASE_URL=http://localhost:8000 API_KEY=demo-support-key scripts/smoke_test.sh
set -euo pipefail
BASE_URL="${BASE_URL:-http://localhost:8000}"
API_KEY="${API_KEY:-demo-support-key}"
fail() { echo "SMOKE FAIL: $*" >&2; exit 1; }

for i in $(seq 1 30); do
  curl -fsS "$BASE_URL/health" >/dev/null 2>&1 && break
  [ "$i" = 30 ] && fail "/health not reachable at $BASE_URL"
  sleep 1
done

health=$(curl -fsS "$BASE_URL/health")
echo "health: $health"
echo "$health" | python3 -c 'import json,sys; b=json.load(sys.stdin); assert b["status"]=="ok" and b["chunks"]>0, b' || fail "/health body"

code=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE_URL/query" -H 'Content-Type: application/json' -d '{"question":"refund"}')
[ "$code" = 401 ] || fail "/query without key returned $code, expected 401"

answer=$(curl -fsS -X POST "$BASE_URL/query" -H "X-API-Key: $API_KEY" -H 'Content-Type: application/json' \
  -d '{"question":"Can I refund a transaction that has an open chargeback?"}')
echo "query: $answer"
echo "$answer" | python3 -c 'import json,sys; b=json.load(sys.stdin); assert b["answer"] and not b["abstained"] and b["citations"], b' || fail "/query body"

curl -fsS "$BASE_URL/" | grep -q 'id="ask-form"' || fail "UI page at / missing chat form"
curl -fsS "$BASE_URL/static/app.js" | grep -q 'fetch("/query"' || fail "UI script missing /query call"
curl -fsS "$BASE_URL/metrics" | grep -q '^rag_requests_total' || fail "/metrics missing rag_requests_total"
echo "SMOKE OK: /health, /query (401 + answer), UI, /metrics"
