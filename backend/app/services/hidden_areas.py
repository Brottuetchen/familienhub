"""Areas the family does not use: an admin hides them for everyone.

Hiding only affects what the app shows (tab bar, *More*, cards on "Today"). Data, API and reminders stay as they are,
so an area comes back complete when it is shown again.
"""

from __future__ import annotations

import json
from typing import Iterable, List

from sqlalchemy.orm import Session

from app.models.config import ConfigOverride

KEY = "HIDDEN_AREAS"
# Areas without a plugin behind them; the others disappear when their plugin is switched off
HIDEABLE = ("meals", "reminders", "birthdays", "timetable", "stars")


def _clean(areas: Iterable) -> List[str]:
    wanted = {a for a in areas if isinstance(a, str)}
    return [a for a in HIDEABLE if a in wanted]


def hidden(db: Session) -> List[str]:
    row = db.get(ConfigOverride, KEY)
    try:
        data = json.loads(row.value) if row and row.value else []
    except ValueError:
        return []
    return _clean(data) if isinstance(data, list) else []


def save(db: Session, areas: Iterable[str]) -> List[str]:
    areas = _clean(areas)
    row = db.get(ConfigOverride, KEY)
    if areas:
        row = row or ConfigOverride(key=KEY)
        row.value, row.secret = json.dumps(areas), False
        db.add(row)
    elif row is not None:
        db.delete(row)
    db.commit()
    return areas
