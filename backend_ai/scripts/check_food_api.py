"""Check the configured MFDS key without printing it or importing AI services."""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from dotenv import load_dotenv

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))

from services.food_nutrition import (  # noqa: E402
    FoodSearchUnavailable,
    FoodSearchUpstreamError,
    search_foods,
)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--env-file", type=Path, default=BACKEND / ".env")
    parser.add_argument("--query", default="김밥")
    args = parser.parse_args()
    query = args.query.strip()
    if not 1 <= len(query) <= 80:
        parser.error("검색어는 1–80자로 입력해 주세요.")
    load_dotenv(args.env_file, override=True)
    try:
        items = search_foods(query)
    except FoodSearchUnavailable:
        print("MFDS_API_KEY가 없습니다. 서버 환경변수 또는 지정한 env 파일에 등록해 주세요.")
        return 2
    except FoodSearchUpstreamError:
        print("식약처 조회 실패. 활용 승인·인증키 활성화·호출 한도·네트워크를 확인해 주세요.")
        return 1
    print(json.dumps({"query": query, "count": len(items), "items": items[:3]}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
