# fde-07-production-deployment: Dispute Ops Knowledge Assistant, production-ready

> Part of **Priyesh Singh's Forward Deployed Engineer (FDE) learning portfolio**. This is **project 7 of 7**. Portfolio index: https://github.com/priyeshrk03/fde-portfolio

Scoped from the course: Master Full-Stack Docker & CI/CD – Build a Production-Ready Pipeline, freeCodeCamp (https://www.youtube.com/watch?v=lEcULR30-GM). I used the course only to decide the scope. None of its code is copied here.

This project takes the RAG knowledge assistant from project 4 and packages it for production: a small web UI so it is a full-stack app, a hardened multi-stage Docker image, a Compose stack with optional Prometheus, GitHub Actions CI/CD that publishes to GHCR, and a Terraform sketch for GCP Cloud Run.

> **The application code is vendored from [fde-04-enterprise-rag](https://github.com/priyeshrk03/fde-04-enterprise-rag)** (copied without its git history). Retrieval, access control, auth, observability and the pluggable LLM layer are described in that repo. Project 7 adds the UI (`app/static/`, the `/` route and security headers in `app/main.py`) and everything around deployment.

> **No cloud deployment has happened.** The Cloud Run path is written and the Terraform passes `terraform validate`, but it has not been planned or applied against a real GCP project. The CD deploy job is switched off until GCP variables and secrets are configured.

> **ILLUSTRATIVE DATA.** The corpus and the demo API keys are fictional. Replace the keys for any real deployment.

## The problem

A working prototype on a laptop is not something a client can use. An FDE has to hand over a service that:

1. builds the same way every time and runs anywhere (container),
2. is checked automatically on every change, including the built image, not just the unit tests (CI),
3. ships a versioned, traceable artifact on merge (CD to a registry, tagged by commit),
4. can be stood up in the client's cloud from code, with secrets kept out of the repo (IaC + Secret Manager),
5. is operable: health checks, structured logs, metrics, and a rollback procedure (runbook).

## Architecture

```mermaid
flowchart LR
    subgraph Dev [GitHub]
        CODE[main branch] --> CI[ci.yml<br/>ruff, pytest, docker build,<br/>container smoke test,<br/>compose + Prometheus,<br/>terraform validate]
        CODE --> CD[cd.yml]
        CD --> GHCR[(GHCR<br/>ghcr.io/priyeshrk03/<br/>fde-07-production-deployment)]
        CD -.->|only if vars.GCP_PROJECT_ID set<br/>WIF auth, no JSON keys| AR
    end
    subgraph GCP [GCP: Terraform sketch, NOT applied]
        AR[(Artifact Registry)] --> RUN[Cloud Run v2 service<br/>0-3 instances, probes on /health]
        SM[(Secret Manager<br/>api_keys.json, LLM keys)] -->|file mount / env| RUN
        SA[runtime service account] --- RUN
    end
    subgraph Local [Local: docker compose]
        APP[app container<br/>non-root, read-only,<br/>HEALTHCHECK] --> PROM[Prometheus<br/>optional profile]
    end
    USER[Browser: chat UI at /] -->|X-API-Key| RUN
    USER -->|X-API-Key| APP
    PROM -->|scrape /metrics| APP
```

Inside the container:

```mermaid
flowchart LR
    B[Browser] -->|GET /| UI[static index.html + app.js<br/>strict CSP]
    B -->|POST /query, X-API-Key| API[FastAPI app.main:app]
    API --> AUTH[API-key auth] --> RAG[ACL-filtered hybrid retrieval<br/>+ local extractive answerer<br/>or Claude / Gemini / OpenAI]
    API --> OBS[JSON logs, /metrics, SQLite traces]
```

## Repository layout

```
app/                      vendored fde-04 app; app/static/ (chat UI) is new
corpus/, config/          ILLUSTRATIVE docs and demo API-key hashes (needed at runtime)
tests/                    fde-04 tests + tests/test_ui.py
Dockerfile                multi-stage, non-root, HEALTHCHECK, honours $PORT
docker-compose.yml        app + optional Prometheus (profile: monitoring)
monitoring/prometheus.yml scrape config for /metrics
scripts/smoke_test.sh     black-box test used by CI against the running container
.github/workflows/        ci.yml and cd.yml
infra/terraform/          Cloud Run, Artifact Registry, Secret Manager, IAM, WIF (sketch)
docs/deployment.md        local, compose, CI/CD and Cloud Run steps
docs/runbook.md           health checks, logs, incidents, rollback
```

## How to run

**Without Docker** (Python 3.11+):

```bash
python -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt
uvicorn app.main:app --port 8000
# open http://localhost:8000/ and paste a demo key, e.g. demo-support-key
```

**Docker / Compose:**

```bash
docker build -t fde-07-production-deployment . && docker run --rm -p 8000:8000 fde-07-production-deployment
docker compose up --build                          # app only
docker compose --profile monitoring up --build     # app + Prometheus at http://localhost:9090
BASE_URL=http://localhost:8000 scripts/smoke_test.sh
```

**Pre-built image** (published by CD; see the Actions tab and the repo's Packages section for whether the latest run succeeded):

```bash
docker run --rm -p 8000:8000 ghcr.io/priyeshrk03/fde-07-production-deployment:latest
```

ILLUSTRATIVE demo keys (only their hashes are stored): `demo-support-key`, `demo-finance-key`, `demo-legal-key`, `demo-admin-key`, `demo-support-finance-key`. Each user only sees the documents their groups allow. For example, a support user asking about the write-off threshold gets "I don't know", because that is finance-only content.

The default `LLM_PROVIDER=local` needs no API keys. To use a hosted model, set `LLM_PROVIDER=anthropic|gemini|openai` and the matching key (locally via `.env`, on Cloud Run via Secret Manager).

**Cloud Run:** see [docs/deployment.md](docs/deployment.md#4-cloud-run-not-yet-executed-intended-procedure). Not executed yet.

## Tests and checks

| Check | Where | Result |
|---|---|---|
| `pytest -q` (58 vendored tests + 8 UI tests) | local run, Python 3.13 | 66 passed |
| `ruff check .` and `ruff format --check .` | local | clean |
| `python scripts/retrieval_check.py` | local | same output as in fde-04 (13 answerable: hit@1 12/13, hit@3 13/13; 3/3 abstain; 0 ACL leaks, on 16 self-labelled ILLUSTRATIVE queries) |
| `scripts/smoke_test.sh` against uvicorn | local | SMOKE OK |
| `terraform fmt -check` and `terraform validate` | local, Terraform 1.17.3, google provider 7.46.2 | passed |
| Docker build, container smoke test, non-root, HEALTHCHECK, `$PORT` | GitHub Actions `ci.yml` | see the Actions tab (the authoring machine has no Docker) |
| Compose stack + Prometheus target up | GitHub Actions `ci.yml` | see the Actions tab |
| Image publish to GHCR | GitHub Actions `cd.yml` | see the Actions tab |

The UI tests check that `/` is served without auth and with a strict Content-Security-Policy, that the static assets load, that the script calls `/query` with the `X-API-Key` header and never uses `innerHTML`, that no demo key is embedded in the page, and that `/query` returns every field the UI renders.

## Design decisions

- **Vendor, don't fork the history.** Project 7 is about delivery, so it copies a known-good app and keeps the diff small (UI plus headers). Project 4 remains the source of truth for the RAG logic.
- **Static UI served by FastAPI, no build step.** About 100 lines of plain JS, same origin as the API, so there is no CORS, no Node toolchain in the image, and a strict CSP (`default-src 'self'`). Server text is set with `textContent` only. The API key stays in memory and is never stored in the browser.
- **Multi-stage image on python:3.12-slim.** Build tooling stays in the builder; the runtime has the venv and app files only, runs as UID 10001, and code and config are root-owned and read-only to the app user. The health check uses Python's standard library, so curl isn't installed.
- **Test the artifact, not just the code.** CI runs the same `scripts/smoke_test.sh` against the built container that anyone can run locally, and checks non-root, HEALTHCHECK and `$PORT` handling.
- **Prometheus is opt-in.** It sits behind a Compose profile, so `docker compose up` is just the app. CI still runs the full stack and asserts the scrape target is up.
- **GHCR for every build; Artifact Registry for Cloud Run.** GHCR needs only `GITHUB_TOKEN`, so CD works with zero setup. The deploy job copies the exact digest to Artifact Registry, where Cloud Run pulls from.
- **Keyless, guarded deploys.** The deploy job runs only when `vars.GCP_PROJECT_ID` is set, and authenticates via Workload Identity Federation restricted to this repository. There is no long-lived JSON key, and an unconfigured fork skips the job cleanly instead of failing.
- **Terraform owns infrastructure; CD owns the image.** `ignore_changes` on the container image prevents Terraform from rolling back what CD deployed.
- **Secrets never in code or state.** Terraform creates only the Secret Manager *containers*. Values are added with `gcloud`. `terraform.tfvars` is gitignored; only an example with placeholders is committed.

## Limitations

- **Not deployed.** No GCP project was used. The Terraform is validated but has never been planned or applied, so IAM or API-enablement ordering issues may only show up on a first real apply.
- **The Docker build is not run locally** (no Docker on the authoring machine). It is verified only by GitHub Actions.
- **Traces on Cloud Run are ephemeral** (`/tmp`, per instance), and `/metrics` is not scraped there. Production would need Cloud SQL or log-based traces, and Managed Prometheus.
- **Auth is still API keys from a file** (now mountable from Secret Manager). A real client would want SSO/OIDC, and `/metrics` should be restricted at the network level.
- **No load testing, no SLOs and no latency figures** have been measured for the container or Cloud Run.
- **No image scanning, SBOM or signing** in CI yet (e.g. Trivy, cosign), and Terraform state has no remote backend configured.
- All the retrieval limitations of project 4 apply (lexical retrieval, in-memory index, heuristic injection guard).

## License

MIT, see [LICENSE](LICENSE).
