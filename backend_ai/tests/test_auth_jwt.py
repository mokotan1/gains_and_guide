"""JWT 익명 토큰 발급·검증."""

from __future__ import annotations

import unittest

import jwt

from services.auth_jwt import issue_anonymous_token, verify_bearer_token


class TestAuthJwt(unittest.TestCase):
    def test_issue_and_verify_roundtrip(self) -> None:
        secret = "a" * 40
        token, sub = issue_anonymous_token(secret)
        self.assertTrue(sub.startswith("anon_"))
        got = verify_bearer_token(token, secret)
        self.assertEqual(got, sub)

    def test_wrong_secret_fails(self) -> None:
        token, _ = issue_anonymous_token("a" * 40)
        with self.assertRaises(jwt.InvalidTokenError):
            verify_bearer_token(token, "b" * 40)


if __name__ == "__main__":
    unittest.main()
