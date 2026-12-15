# Deployment guide

> **Status:** the local Python run, the tests and the Terraform `fmt`/`validate` checks were run on the authoring machine. The Docker image build, container smoke test and Compose + Prometheus stack are run by GitHub Actions (`ci.yml`), and the GHCR publish by `cd.yml`; see the Actions tab for their actual results. **The Cloud Run steps below have NOT been executed against a real GCP project.** They describe the intended procedure, and the Terraform has only been validated, never planned or applied.

## 1. Local Docker

```bash
docker build -t fde-07-production-deployment .
docker run --rm -p 8000:8000 fde-07-production-deployment
# UI:      http://localhost:8000/        (paste an ILLUSTRATIVE demo key, e.g. demo-support-key)
# Health:  curl -s localhost:8000/health
scripts/smoke_test.sh                     # checks /health, /query (401 + answer), UI, /metrics
```

Image properties (see `Dockerfile`):

- Two stages. The builder installs the five pinned runtime packages into `/opt/venv`; the runtime stage copies only that venv plus `app/`, `corpus/` and `config/`. Tests, eval data and docs are excluded via `.dockerignore`.
- Runs as UID 10001 (non-root). Only `/app/data` is writable by that user.
- `HEALTHCHECK` calls `/health` with the standard library, so no curl is installed in the image.
- Honours `$PORT` (Cloud Run sets it). uvicorn is started with `exec`, so it is PID 1 and gets SIGTERM directly.
- Optional real LLM: `-e LLM_PROVIDER=anthropic -e ANTHROPIC_API_KEY=...`. Without a key the app falls back to the local extractive answerer.

## 2. Docker Compose (+ optional Prometheus)

```bash
docker compose up --build                          # app only
docker compose --profile monitoring up --build     # app + Prometheus on :9090
```

- The app container is read-only, with a named volume for `/app/data` (traces survive restarts) and a tmpfs for `/tmp`.
- Provider keys can go in a local `.env` (gitignored; see `.env.example`). It is optional.
- Prometheus (`monitoring/prometheus.yml`) scrapes `app:8000/metrics` every 15 s. It is behind a Compose profile, so it only starts when asked for.

## 3. CI/CD flow

```mermaid
flowchart LR
    PR[pull request / push] --> CI
    subgraph CI [ci.yml]
        L[ruff lint + format] --> T[pytest + retrieval check]
        T --> B[docker build]
        B --> S[container smoke test<br/>/health /query UI /metrics<br/>non-root, HEALTHCHECK, $PORT]
        T --> C[compose + Prometheus<br/>target is up]
        TF[terraform fmt + validate]
    end
    MAIN[push to main / tag v*] --> CD
    subgraph CD [cd.yml]
        P[build + push<br/>ghcr.io/priyeshrk03/fde-07-production-deployment] --> G{vars.GCP_PROJECT_ID set?}
        G -- no --> SKIP[deploy job skipped]
        G -- yes --> WIF[auth via Workload Identity Federation] --> AR[copy image to Artifact Registry] --> RUN[deploy to Cloud Run]
    end
```

- **CI** runs on every push to `main` and on pull requests.
- **CD** runs on push to `main`, on `v*.*.*` tags and manually. It pushes the image to GHCR with `GITHUB_TOKEN` (`packages: write`). Tags: full commit SHA, branch name, semver for tags, and `latest` on the default branch.
- The **deploy job** has `if: vars.GCP_PROJECT_ID != ''`. Until that repository variable exists, it is skipped and the workflow still succeeds. It copies the image from GHCR to Artifact Registry, because Cloud Run pulls from Artifact Registry.

## 4. Cloud Run (NOT YET EXECUTED; intended procedure)

Prerequisites: a GCP project with billing, `gcloud` and Terraform ≥ 1.6, and permission to create IAM, Artifact Registry, Secret Manager and Cloud Run resources.

