from pathlib import Path

from pydantic import SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict

# backend/app/settings.py → the repo root, where contracts/ lives.
_REPO = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):
    """Read from environment variables (see .env.example at the repo root)."""

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "postgresql+psycopg://localhost/vocal_vyapar"
    # Cloud Run: DATABASE_URL has no password (the Cloud SQL socket is in ?host=), and DB_PASSWORD comes from
    # the secret ledger-db-password, so the password never sits in a plain setting.
    db_password: SecretStr | None = None
    demo_shop_id: str = "shop-demo"
    seed_path: str = str(_REPO / "contracts/seed/demo_shop.json")

    # Sign-in (app/deps.py). Firebase checks need only the project id.
    firebase_project_id: str = "vocalvyapar"
    worker_sa_email: str | None = None  # the VM's service account, once Niranjan creates it
    worker_audience: str | None = None  # this service's exact Cloud Run URL
    worker_auth_dev: bool = False  # local only: accept X-VV-User without a worker token

    # LiveKit (app/livekit.py). On Cloud Run these come from Secret Manager: livekit-url, livekit-api-key,
    # livekit-api-secret. Without them POST /livekit/token answers 503 `not_configured`.
    livekit_url: str | None = None
    livekit_api_key: SecretStr | None = None
    livekit_api_secret: SecretStr | None = None
    livekit_agent_name: str = "vocal-vyapar-agent"  # R2: the name the worker registers with

    # CORS for the app's web build (app/main.py). CORS_ORIGINS is comma-separated, exact origins; local
    # testing is any port on plain http localhost / 127.0.0.1. Set either to tighten it later.
    cors_origins: str = "https://vocalvyapar.web.app,https://vocalvyapar.firebaseapp.com"
    cors_origin_regex: str = r"http://(localhost|127\.0\.0\.1)(:\d{1,5})?"

    @property
    def cors_origin_list(self) -> list[str]:
        return [origin.strip() for origin in self.cors_origins.split(",") if origin.strip()]


settings = Settings()
