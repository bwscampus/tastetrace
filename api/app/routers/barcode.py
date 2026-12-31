"""Looking a packaged food up by its barcode."""

import logging
import time

from fastapi import APIRouter, HTTPException, status

from app.barcode.label import MAX_INGREDIENTS
from app.barcode.lookup import flags_for, look_up, normalize_barcode
from app.deps import CurrentUser
from app.schemas import BarcodeProductRead, BarcodeRequest

logger = logging.getLogger("app.barcode")

router = APIRouter(tags=["foods"])


@router.post("/foods/barcode", response_model=BarcodeProductRead)
async def barcode(body: BarcodeRequest, user: CurrentUser) -> dict:
    """The name and ingredients printed on a package.

    POST so the number stays out of the request log: it says what someone eats.
    Takes no database session, like the photo route: the result is a draft, and
    the ordinary meal endpoint writes it once the person has checked it.
    """
    code = normalize_barcode(body.barcode)
    if code is None:
        raise HTTPException(
            status.HTTP_400_BAD_REQUEST,
            detail="That isn't a food barcode. Check the number, or type the food in.",
        )
    started = time.monotonic()
    result = await look_up(code)
    product = result.product
    logger.info(
        "Barcode lookup: source=%s, %d ingredients, %.0fms",
        product.source if product else None,
        len(product.ingredients) if product else 0,
        (time.monotonic() - started) * 1000,
    )
    if product is None:
        return {"found": False, "message": result.message}
    flags = flags_for(product)
    return {
        "found": True,
        "name": product.name,
        "ingredients": [{"name": n} for n in product.ingredients[:MAX_INGREDIENTS]],
        **{f"contains_{flag}": on for flag, on in flags.items()},
        "source": product.source,
        "message": result.message,
    }
