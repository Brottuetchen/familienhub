"""Kalender-Connector via CalDAV (Nextcloud, iCloud, Radicale, ...).

Unterstützt gemeinsame Familienkalender inkl. Farbcodierung. Zusätzliche
Kalender (Feiertage, Ferien, Müllkalender) werden automatisch mitgelesen,
sofern sie im CalDAV-Server abonniert sind.

Die ``caldav``-Bibliothek arbeitet synchron; die Aufrufe werden daher in einem
Thread ausgeführt, um den async Event-Loop nicht zu blockieren.
"""

from __future__ import annotations

import asyncio
import re
from datetime import date, datetime, timedelta
from functools import partial
from typing import Any, Dict, List, Optional

from app.config import settings
from app.connectors.base import BaseConnector
from app.services import caldav_cache


class CalDAVConnector(BaseConnector):
    name = "caldav"
    display_name = "Kalender (CalDAV/Nextcloud)"
    category = "calendar"
    icon = "📅"

    def __init__(
        self,
        url: Optional[str] = None,
        username: Optional[str] = None,
        password: Optional[str] = None,
    ) -> None:
        """Ohne Argumente gelten die globalen Einstellungen, sonst das Konto eines Nutzers."""
        super().__init__()
        self._url = url
        self._username = username
        self._password = password

    @property
    def url(self) -> Optional[str]:
        return self._url or settings.caldav_url

    @property
    def username(self) -> Optional[str]:
        return self._username or settings.caldav_username

    @property
    def password(self) -> Optional[str]:
        return self._password or settings.caldav_password

    @property
    def is_configured(self) -> bool:
        return bool(self.url and self.username and self.password)

    @property
    def base_url(self) -> Optional[str]:
        return self.url

    async def _probe(self) -> bool:
        events = await self.get_events(days_ahead=1)
        # Erfolgreiche (auch leere) Antwort bedeutet: erreichbar.
        return events is not None

    async def get_events(
        self, days_ahead: int = 7, start: Optional[datetime] = None
    ) -> List[Dict[str, Any]]:
        """Termine im angegebenen Zeitfenster (Standard: nächste 7 Tage)."""
        if not self.is_configured:
            return []
        start = start or datetime.now()
        end = start + timedelta(days=days_ahead)
        # "From now" moves every second; the cache key uses the minute (the cache lives 45 s anyway)
        key = ("events", self._account_key(), start.replace(second=0, microsecond=0).isoformat(), days_ahead)
        hit = caldav_cache.read_get(key)
        if hit is not None:
            return hit
        try:
            events = await asyncio.to_thread(self._fetch_events_sync, start, end)
        except Exception as exc:  # noqa: BLE001
            self.logger.warning("caldav get_events failed: %s", exc)
            return []  # failures are never cached
        caldav_cache.read_put(key, events)
        return events

    def _account_key(self) -> str:
        return caldav_cache.account_key(self.url, self.username, self.password)

    def _calendars(self, current: bool = False):
        return caldav_cache.calendars(self.url, self.username, self.password, current=current)

    async def list_calendars(self) -> List[Dict[str, Any]]:
        """Calendars of this account that hold events: id, name, colour, url."""
        if not self.is_configured:
            return []
        try:
            return await asyncio.to_thread(self._list_calendars_sync)
        except Exception as exc:  # noqa: BLE001
            self.logger.warning("caldav list_calendars failed: %s", exc)
            return []

    def _list_calendars_sync(self) -> List[Dict[str, Any]]:
        out = []
        for info in self._calendars():
            if "VEVENT" not in (info.components or ["VEVENT"]):
                continue  # task-only lists (VTODO)
            out.append({"id": calendar_id(info.url), "name": info.name or "Kalender",
                        "color": info.color, "url": info.url})
        return out

    async def update_event(self, calendar_url: str, uid: str, changes: Dict[str, Any]) -> bool:
        """Changes title/location/notes (and times for single events). False if the event isn't there."""
        return await asyncio.to_thread(self._update_event_sync, calendar_url, uid, changes)

    async def delete_event(self, calendar_url: str, uid: str) -> bool:
        return await asyncio.to_thread(self._delete_event_sync, calendar_url, uid)

    def _event_by_uid(self, calendar_url: str, uid: str):
        from caldav.lib.error import NotFoundError

        wanted = _normalize_url(calendar_url)
        cal = next((i.cal for i in self._calendars() if _normalize_url(i.url) == wanted), None)
        if cal is None:
            return None
        try:
            return cal.event_by_uid(uid)
        except NotFoundError:
            return None

    def _update_event_sync(self, calendar_url: str, uid: str, changes: Dict[str, Any]) -> bool:
        ev = self._event_by_uid(calendar_url, uid)
        if ev is None:
            return False
        comp = ev.icalendar_component
        series = bool(comp.get("rrule"))
        for key, prop in (("title", "summary"), ("location", "location"), ("notes", "description")):
            if key in changes:
                comp.pop(prop, None)
                if changes[key]:
                    comp.add(prop, changes[key])
        if "alarm_minutes" in changes:
            from app.services.event_alarms import set_alarm

            set_alarm(comp, changes["alarm_minutes"], str(comp.get("summary", "")))
        if not series and "start" in changes and "end" in changes:
            for prop in ("dtstart", "dtend"):
                comp.pop(prop, None)
            if changes.get("all_day"):
                comp.add("dtstart", datetime.fromisoformat(changes["start"]).date())
                comp.add("dtend", datetime.fromisoformat(changes["end"]).date())
            else:
                comp.add("dtstart", _local_time(changes["start"]))
                comp.add("dtend", _local_time(changes["end"]))
        ev.save()
        caldav_cache.clear_reads()
        return True

    def _delete_event_sync(self, calendar_url: str, uid: str) -> bool:
        ev = self._event_by_uid(calendar_url, uid)
        if ev is None:
            return False
        ev.delete()
        caldav_cache.clear_reads()
        return True

    async def read_event(self, calendar_url: str, uid: str):
        return await asyncio.to_thread(self._read_event_sync, calendar_url, uid)

    def _read_event_sync(self, calendar_url: str, uid: str):
        ev = self._event_by_uid(calendar_url, uid)
        if ev is None:
            return None
        comp = ev.icalendar_component
        data = _component_to_event(comp, "", None)
        data["recurrence"] = _simple_recurrence(comp)
        return data

    async def get_today(self) -> List[Dict[str, Any]]:
        today = datetime.now().replace(hour=0, minute=0, second=0, microsecond=0)
        events = await self.get_events(days_ahead=1, start=today)
        end = today + timedelta(days=1)
        return [e for e in events if _event_on_day(e, today, end)]

    async def create_event(
        self,
        title: str,
        start: str,
        end: str,
        all_day: bool,
        calendar_url: Optional[str] = None,
        **extras: Any,
    ) -> Dict[str, Any]:
        """Erstellt einen neuen Kalendereintrag. ``extras``: location, notes, rrule (DAILY/WEEKLY/MONTHLY/YEARLY).

        Args:
            title: Titel des Events
            start: ISO 8601 Start-Zeit
            end: ISO 8601 End-Zeit
            all_day: Ganztägiger Termin
            calendar_url: Optional, URL des Zielkalenders

        Returns:
            Dict mit den Eventdaten
        """
        if not self.is_configured:
            raise ValueError("CalDAV not configured")

        return await asyncio.to_thread(
            self._create_event_sync,
            title,
            start,
            end,
            all_day,
            calendar_url,
            **extras,
        )

    # --- Synchrone CalDAV-Logik (läuft im Thread) ---

    def _fetch_events_sync(self, start: datetime, end: datetime) -> List[Dict[str, Any]]:
        try:
            import caldav  # noqa: F401  lazy import – optionaler Dependency
        except ImportError:
            self.logger.warning("python 'caldav' package not installed – calendar disabled")
            return []

        def read(calendar):
            try:
                found = calendar.search(start=start, end=end, event=True, expand=True)
            except Exception as exc:  # noqa: BLE001
                if caldav_cache.is_network_error(exc):
                    raise
                # Nicht alle Server unterstützen expand/search identisch.
                found = calendar.date_search(start=start, end=end)
            # The answer may be shared between requests; the library parses on first use, so do that here once
            return [comp for comp in (_safe(lambda: ev.icalendar_component) for ev in found) if comp is not None]

        # Task-only lists have nothing to answer, unchanged calendars nothing new; the others are asked together
        infos = [i for i in self._calendars(current=True) if i.supports("VEVENT") is not False]
        whole_days = start.time() == datetime.min.time()  # a window that starts "now" never comes again
        answers = caldav_cache.ask_changed(
            infos, ("events", start.isoformat(), end.isoformat()) if whole_days else None,
            lambda changed: caldav_cache.run_parallel([partial(read, i.cal) for i in changed]))

        results: List[Dict[str, Any]] = []
        for info, found in zip(infos, answers):
            if isinstance(found, Exception):
                raise found
            cal_id = calendar_id(info.url)  # as listed; search() rewrites calendar.url
            cal_name = info.name or "Kalender"
            for comp in found:
                results.append({**_component_to_event(comp, cal_name, info.color), "calendar_id": cal_id})

        results.sort(key=lambda e: e.get("start") or "")
        return results

    def _create_event_sync(
        self,
        title: str,
        start: str,
        end: str,
        all_day: bool,
        calendar_url: Optional[str] = None,
        location: Optional[str] = None,
        notes: Optional[str] = None,
        rrule: Optional[str] = None,
        alarm_minutes: Optional[int] = None,
    ) -> Dict[str, Any]:
        """Erstellt synchron ein Event via CalDAV."""
        try:
            import caldav  # noqa: F401
            from icalendar import Calendar, Event
            from uuid import uuid4
        except ImportError:
            self.logger.warning("python 'caldav' or 'icalendar' package not installed")
            raise ValueError("caldav library not available")

        calendars = [i.cal for i in self._calendars()]

        if not calendars:
            raise ValueError("No calendar found")

        # Exactly the chosen calendar; without a choice the first one (old behaviour)
        target_calendar = calendars[0]
        if calendar_url:
            wanted = _normalize_url(calendar_url)
            target_calendar = next((i.cal for i in self._calendars() if _normalize_url(i.url) == wanted), None)
            if target_calendar is None:
                raise ValueError("Kalender nicht gefunden")

        # iCalendar Event erstellen
        cal = Calendar()
        event = Event()
        event.add('uid', str(uuid4()))
        event.add('summary', title)
        event.add('dtstamp', datetime.now())

        if all_day:
            # Ganztägig: DATE ohne Zeit
            start_date = datetime.fromisoformat(start.replace("Z", "+00:00")).date()
            end_date = datetime.fromisoformat(end.replace("Z", "+00:00")).date()
            event.add('dtstart', start_date)
            event.add('dtend', end_date)
        else:
            # Mit Zeit: DATETIME
            event.add('dtstart', _local_time(start))
            event.add('dtend', _local_time(end))

        if location:
            event.add('location', location)
        if notes:
            event.add('description', notes)
        if rrule:
            event.add('rrule', {'freq': rrule})
        if alarm_minutes is not None:
            from app.services.event_alarms import set_alarm

            set_alarm(event, alarm_minutes, title)  # phones that sync the calendar alert by themselves
        cal.add_component(event)

        # Event speichern
        target_calendar.save_event(cal.to_ical().decode('utf-8'))
        caldav_cache.clear_reads()

        return {
            "uid": str(event.get('uid')),
            "title": title,
            "start": start,
            "end": end,
            "all_day": all_day,
        }


