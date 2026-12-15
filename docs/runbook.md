# Runbook: fde-07 Dispute Ops Knowledge Assistant

> Written for the intended Cloud Run deployment, which has **not** been executed yet. The local and Compose commands work as written.

## Health checks

| Check | Command | Healthy |
|---|---|---|
| Liveness/readiness | `curl -s $URL/health` | `{"status":"ok", "chunks": >0, ...}` |
| Container health (Docker) | `docker inspect -f '{{.State.Health.Status}}' <container>` | `healthy` |
| End-to-end | `BASE_URL=$URL scripts/smoke_test.sh` | `SMOKE OK ...` |
| Metrics | `curl -s $URL/metrics \| grep rag_` | counters present, `rag_auth_failures_total` not climbing |

`chunks: 0` means the corpus wasn't found (check `CORPUS_DIR`). If every request returns 401, the API-key file is missing or wrong (check `API_KEYS_FILE` and the mounted secret version).

Cloud Run probes `/health` at startup (every 3 s, up to 10 failures) and every 30 s for liveness. In Docker, the image `HEALTHCHECK` does the same every 30 s.

## Logs

The app logs one JSON line per request (`event: http_request`, `request_id`, `path`, `status`, `duration_ms`) plus one per query with retrieved doc ids and stage latencies.

```bash
docker logs -f <container>                       # local
docker compose logs -f app                       # compose
gcloud run services logs read fde07-rag --region us-central1 --limit 100
gcloud logging read 'resource.type="cloud_run_revision" AND jsonPayload.request_id="<id>"' --limit 20
```

Every response carries `X-Request-ID`. Ask the reporter for it, then search the logs or call `GET /traces/<id>` with the same user's key (admins see all traces). On Cloud Run, traces are per instance and ephemeral.

## Common incidents

| Symptom | Likely cause | Action |
|---|---|---|
| New revision never becomes ready | Startup probe failing: missing secret version, bad image, wrong port | `gcloud run revisions describe <rev>`, check logs; roll back (below) |
| All answers `provider: local` when a remote LLM is expected | Provider key missing; the app logs a warning and falls back | Add the secret version, check `LLM_PROVIDER`, redeploy |
| Spike in `rag_auth_failures_total` | Rotated or leaked keys, or a client misconfigured | Check logs by path and status; rotate the api-keys secret if leaked |
| Many abstentions | Questions outside the corpus, or corpus not loaded | Check `/health` chunk count and `rag_abstentions_total` |

## Rollback

**Cloud Run** keeps previous revisions:

```bash
gcloud run revisions list --service fde07-rag --region us-central1
gcloud run services update-traffic fde07-rag --region us-central1 --to-revisions <previous-revision>=100
```

The next successful CD deploy sends traffic back to the latest revision. To stop that, revert the bad commit on `main` instead, so CD builds and deploys the fixed code.

**By image:** every image in GHCR is tagged `sha-<full commit SHA>`, and CD tags the Artifact Registry copy with the bare commit SHA, so any earlier build can be redeployed:

```bash
gcloud run deploy fde07-rag --region us-central1 \
  --image us-central1-docker.pkg.dev/<PROJECT_ID>/fde07/fde07-rag:<good-sha>
```

**Local / Compose:** `docker run ghcr.io/priyeshrk03/fde-07-production-deployment:sha-<good-sha>`, or `git checkout <good-sha> && docker compose up --build`.

**Secrets:** to revert a bad api-keys version, re-add the last good content as a new version, then deploy a new revision so instances pick it up:

```bash
gcloud secrets versions access <good-version> --secret fde07-rag-api-keys | gcloud secrets versions add fde07-rag-api-keys --data-file=-
```
