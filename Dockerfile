# syntax=docker/dockerfile:1
# Production image for the fde-04 RAG app (vendored). Two stages: dependencies are installed into a
# virtualenv in the builder, and only that venv plus the app files are copied into the runtime stage.
ARG PYTHON_VERSION=3.12

FROM python:${PYTHON_VERSION}-slim AS builder
ENV PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1
RUN python -m venv /opt/venv
ENV PATH=/opt/venv/bin:$PATH
COPY requirements.txt .
RUN pip install -r requirements.txt

FROM python:${PYTHON_VERSION}-slim AS runtime
ARG APP_VERSION=dev
LABEL org.opencontainers.image.title="fde-07-production-deployment" \
      org.opencontainers.image.description="Dispute Ops Knowledge Assistant (FDE portfolio project 7)" \
      org.opencontainers.image.source="https://github.com/priyeshrk03/fde-07-production-deployment" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.version="${APP_VERSION}"

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH=/opt/venv/bin:$PATH \
    PORT=8000 \
    LLM_PROVIDER=local \
    TRACE_DB=/app/data/traces.db

RUN groupadd --system --gid 10001 app \
 && useradd --system --uid 10001 --gid app --no-create-home --shell /usr/sbin/nologin app

WORKDIR /app
COPY --from=builder /opt/venv /opt/venv
COPY app ./app
COPY corpus ./corpus
COPY config ./config
# Only data/ (SQLite traces) is writable by the app user; code and config stay root-owned.
RUN mkdir -p /app/data && chown app:app /app/data

USER 10001:10001
EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD ["python", "-c", "import os, urllib.request; urllib.request.urlopen('http://127.0.0.1:%s/health' % os.environ.get('PORT', '8000'), timeout=2)"]
# exec so uvicorn is PID 1 and receives SIGTERM (Cloud Run / docker stop) directly.
CMD ["sh", "-c", "exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT} --proxy-headers --forwarded-allow-ips='*' --no-server-header"]
