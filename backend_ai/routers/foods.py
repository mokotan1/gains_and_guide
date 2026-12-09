from __future__ import annotations

import asyncio
from fastapi import APIRouter, HTTPException, Query
from services.food_nutrition import FoodSearchUnavailable, FoodSearchUpstreamError, search_foods

router = APIRouter(prefix="/foods", tags=["foods"])


@router.get("/search")
async def search(q: str = Query(..., min_length=1, max_length=80)) -> dict:
    query = q.strip()
    if not query:
        raise HTTPException(status_code=422, detail="검색할 음식 이름을 입력해 주세요.")
    try:
        items = await asyncio.to_thread(search_foods, query)
    except FoodSearchUnavailable:
        raise HTTPException(status_code=503, detail="음식 검색이 아직 설정되지 않았습니다. 영양표시를 직접 입력해 주세요.") from None
    except FoodSearchUpstreamError:
        raise HTTPException(status_code=502, detail="식품 정보를 불러오지 못했습니다. 잠시 후 다시 검색하거나 영양표시를 직접 입력해 주세요.") from None
    return {"items": items}