# --- Hilfsfunktionen ---

def _local_time(value: str) -> datetime:
    """ISO time in the hub's time zone (TZID=Europe/Berlin instead of a fixed +02:00 offset).

    A fixed offset makes servers guess a zone (Nextcloud picks e.g. Africa/Blantyre), and
    repeating events then shift by an hour after the daylight saving change.
    """
    from app.core.timeutil import local_tz

    dt = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
    return dt.replace(tzinfo=local_tz()) if dt.tzinfo is None else dt.astimezone(local_tz())


def calendar_id(url: str) -> str:
    """Stable, non-revealing id of a CalDAV calendar (the URL contains user names)."""
    from hashlib import sha256

    return "caldav:" + sha256(_normalize_url(url).encode()).hexdigest()[:12]


def _normalize_url(url: str) -> str:
    """Same calendar, same string: drop default ports (the caldav library adds ":443" after a search)."""
    from urllib.parse import urlsplit, urlunsplit

    parts = urlsplit(url.rstrip("/"))
    netloc = parts.netloc
    if (parts.scheme == "https" and netloc.endswith(":443")) or (parts.scheme == "http" and netloc.endswith(":80")):
        netloc = netloc.rsplit(":", 1)[0]
    return urlunsplit((parts.scheme, netloc, parts.path, parts.query, parts.fragment))

