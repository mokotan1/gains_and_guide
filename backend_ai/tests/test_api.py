"""Exercise the production router wiring without connecting to any service."""
import os
import unittest
from unittest.mock import patch

from fastapi.testclient import TestClient

from services.auth_jwt import issue_anonymous_token

with patch.dict(os.environ, {"PYTHON_DOTENV_DISABLED": "1"}, clear=True):
    from main import app


class ApiContract(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch.dict(os.environ, {}, clear=True))
        self.client = self.enterContext(TestClient(app))

    def test_only_supported_routes_are_exposed(self):
        paths = app.openapi()["paths"]
        self.assertEqual(
            {path.split("/")[1] for path in paths},
            {"", "auth", "strength", "competition", "foods"},
        )
        self.assertIn("post", paths["/strength/lifts"])
        self.assertIn("get", paths["/foods/search"])
        self.assertIn("get", paths["/competition/leaderboard"])
        self.assertEqual(self.client.get("/").json()["status"], "online")

    def test_unauthenticated_requests_never_reach_the_database(self):
        for path in ("/strength/profile/me", "/competition/profile/me"):
            with self.subTest(path=path):
                self.assertEqual(self.client.get(path).status_code, 503)
                with patch.dict(os.environ, {"AUTH_JWT_SECRET": "s" * 40}):
                    self.assertEqual(self.client.get(path).status_code, 401)
                    invalid = {"Authorization": "Bearer invalid"}
                    self.assertEqual(self.client.get(path, headers=invalid).status_code, 401)

    def test_expired_token_is_rejected(self):
        os.environ["AUTH_JWT_SECRET"] = "t" * 40
        token, _ = issue_anonymous_token(os.environ["AUTH_JWT_SECRET"], ttl_days=-1)
        response = self.client.get("/strength/profile/me", headers={"Authorization": f"Bearer {token}"})
        self.assertEqual(response.status_code, 401)
        self.assertEqual(response.json()["detail"], "Token expired")

    def test_both_competition_routes_use_the_issued_identity(self):
        os.environ["AUTH_JWT_SECRET"] = "s" * 40
        token = self.client.post("/auth/anonymous").json()["access_token"]
        headers = {"Authorization": f"Bearer {token}"}
        for path in ("/strength/profile/me", "/competition/profile/me"):
            response = self.client.get(path, headers=headers)
            self.assertEqual(response.status_code, 503)
            self.assertIn("DATABASE_URL", response.json()["detail"])

    def test_supabase_identity_is_accepted_without_an_anonymous_secret(self):
        with patch("routers.auth_deps.supabase_jwks_configured", return_value=True), patch(
            "routers.auth_deps.try_verify_supabase_subject", return_value="test-user"
        ) as verify:
            response = self.client.get("/strength/profile/me", headers={"Authorization": "Bearer test"})
        verify.assert_called_once_with("test")
        self.assertIn("DATABASE_URL", response.json()["detail"])
