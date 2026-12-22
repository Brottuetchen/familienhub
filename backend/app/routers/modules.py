"""Welche Bereiche die App zeigen soll (aus Kern + aktiven Plugins)."""

from __future__ import annotations

from typing import List, Literal

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.core.database import get_db
from app.core.security import get_current_admin_user, get_current_user
from app.models.user import User
from app.plugins.registry import plugin_registry
from app.services import hidden_areas

router = APIRouter(prefix="/api", tags=["system"])

# Immer vorhanden (Kern)
CORE_MODULES = ("today", "reminders", "meals")
# Von Plugins geliefert
PLUGIN_MODULES = ("tasks", "calendar", "shopping", "books", "weather", "meal_source", "meal_planning", "documents", "media_requests")


@router.get("/modules")
async def modules(_: User = Depends(get_current_user), db: Session = Depends(get_db)):
    out = {m: {"enabled": True, "core": True, "plugin": None} for m in CORE_MODULES}
    for cap in PLUGIN_MODULES:
        provider = plugin_registry.provider(cap)
        out[cap] = {"enabled": provider is not None, "core": False, "plugin": provider.id if provider else None}
        if cap == "tasks":
            out[cap]["providers"] = [p.id for p in plugin_registry.providers(cap)]
    return {
        "modules": out,
        "hidden": hidden_areas.hidden(db),
        "plugins": [
            {k: v for k, v in p.describe().items() if k not in ("settings", "missing_settings")}
            for p in plugin_registry.all()
        ],
    }


class HiddenAreasIn(BaseModel):
    hidden: List[Literal["meals", "reminders", "birthdays", "timetable", "stars"]] = Field(max_length=20)


@router.put("/admin/hidden-areas")
async def put_hidden_areas(body: HiddenAreasIn, _: User = Depends(get_current_admin_user), db: Session = Depends(get_db)):
    """Hides areas for the whole family (display only, nothing is deleted)."""
    return {"hidden": hidden_areas.save(db, body.hidden)}