CALENDAR_COLOR_TAG = "{http://apple.com/ns/ical/}calendar-color"

_HEX_RE = re.compile(r"^#?([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$")


def normalize_color(raw: Any) -> Optional[str]:
    """``#RGB``, ``#RRGGBB`` or ``#RRGGBBAA`` (Nextcloud) -> ``#RRGGBB`` upper case; anything else -> None.

    Never returns the string "None": a missing property must stay missing so the app uses its palette.
    """
    if not isinstance(raw, str):
        return None
    m = _HEX_RE.match(raw.strip())
    if not m:
        return None
    digits = m.group(1)
    if len(digits) == 3:
        digits = "".join(ch * 2 for ch in digits)
    return "#" + digits[:6].upper()


def calendar_color(cal: Any) -> Optional[str]:
    """Colour of a CalDAV calendar (Apple ``calendar-color`` property) as ``#RRGGBB``, or None.

    ``caldav.elements.ical`` is not imported by ``import caldav``; it has to be imported explicitly,
    otherwise the lookup fails with AttributeError and every calendar looks colourless.
    """
    try:
        from caldav.elements.ical import CalendarColor

        props = cal.get_properties([CalendarColor()])
    except Exception:  # noqa: BLE001
        return None
    if not isinstance(props, dict):
        return None
    value = props.get(CALENDAR_COLOR_TAG)
    if value is None:  # some servers key the answer differently; match by tag suffix
        value = next((v for k, v in props.items() if str(k).endswith("calendar-color")), None)
    return normalize_color(value)


