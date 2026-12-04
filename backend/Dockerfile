# Cloud Run image for the Ledger API (owner: Khushbu). Build from the repo root, so the seed comes along:
#   gcloud builds submit --config backend/cloudbuild.yaml --ignore-file backend/.gcloudignore .
# The same image runs the service and the ledger-seed job (python -m app.seed load|reset).
FROM python:3.12-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PORT=8080 \
    SEED_PATH=/srv/contracts/seed/demo_shop.json
WORKDIR /srv
COPY backend/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY contracts/seed ./contracts/seed
COPY backend/app ./app
RUN useradd --uid 10001 --no-create-home ledger
USER ledger
CMD ["sh", "-c", "exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT} --proxy-headers --forwarded-allow-ips='*'"]
