"""HTTP entry point for strength competitions, authentication and food lookup."""
from contextlib import asynccontextmanager
import os

from dotenv import load_dotenv
from fastapi import FastAPI, Request

from routers.auth import router as auth_router
from routers.big3_competition import router as big3_competition_router
from routers.foods import router as foods_router
from routers.strength_competition import router as strength_competition_router
from services.database import close_db_pool, get_pool, init_db_pool
from services.supabase_jwt import supabase_jwks_configured

load_dotenv()


@asynccontextmanager
async def lifespan(app: FastAPI):
    await init_db_pool(app)
    try:
        yield
    finally:
        await close_db_pool(app)


app = FastAPI(title="Gains & Guide API", lifespan=lifespan)
app.include_router(auth_router)
app.include_router(foods_router)
app.include_router(strength_competition_router)
app.include_router(big3_competition_router)


@app.get("/")
def read_root(request: Request) -> dict:
    return {
        "status": "online",
        "message": "Gains & Guide API",
        "features": {
            "auth_jwt": bool(os.getenv("AUTH_JWT_SECRET", "").strip()),
            "supabase_jwt": supabase_jwks_configured(),
            "database": get_pool(request.app) is not None,
        },
    }


if __name__ == "__main__":
    import uvicorn

    port = int(os.environ.get("PORT", 8080))
    uvicorn.run(app, host="0.0.0.0", port=port)
