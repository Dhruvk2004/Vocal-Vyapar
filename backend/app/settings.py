from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict

# backend/app/settings.py → the repo root, where contracts/ lives.
_REPO = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):
    """Read from environment variables (see .env.example at the repo root)."""

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "postgresql+psycopg://localhost/vocal_vyapar"
    demo_shop_id: str = "shop-demo"
    seed_path: str = str(_REPO / "contracts/seed/demo_shop.json")


settings = Settings()