def _simple_recurrence(comp: Any) -> str:
    """none/daily/weekly/monthly/yearly, or unsupported when the hub cannot round-trip the rule."""
    if comp.get("recurrence-id") and not comp.get("rrule"):
        return "unsupported"
    rrule = comp.get("rrule")
    if not rrule:
        return "none"
    keys = {str(k).upper() for k in rrule.keys()}
    if keys - {"FREQ"}:
        return "unsupported"
    freq = rrule.get("FREQ")
    if isinstance(freq, (list, tuple)):
        freq = freq[0] if freq else None
    freq = str(freq or "").lower()
    return freq if freq in {"daily", "weekly", "monthly", "yearly"} else "unsupported"


def _component_to_event(comp: Any, cal_name: str, cal_color: Optional[str]) -> Dict[str, Any]:
    summary = str(comp.get("summary", "Termin"))
    dtstart = comp.get("dtstart")
    dtend = comp.get("dtend")
    start_val = getattr(dtstart, "dt", None)
    end_val = getattr(dtend, "dt", None)
    all_day = isinstance(start_val, date) and not isinstance(start_val, datetime)
    return {
        "title": summary,
        "start": _iso(start_val),
        "end": _iso(end_val),
        "all_day": all_day,
        "location": str(comp.get("location", "")) or None,
        "notes": str(comp.get("description", "")) or None,
        "uid": str(comp.get("uid", "")) or None,
        # Part of a series: editing changes the whole series
        "recurring": bool(comp.get("rrule") or comp.get("recurrence-id")),
        "alarm_minutes": _alarm(comp),
        "calendar": cal_name,
        "color": cal_color or None,  # no invented default: the app colours by calendar id
    }


def _alarm(comp: Any) -> Optional[int]:
    from app.services.event_alarms import alarm_minutes

    try:
        return alarm_minutes(comp)
    except Exception:  # noqa: BLE001 - an odd alarm must not hide the event
        return None


def _iso(value: Any) -> Optional[str]:
    if value is None:
        return None
    if isinstance(value, datetime):
        return value.isoformat()
    if isinstance(value, date):
        return value.isoformat()
    return str(value)


def _event_on_day(event: Dict[str, Any], day_start: datetime, day_end: datetime) -> bool:
    start = event.get("start")
    if not start:
        return False
    try:
        s = datetime.fromisoformat(str(start).replace("Z", "+00:00"))
        s = s.replace(tzinfo=None)
    except ValueError:
        try:
            s = datetime.combine(date.fromisoformat(str(start)), datetime.min.time())
        except ValueError:
            return False
    return day_start <= s < day_end


def _safe(fn):
    try:
        return fn()
    except Exception:  # noqa: BLE001
        return None
