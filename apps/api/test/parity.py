"""Compare both implementations on one loopback-only synthetic fixture."""
import json
import os
from contextlib import asynccontextmanager
from pathlib import Path
import re
import sys
from urllib.error import HTTPError
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

import asyncpg
from fastapi.testclient import TestClient


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        raise AssertionError("Unexpected redirect in local pilot")


worker, socket = sys.argv[1:]
if not re.fullmatch(r"http://127\.0\.0\.1:\d+", worker) or not re.fullmatch(r"127\.0\.0\.1:\d+", socket):
    raise SystemExit("Local test endpoints required")
os.environ["PYTHON_DOTENV_DISABLED"] = "1"
os.environ["DATABASE_URL"] = f"postgresql://postgres:pilot@{socket}/postgres?sslmode=disable"
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "backend_ai"))
from main import app  # noqa: E402

local = build_opener(ProxyHandler({}), NoRedirect())


def call_worker(method, path, headers, body=None):
    req = Request(worker + path, method=method, headers={**headers, "Content-Type": "application/json"},
                  data=None if body is None else json.dumps(body).encode())
    try:
        result = local.open(req, timeout=10)
    except HTTPError as error:
        result = error
    with result:
        return result.status, json.load(result)


@asynccontextmanager
async def fixture_connection(app):
    # PGlite multiplexes one backend session. Avoid asyncpg pool RESET ALL
    # between requests while workerd is using the same disposable session.
    db = await asyncpg.connect(os.environ["DATABASE_URL"], command_timeout=5, timeout=5, statement_cache_size=0)
    app.state.db_pool = db
    try:
        yield
    finally:
        db.terminate()


app.router.lifespan_context = fixture_connection
with TestClient(app) as legacy:
    # Ephemeral test identities must survive a switch in either direction.
    old = legacy.post("/auth/anonymous").json()
    _, new = call_worker("POST", "/auth/anonymous", {})
    headers = {"Authorization": "Bearer " + old["access_token"]}
    other = {"Authorization": "Bearer " + new["access_token"]}

    def compare(path, expected=200, auth=headers):
        status, actual = call_worker("GET", "/strength/" + path, auth)
        before = legacy.get("/strength/" + path, headers=auth)
        assert status == before.status_code == expected, (path, status, before.status_code)
        assert actual == before.json(), f"Response mismatch for {path}"
        return actual

    compare("seasons/current")
    compare("profile/me", auth=other)
    compare("rank/me", auth=other)
    compare("records/me?season_id=invalid", 400)
    compare("leaderboard?limit=101", 422)
    compare("records/me?recent_limit=-1", 422)
    compare("rank/me?season_id=00000000-0000-0000-0000-000000000001", 404)
    compare("profile/me", 401, {})
    for invalid in [{}, {"lift_type": "bench", "weight_kg": 100, "reps": 13}]:
        status, result = call_worker("POST", "/strength/lifts", headers, invalid)
        response = legacy.post("/strength/lifts", headers=headers, json=invalid)
        assert status == response.status_code == 422 and result == response.json()
    opt_in = {"competition_opted_in": True, "leaderboard_opt_in": True}
    assert legacy.put("/strength/profile/me", headers=headers, json=opt_in).status_code == 200
    compare("profile/me")
    for index, lift in enumerate(["squat", "bench", "deadlift"]):
        body = {"lift_type": lift, "weight_kg": 90 + index, "reps": 5, "session_date": "2026-06-09"}
        if index == 0:
            assert legacy.post("/strength/lifts", json=body, headers=headers).status_code == 201
        else:
            assert call_worker("POST", "/strength/lifts", headers, body)[0] == 201
        compare("records/me?recent_limit=3")
        compare("rank/me")
    compare("leaderboard?limit=2&offset=1")
    assert legacy.put("/strength/profile/me", headers=headers, json={"leaderboard_opt_in": False}).status_code == 200
    assert compare("rank/me")["reason"] == "leaderboard_hidden"
    opt_out = {"competition_opted_in": False, "leaderboard_opt_in": False}
    assert legacy.put("/strength/profile/me", headers=headers, json=opt_out).status_code == 200
    assert compare("rank/me")["reason"] == "not_opted_in"
    assert compare("records/me")["records"]["total_1rm_kg"] is not None
    compare("leaderboard")
    print("FastAPI / Worker parity passed for both auth directions, shared writes, ranking and opt-out.")

    def compare_legacy(path, expected=200, auth=headers, method="GET", body=None):
        url = "/competition/" + path
        status, actual = call_worker(method, url, auth, body)
        before = legacy.request(method, url, headers=auth, json=body)
        assert status == before.status_code == expected, (path, status, before.status_code)
        assert actual == before.json(), (path, actual, before.json())
        return actual

    compare_legacy("seasons/current")
    compare_legacy("profile/me", auth=other)
    compare_legacy("me/stats", auth=other)
    compare_legacy("me/stats?season_id=invalid", 400)
    compare_legacy("leaderboard?limit=0", 422)
    compare_legacy("leaderboard", 401, {})
    compare_legacy("leaderboard-visibility", 400, other, "POST", {"visible": True})
    compare_legacy("opt-in", 400, other, "POST", {"display_alias": "!"})
    compare_legacy("submit", 400, other, "POST", {"lift_type": "bench", "weight_kg": 100, "reps": 13})
    compare_legacy("submit", 400, other, "POST", {"lift_type": "bench", "weight_kg": 301, "reps": 13})
    compare_legacy("submit", 400, other, "POST", {"lift_type": "curl", "weight_kg": 100, "reps": 5})
    compare_legacy("submit", 400, other, "POST", {"lift_type": "bench", "weight_kg": 100, "reps": 5})

    body = {"display_alias": "합성리프터-2"}
    status, opted_in = call_worker("POST", "/competition/opt-in", other, body)
    assert status == 200 and opted_in == compare_legacy("profile/me", auth=other)
    compare_legacy("opt-in", 409, headers, "POST", body)
    for index, lift in enumerate(["squat", "bench", "deadlift"]):
        body = {"lift_type": lift, "weight_kg": 80 + index, "reps": 5, "session_date": "2026-06-09"}
        if index == 0:
            response = legacy.post("/competition/submit", headers=other, json=body)
            status, submission = response.status_code, response.json()
        else:
            status, submission = call_worker("POST", "/competition/submit", other, body)
        assert status == 200 and submission["submission"]["session_date"] == "2026-06-09", (status, submission)
        stats = compare_legacy("me/stats", auth=other)
        assert submission["bests"] == stats["bests"]
        assert submission["total_1rm_kg"] == stats["total_1rm_kg"]
    def visible_on_board():
        return "합성리프터-2" in {row["display_alias"] for row in compare_legacy("leaderboard")["entries"]}

    assert visible_on_board()
    assert call_worker("POST", "/competition/leaderboard-visibility", other, {"visible": False})[0] == 200
    assert not visible_on_board()
    assert legacy.post("/competition/leaderboard-visibility", headers=other, json={"visible": True}).status_code == 200
    assert visible_on_board()
    assert call_worker("POST", "/competition/opt-out", other)[0] == 200
    assert not visible_on_board()
    assert compare_legacy("me/stats", auth=other)["total_1rm_kg"] is not None
    print("FastAPI / Worker /competition parity passed for legacy writes, stats and leaderboard privacy.")