1. **Configure Terraform.**
   ```bash
   cd infra/terraform
   cp terraform.tfvars.example terraform.tfvars   # set project_id; the file is gitignored
   terraform init
   ```
2. **Create the registry, secrets and identities first** (the service needs a secret version and an image to exist):
   ```bash
   terraform apply -target=google_artifact_registry_repository.images \
     -target=google_secret_manager_secret.api_keys -target=google_service_account.runtime
   ```
3. **Add the production API-key file** as a secret version. Generate new keys; do not reuse the ILLUSTRATIVE demo keys. The format is the same as `config/api_keys.json` (SHA-256 hashes only).
   ```bash
   gcloud secrets versions add fde07-rag-api-keys --data-file=./prod_api_keys.json
   ```
   For a remote LLM, add the provider to `llm_secret_env_vars`, apply, then `gcloud secrets versions add fde07-rag-anthropic-api-key --data-file=-`.
4. **Push a first image** to Artifact Registry:
   ```bash
   gcloud auth configure-docker us-central1-docker.pkg.dev
   docker pull ghcr.io/priyeshrk03/fde-07-production-deployment:latest
   docker tag  ghcr.io/priyeshrk03/fde-07-production-deployment:latest us-central1-docker.pkg.dev/<PROJECT_ID>/fde07/fde07-rag:latest
   docker push us-central1-docker.pkg.dev/<PROJECT_ID>/fde07/fde07-rag:latest
   ```
5. **Apply everything:** `terraform apply`. The outputs give `service_url`, `github_workload_identity_provider` and `github_deploy_service_account`.
6. **Enable CD deploys** in GitHub → Settings → Secrets and variables → Actions:
   - Variables: `GCP_PROJECT_ID` (required to switch the job on), optionally `GCP_REGION`, `CLOUD_RUN_SERVICE`, `GAR_REPOSITORY`, and `CLOUD_RUN_PUBLIC=true` if the service allows unauthenticated access (enables the post-deploy health check).
   - Secrets: `GCP_WORKLOAD_IDENTITY_PROVIDER` and `GCP_DEPLOY_SERVICE_ACCOUNT` (from the Terraform outputs). No JSON key file is needed.
7. **Verify:** `curl -s $(terraform output -raw service_url)/health`. With `allow_unauthenticated = false` (the default), add `-H "Authorization: Bearer $(gcloud auth print-identity-token)"`.

### What the Terraform creates

| Resource | Purpose |
|---|---|
| `google_project_service` × 6 | Enables Run, Artifact Registry, Secret Manager, IAM, IAM Credentials, STS |
| `google_artifact_registry_repository` | Docker repo, keeps the 10 most recent versions |
| `google_service_account.runtime` | Identity the container runs as; can only read its own secrets |
| `google_secret_manager_secret` | `<service>-api-keys` (mounted as a file at `/secrets/api-keys/api_keys.json`) and optional provider-key secrets (injected as env vars). Values are never in Terraform |
| `google_cloud_run_v2_service` | Port 8000, 1 vCPU / 512 Mi, 0–3 instances, concurrency 40, startup + liveness probes on `/health`, `LLM_PROVIDER`, `API_KEYS_FILE`, `TRACE_DB` |
| `google_cloud_run_v2_service_iam_member` | Optional public invoker (`allow_unauthenticated`) |
| `github_oidc.tf` | Optional WIF pool/provider restricted to one repo, deployer SA with AR writer, `run.developer` on this service, and actAs on the runtime SA |

`lifecycle.ignore_changes` on the container image means Terraform creates the service but CD rolls out new images afterwards, so the two don't fight.

### Known gaps in the Cloud Run setup

- `TRACE_DB=/tmp/traces.db` is instance-local and lost on scale-down. Persistent traces would need Cloud SQL or exporting traces to Cloud Logging/BigQuery.
- `/metrics` is not scraped on Cloud Run; Google Managed Prometheus or a sidecar collector would be needed.
- Terraform state is local; a GCS backend is sketched in `versions.tf` but not configured.
