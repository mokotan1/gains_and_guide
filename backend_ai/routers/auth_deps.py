"""대회 API에서 사용하는 익명 JWT 및 Supabase 인증."""
from __future__ import annotations

import logging

import jwt
from fastapi import HTTPException, Request

from services.auth_jwt import jwt_secret, verify_bearer_token
from services.supabase_jwt import supabase_jwks_configured, try_verify_supabase_subject

logger = logging.getLogger(__name__)


def require_competition_subject(request: Request) -> str:
    secret = jwt_secret()
    use_supabase = supabase_jwks_configured()
    if not secret and not use_supabase:
        raise HTTPException(
            status_code=503,
            detail="Competition API requires AUTH_JWT_SECRET or Supabase JWKS env",
        )
    auth = request.headers.get("Authorization") or ""
    if not auth.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Authorization Bearer token required")
    token = auth[7:].strip()

    if use_supabase:
        sub = try_verify_supabase_subject(token)
        if sub is not None:
            return sub

    if secret:
        try:
            return verify_bearer_token(token, secret)
        except jwt.ExpiredSignatureError:
            raise HTTPException(status_code=401, detail="Token expired") from None
        except jwt.InvalidTokenError as e:
            logger.debug("invalid jwt: %s", e)
            raise HTTPException(status_code=401, detail="Invalid token") from None

    raise HTTPException(status_code=401, detail="Invalid token")
