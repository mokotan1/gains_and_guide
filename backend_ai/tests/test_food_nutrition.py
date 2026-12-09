"""MFDS live search contract tests."""
import json
import os
import unittest
from unittest.mock import patch, MagicMock
from urllib.parse import parse_qs, urlparse
from urllib.error import URLError

from fastapi import FastAPI
from fastapi.testclient import TestClient
from routers.foods import router
from services.food_nutrition import normalize_food, parse_response, search_foods, FoodSearchUpstreamError


def row(**overrides):
    return {"FOOD_CD": "fixture", "FOOD_NM_KR": "검증용", "SERVING_SIZE": "100g", "AMT_NUM1": "120", **overrides}


def payload(items):
    return {"response": {"header": {"resultCode": "00"}, "body": {"items": {"item": items}, "totalCount": len(items)}}}


class FoodNutritionTests(unittest.TestCase):
    def test_verified_basis_and_optional_provenance(self):
        food = normalize_food(row(SERVING_SIZE="250mL", MAKER_NM="제조사", UPDATE_DATE="2026-01-01"))
        self.assertEqual((food["basisQuantity"], food["unit"], food["basisCalories"]), (250, "ml", 120))
        self.assertEqual(food["manufacturer"], "제조사")
        self.assertEqual(food["sourceDate"], "2026-01-01")
        self.assertEqual(normalize_food(row(AMT_NUM1="0"))["basisCalories"], 0)

    def test_mfds_nutrients_follow_the_live_schema(self):
        # Distinct values expose shifts between the API and the CSV columns.
        fields = {f"AMT_NUM{field}": str(field) for field in range(2, 26)}
        self.assertEqual(normalize_food(row(**fields))["nutrients"], {
            "w": 2, "p": 3, "f": 4, "as": 5, "c": 6, "su": 7, "fi": 8,
            "ca": 9, "fe": 10, "ph": 11, "k": 12, "na": 13, "va": 14,
            "re": 16, "bc": 17, "b1": 18, "b2": 19, "b3": 20, "vc": 21,
            "vd": 22, "ch": 23, "sf": 24, "tf": 25,
        })

    def test_nutrients_distinguish_source_zero_from_missing_or_invalid(self):
        food = normalize_food(row(AMT_NUM3=" 1.2 ", AMT_NUM4=" ", AMT_NUM6="-",
                                  AMT_NUM9=True, AMT_NUM10="-1", AMT_NUM12="NaN",
                                  AMT_NUM13="0", AMT_NUM14=None, AMT_NUM15="99",
                                  AMT_NUM19="0x10", AMT_NUM22="Infinity", AMT_NUM25=0))
        self.assertEqual(food["nutrients"], {"p": 1.2, "na": 0, "tf": 0})
        self.assertNotIn("nutrients", normalize_food(row()))

    def test_missing_energy_and_ambiguous_basis_are_rejected(self):
        for energy in ["-", "", None, "NaN", "inf", "-1", True]:
            self.assertIsNone(normalize_food(row(AMT_NUM1=energy)))
        for basis in ["100", "0g", "1인분", "100g/100ml", "1인분(200g)", "-", "100kg"]:
            self.assertIsNone(normalize_food(row(SERVING_SIZE=basis)))

    def test_response_single_list_empty_and_bad_status(self):
        self.assertEqual(len(parse_response(payload([row()]))), 1)
        p = payload([row()]); p["response"]["body"]["items"]["item"] = row()
        self.assertEqual(len(parse_response(p)), 1)
        self.assertEqual(parse_response({"header":{"resultCode":"00"},"body":{"items":"", "totalCount":0}}), [])
        for invalid in [{}, {"header":{"resultCode":"30"}}, {"header":{"resultCode":"00"}, "body":{}}, []]:
            with self.assertRaises(FoodSearchUpstreamError): parse_response(invalid)

    @patch.dict(os.environ, {"MFDS_API_KEY":"test%2Bkey%3D"})
    @patch("services.food_nutrition.urlopen")
    def test_mock_http_encodes_search_and_key_once_and_bounds(self, opener):
        opener.return_value.__enter__.return_value.read.return_value = json.dumps(payload([row()])).encode()
        self.assertEqual(len(search_foods("밥 & 국")), 1)
        request = opener.call_args.args[0]
        query = parse_qs(urlparse(request.full_url).query)
        self.assertEqual(query["FOOD_NM_KR"], ["밥 & 국"])
        self.assertEqual(query["serviceKey"], ["test+key="])
        self.assertEqual(query["numOfRows"], ["30"])
        self.assertEqual(opener.call_args.kwargs["timeout"], 8)

    def test_router_missing_configuration_is_503(self):
        app = FastAPI(); app.include_router(router)
        with patch.dict(os.environ, {"MFDS_API_KEY":""}), TestClient(app) as client:
            response = client.get("/foods/search", params={"q":"밥"})
        self.assertEqual(response.status_code, 503)
        self.assertIn("직접 입력", response.json()["detail"])

    @patch.dict(os.environ, {"MFDS_API_KEY":"secret-must-not-leak"})
    @patch("services.food_nutrition.urlopen", side_effect=URLError("secret-must-not-leak"))
    def test_router_upstream_failure_is_not_empty_success_or_secret(self, opener):
        app = FastAPI(); app.include_router(router)
        with TestClient(app) as client:
            response = client.get("/foods/search", params={"q":"밥"})
            self.assertEqual(client.get("/foods/search", params={"q":"x"*81}).status_code,422)
        self.assertEqual(response.status_code,502)
        self.assertNotIn("secret-must-not-leak", response.text)


if __name__ == "__main__": unittest.main()
