"""Supabase JWKS 설정 플래그 (네트워크 없음)."""

from __future__ import annotations

import os
import unittest
from unittest.mock import patch

from services.supabase_jwt import supabase_jwks_configured, try_verify_supabase_subject


class TestSupabaseJwtConfig(unittest.TestCase):
    def setUp(self) -> None:
        self.enterContext(patch.dict(os.environ, {}, clear=True))

    def test_configured_only_when_both_set(self) -> None:
        self.assertFalse(supabase_jwks_configured())
        os.environ["SUPABASE_JWKS_URL"] = "https://x.supabase.co/auth/v1/.well-known/jwks.json"
        self.assertFalse(supabase_jwks_configured())
        os.environ["SUPABASE_JWT_ISS"] = "  "
        with patch("services.supabase_jwt.PyJWKClient") as client:
            self.assertIsNone(try_verify_supabase_subject("synthetic"))
            client.assert_not_called()
        os.environ["SUPABASE_JWT_ISS"] = "https://x.supabase.co/auth/v1"
        self.assertTrue(supabase_jwks_configured())

    def test_verification_uses_the_same_settings(self) -> None:
        os.environ["SUPABASE_JWKS_URL"] = " https://example.test/jwks "
        os.environ["SUPABASE_JWT_ISS"] = " https://example.test/auth "
        for audience, expected in [("  ", "authenticated"), (" pilot ", "pilot")]:
            os.environ["SUPABASE_JWT_AUD"] = audience
            with patch("services.supabase_jwt.PyJWKClient") as client, patch(
                "services.supabase_jwt.jwt.decode", return_value={"sub": "demo"}
            ) as decode:
                self.assertEqual(try_verify_supabase_subject("synthetic"), "demo")
                client.assert_called_once_with("https://example.test/jwks")
                self.assertEqual(decode.call_args.kwargs, {
                    "algorithms": ["RS256", "ES256"], "audience": expected, "issuer": "https://example.test/auth",
                })


if __name__ == "__main__":
    unittest.main()
