"""One plugin's Today cards on their own: reading them again, their switch and their moving picture.

- ``GET /api/plugin-cards/{plugin}``: the cards of this plugin for the logged-in person, as in ``GET /api/today``.
- ``POST /api/plugin-cards/{plugin}/{card}/switch`` ``{"on": bool}``: moves the switch, answers with the new cards.
- ``GET /api/plugin-cards/{plugin}/{card}/live``: motion JPEG.

Switch and picture exist only for a person whose card shows them right now: the plugin decides that in
``today_cards`` and the hub asks it again here.
"""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, ConfigDict, StrictBool
from sqlalchemy.orm import Session

from app.core.database import get_db
from app.core.security import get_current_user
from app.models.user import User
from app.plugins.base import Plugin
from app.plugins.hooks import PAGE_TIMEOUT, PLUGIN_ID_RE, call_safely, cards_of, run_card_switch
from app.plugins.registry import plugin_registry
from app.services import live_picture

router = APIRouter(prefix="/api/plugin-cards", tags=["today"])


class SwitchRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    on: StrictBool


def _plugin(plugin_id: str) -> Plugin:
    plugin = plugin_registry.get(plugin_id) if PLUGIN_ID_RE.match(plugin_id) else None
    if plugin is None or not plugin.active:
        raise HTTPException(404, "Karte nicht gefunden")
    return plugin


async def _card_with(plugin: Plugin, card_id: str, part: str, user: User, db: Session) -> None:
    if not any(c["id"] == card_id and c.get(part) for c in await cards_of(plugin, user, db)):
        raise HTTPException(404, "Karte nicht gefunden")


@router.get("/{plugin_id}")
async def plugin_cards(plugin_id: str, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return {"items": await cards_of(_plugin(plugin_id), user, db)}


@router.post("/{plugin_id}/{card_id}/switch")
async def switch_card(plugin_id: str, card_id: str, data: SwitchRequest, user: User = Depends(get_current_user),
                      db: Session = Depends(get_db)):
    plugin = _plugin(plugin_id)
    await _card_with(plugin, card_id, "switch", user, db)
    result = await run_card_switch(plugin, user, card_id, data.on, db)
    if not result["ok"]:
        raise HTTPException(502, result["message"])
    return {"items": await cards_of(plugin, user, db)}


@router.get("/{plugin_id}/{card_id}/live")
async def live(plugin_id: str, card_id: str, request: Request, user: User = Depends(get_current_user),
               db: Session = Depends(get_db)):
    plugin = _plugin(plugin_id)
    await _card_with(plugin, card_id, "live", user, db)
    source = await call_safely(plugin, "card_live", lambda: plugin.card_live(user, card_id), PAGE_TIMEOUT)
    db.close()  # the picture may run for half an hour: give the database connection back now
    return await live_picture.relay(plugin, source, request)
