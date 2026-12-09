"""MFDS 15127578 search adapter. Never infer missing serving units or energy.

Official schema: https://www.data.go.kr/data/15127578/openapi.do
SERVING_SIZE is nutrient basis; AMT_NUM1 is kcal, not per-serving calories.
"""
from __future__ import annotations

import json
import math
import os
import re
from urllib.error import HTTPError, URLError
from urllib.parse import unquote, urlencode
from urllib.request import Request, urlopen

ENDPOINT = "https://apis.data.go.kr/1471000/FoodNtrCpntDbInfo03/getFoodNtrCpntDbInq03"
TIMEOUT_SECONDS = 8
MAX_RESULTS = 30
MAX_RESPONSE_BYTES = 2_000_000

# The API includes a separate vitamin A (μg) field at AMT_NUM15. The
# catalog and client keep only the vitamin A RAE field (AMT_NUM14).
NUTRIENT_FIELDS = {
    2: "w", 3: "p", 4: "f", 5: "as", 6: "c", 7: "su", 8: "fi",
    9: "ca", 10: "fe", 11: "ph", 12: "k", 13: "na", 14: "va",
    16: "re", 17: "bc", 18: "b1", 19: "b2", 20: "b3", 21: "vc",
    22: "vd", 23: "ch", 24: "sf", 25: "tf",
}
DECIMAL_AMOUNT = re.compile(r"[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?")


class FoodSearchUnavailable(Exception):
    pass


class FoodSearchUpstreamError(Exception):
    pass


def _text(value: object) -> str:
    return str(value).strip() if value is not None else ""


def _nutrients(row: dict) -> dict[str, float]:
    amounts = {}
    for field, code in NUTRIENT_FIELDS.items():
        raw = _text(row.get(f"AMT_NUM{field}"))
        if not DECIMAL_AMOUNT.fullmatch(raw):
            continue
        amount = float(raw)
        if math.isfinite(amount) and amount >= 0:
            amounts[code] = amount
    return amounts


def normalize_food(row: dict) -> dict | None:
    # Full match: do not silently read the g in a mixed/ambiguous serving description.
    basis = re.fullmatch(r"(\d+(?:\.\d+)?)\s*(g|ml)", _text(row.get("SERVING_SIZE")), re.I)
    if not basis:
        return None
    quantity = float(basis.group(1))
    raw_energy = row.get("AMT_NUM1")
    if isinstance(raw_energy, bool):
        return None
    try:
        energy = float(_text(raw_energy))
    except ValueError:
        return None
    if not math.isfinite(quantity) or quantity <= 0 or not math.isfinite(energy) or energy < 0:
        return None
    code, name = _text(row.get("FOOD_CD")), _text(row.get("FOOD_NM_KR"))
    if not code or not name:
        return None
    nutrients = _nutrients(row)
    return {
        "id": f"mfds:{code}", "name": name,
        "basisQuantity": quantity, "unit": basis.group(2).lower(),
        "basisCalories": energy, "source": "식품의약품안전처 식품영양성분DB",
        "manufacturer": _text(row.get("MAKER_NM")) or None,
        "sourceDate": _text(row.get("UPDATE_DATE")) or _text(row.get("RESEARCH_YMD")) or None,
        **({"nutrients": nutrients} if nutrients else {}),
    }


def parse_response(payload: object) -> list[dict]:
    if not isinstance(payload, dict):
        raise FoodSearchUpstreamError()
    response = payload.get("response", payload)
    if not isinstance(response, dict):
        raise FoodSearchUpstreamError()
    header = response.get("header")
    if not isinstance(header, dict):
        raise FoodSearchUpstreamError()
    code = _text(header.get("resultCode"))
    if code not in {"00", "0", "03"}:
        raise FoodSearchUpstreamError()
    if code == "03":  # documented NODATA_ERROR; auth/quota errors never become []
        return []
    body = response.get("body")
    if not isinstance(body, dict):
        raise FoodSearchUpstreamError()
    items = body.get("items")
    if items in (None, "", []):
        if _text(body.get("totalCount")) == "0":
            return []
        raise FoodSearchUpstreamError()
    if isinstance(items, dict):
        items = items.get("item")
        if isinstance(items, dict):
            items = [items]
    if not isinstance(items, list) or any(not isinstance(row, dict) for row in items):
        raise FoodSearchUpstreamError()
    results, seen = [], set()
    for row in items[:MAX_RESULTS]:
        food = normalize_food(row)
        if food and food["id"] not in seen:
            results.append(food)
            seen.add(food["id"])
    return results


def search_foods(query: str) -> list[dict]:
    key = os.getenv("MFDS_API_KEY", "").strip()
    if not key:
        raise FoodSearchUnavailable()
    # Accept either decoded or portal URL-encoded keys, encoding exactly once.
    params = urlencode({"serviceKey": unquote(key), "type": "json", "pageNo": 1,
                        "numOfRows": MAX_RESULTS, "FOOD_NM_KR": query})
    request = Request(f"{ENDPOINT}?{params}", headers={"Accept": "application/json"})
    try:
        with urlopen(request, timeout=TIMEOUT_SECONDS) as response:
            raw = response.read(MAX_RESPONSE_BYTES + 1)
        if len(raw) > MAX_RESPONSE_BYTES:
            raise FoodSearchUpstreamError()
        return parse_response(json.loads(raw.decode("utf-8-sig")))
    except (HTTPError, URLError, TimeoutError, OSError, UnicodeError, ValueError):
        # Never propagate exception text: upstream URL includes the service key.
        raise FoodSearchUpstreamError() from None
