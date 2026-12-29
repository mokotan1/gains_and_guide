"""Supabase Auth JWT 검증 (JWKS, RS256/ES256). 익명 HS256과 병행 가능."""

from __future__ import annotations

import logging
import os

import jwt
from jwt import PyJWKClient

logger = logging.getLogger(__name__)


def _jwks_settings() -> tuple[str, str] | None:
    url = os.getenv("SUPABASE_JWKS_URL", "").strip()
    issuer = os.getenv("SUPABASE_JWT_ISS", "").strip()
    return (url, issuer) if url and issuer else None


def supabase_jwks_configured() -> bool:
    return _jwks_settings() is not None


def try_verify_supabase_subject(token: str) -> str | None:
    """
    유효한 Supabase access JWT면 sub 반환, 아니면 None (다른 방식 검증 시도용).
    """
    settings = _jwks_settings()
    if settings is None:
        return None
    url, issuer = settings
    try:
        jwks_client = PyJWKClient(url)
        signing_key = jwks_client.get_signing_key_from_jwt(token)
        payload = jwt.decode(
            token,
            signing_key.key,
            algorithms=["RS256", "ES256"],
            audience=os.getenv("SUPABASE_JWT_AUD", "").strip() or "authenticated",
            issuer=issuer,
        )
        sub = payload.get("sub")
        return str(sub) if sub else None
    except jwt.exceptions.PyJWTError as e:
        logger.debug("not a valid Supabase JWT: %s", e)
        return None
    except Exception as e:
        logger.warning("Supabase JWKS verification error: %s", e)
        return None
