from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Read from environment variables (see .env.example at the repo root)."""

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "postgresql+psycopg://localhost/vocal_vyapar"
    demo_shop_id: str = "shop-demo"


settings = Settings()
