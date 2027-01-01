"""Calling plugin extension points safely, and sanitising what they return.

A plugin is third-party code. Every hook runs only for an *active* plugin (all required settings set, not
switched off), with a timeout, and every exception is caught and logged: a broken plugin never breaks a hub
screen. What a plugin returns is data from outside, so it is validated and truncated here before it reaches
a person (``docs/plugins.md``, "Extension points").
"""

from __future__ import annotations

import asyncio
import re
import time
from typing import Any, Awaitable, Callable, Dict, List, Optional, Tuple

from app.core import timing
from app.core.logging_config import get_logger
from app.plugins.base import Plugin

logger = get_logger("plugins.hooks")

# Seconds a hook may take before the hub gives up on it
TODAY_CARDS_TIMEOUT = 4.0
SCHEDULED_TIMEOUT = 120.0
REWARD_ACTION_TIMEOUT = 20.0
TEST_SETTINGS_TIMEOUT = 15.0
PAGE_TIMEOUT = 20.0
CARD_SWITCH_TIMEOUT = 15.0

# --- "Today" cards ---

# Material icon names a card may use (the app maps each of them to the icon of the same name)
CARD_ICONS = (
    "extension", "info", "event", "schedule", "check_circle", "shopping_cart", "restaurant", "home", "school",
    "sports_soccer", "local_shipping", "cloud", "wb_sunny", "notifications", "favorite", "star", "book", "movie",
    "music_note", "directions_car", "directions_bus", "pets", "build", "eco", "water_drop", "bolt", "lock",
    "payments", "medication", "cake", "child_care", "fitness_center", "local_laundry_service", "delete_outline",
    "wifi", "thermostat", "photo", "celebration", "sync", "warning",
)
DEFAULT_ICON = "extension"
MAX_CARDS_PER_PLUGIN = 5
MAX_LINES = 6
MAX_SLIDES = 10
MAX_TITLE, MAX_LINE, MAX_BADGE, MAX_LINK, MAX_IMAGE = 60, 160, 16, 500, 300
CARD_ID_RE = re.compile(r"^[A-Za-z0-9_-]{1,40}$")
PLUGIN_ID_RE = re.compile(r"^[a-z][a-z0-9_]{1,30}$")
PLUGIN_CARD_PREFIX = "plugin:"
MIN_REFRESH, MAX_REFRESH = 5, 3600  # seconds


def _clean(value: Any, limit: int) -> Optional[str]:
    """A single-line string of at most ``limit`` characters, or None if there is nothing left."""
    if not isinstance(value, str):
        return None
    # Line breaks and tabs become spaces (so words do not merge), other control characters vanish
    text = " ".join("".join(c if c >= " " and c != "\x7f" else " " if c in "\r\n\t" else "" for c in value).split())
    if not text:
        return None
    return text if len(text) <= limit else text[: limit - 1].rstrip() + "…"


def valid_image(plugin_id: str, value: Any) -> Optional[str]:
    """A hub-relative path below ``/api/plugins/<id>/``, which the plugin's own authenticated router serves."""
    if not isinstance(value, str) or len(value) > MAX_IMAGE:
        return None
    prefix = f"/api/plugins/{plugin_id}/"
    low = value.lower()
    if (not value.startswith(prefix) or len(value) == len(prefix) or "//" in value[1:] or "\\" in value
            or ".." in value or "%2e" in low or "%2f" in low or "%5c" in low or any(c <= " " for c in value)):
        return None
    return value


def valid_link(value: Any) -> Optional[str]:
    if not isinstance(value, str) or len(value) > MAX_LINK:
        return None
    return value if re.match(r"^https://[^\s/?#@]+(/\S*)?$", value) else None


def _slides(plugin_id: str, raw: Any) -> List[Dict[str, Any]]:
    """Pictures the app shows as one swipeable card; a slide without a valid image is dropped."""
    out: List[Dict[str, Any]] = []
    for item in raw if isinstance(raw, list) else []:
        image = valid_image(plugin_id, item.get("image")) if isinstance(item, dict) else None
        if image is None:
            continue
        out.append({
            "image": image,
            "caption": _clean(item.get("caption"), MAX_LINE),
            "secondary": _clean(item.get("secondary"), MAX_LINE),
            "link": valid_link(item.get("link")),
        })
        if len(out) >= MAX_SLIDES:
            break
    return out


def _card_page(plugin: Plugin, raw: Dict[str, Any], has_link: bool) -> Optional[Dict[str, str]]:
    """The plugin's own page that a tap on the card opens: ``"page": "<id>"`` or ``{"id": ..., "path": ...}``.

    A card that says nothing about it and has no link opens the plugin's page if there is exactly one;
    ``"page": False`` keeps such a card without a target."""
    pages = [p.id for p in plugin.pages]
    wanted = raw.get("page")
    if wanted is None:
        return {"id": pages[0], "path": ""} if len(pages) == 1 and not has_link else None
    page_id, path = (wanted.get("id"), wanted.get("path") or "") if isinstance(wanted, dict) else (wanted, "")
    path = clean_page_path(path)
    return {"id": page_id, "path": path} if page_id in pages and path is not None else None


def _card_extras(plugin: Plugin, raw: Dict[str, Any]) -> Dict[str, Any]:
    """What only some cards have: a switch, a moving picture, the full width, a refresh of their own."""
    out: Dict[str, Any] = {}
    switch = raw.get("switch")
    if isinstance(switch, dict) and isinstance(switch.get("on"), bool) and overrides(plugin, "card_switch"):
        out["switch"] = {"on": switch["on"], "confirm_off": _clean(switch.get("confirm_off"), MAX_LINE)}
    if raw.get("live") is True and overrides(plugin, "card_live"):
        out["live"] = True
    if raw.get("wide") is True:
        out["wide"] = True
    refresh = raw.get("refresh")
    if isinstance(refresh, int) and not isinstance(refresh, bool) and refresh > 0:
        out["refresh"] = max(MIN_REFRESH, min(refresh, MAX_REFRESH))
    return out


def overrides(plugin: Plugin, hook: str) -> bool:
    return getattr(type(plugin), hook) is not getattr(Plugin, hook)


def sanitize_card(plugin: Plugin, raw: Any) -> Optional[Dict[str, Any]]:
    """The card as the app gets it, or None if it is unusable (no id or nothing to show). Invalid optional
    fields are dropped, the card stays."""
    if not isinstance(raw, dict):
        return None
    card_id = raw.get("id")
    title = _clean(raw.get("title"), MAX_TITLE)
    if not isinstance(card_id, str) or not CARD_ID_RE.match(card_id) or title is None:
        return None
    lines: List[Dict[str, Any]] = []
    for line in raw.get("lines") if isinstance(raw.get("lines"), list) else []:
        text = _clean(line.get("text"), MAX_LINE) if isinstance(line, dict) else _clean(line, MAX_LINE)
        if text is None:
            continue
        secondary = _clean(line.get("secondary"), MAX_LINE) if isinstance(line, dict) else None
        lines.append({"text": text, "secondary": secondary})
        if len(lines) >= MAX_LINES:
            break
    icon = raw.get("icon")
    link = valid_link(raw.get("link"))
    page = _card_page(plugin, raw, link is not None)
    return {
        "key": f"{PLUGIN_CARD_PREFIX}{plugin.id}:{card_id}",
        "plugin": plugin.id,
        "plugin_name": _clean(plugin.name, MAX_TITLE) or plugin.id,
        "id": card_id,
        "title": title,
        "icon": icon if icon in CARD_ICONS else DEFAULT_ICON,
        "lines": lines,
        "image": valid_image(plugin.id, raw.get("image")),
        "link": link,
        "badge": _clean(raw.get("badge"), MAX_BADGE),
        "slides": _slides(plugin.id, raw.get("slides")),
        **({"page": page} if page else {}),
        **_card_extras(plugin, raw),
    }


def sanitize_cards(plugin: Plugin, raw: Any) -> List[Dict[str, Any]]:
    out: List[Dict[str, Any]] = []
    seen = set()
    for item in raw if isinstance(raw, list) else []:
        card = sanitize_card(plugin, item)
        if card is None or card["id"] in seen:
            continue
        seen.add(card["id"])
        out.append(card)
        if len(out) >= MAX_CARDS_PER_PLUGIN:
            break
    return out


async def _today_cards_of(plugin: Plugin, user, db) -> List[Dict[str, Any]]:
    started = time.monotonic()
    try:
        raw = await asyncio.wait_for(plugin.today_cards(user, db), TODAY_CARDS_TIMEOUT)
    except asyncio.TimeoutError:
        logger.warning("Plugin %s: today_cards took longer than %ss", plugin.id, TODAY_CARDS_TIMEOUT)
        return []
    except Exception as exc:  # noqa: BLE001 - a plugin must never break "Today"
        logger.warning("Plugin %s: today_cards failed: %s", plugin.id, type(exc).__name__)
        return []
    took = time.monotonic() - started
    if took > timing.SLOW_SECONDS:  # "Today" waits for the slowest card, like it does for its own sources
        logger.warning("Plugin %s: today_cards took %.0f ms", plugin.id, took * 1000)
    return sanitize_cards(plugin, raw)


async def cards_of(plugin: Plugin, user, db) -> List[Dict[str, Any]]:
    """The cards of one active plugin for this person."""
    return await _today_cards_of(plugin, user, db) if overrides(plugin, "today_cards") else []


async def run_card_switch(plugin: Plugin, user, card_id: str, on: bool, db) -> Dict[str, Any]:
    raw = await call_safely(plugin, "card_switch", lambda: plugin.card_switch(user, card_id, on, db), CARD_SWITCH_TIMEOUT)
    return sanitize_result(raw, "Schalten fehlgeschlagen")


async def collect_today_cards(user, db) -> List[Dict[str, Any]]:
    """Cards of all active plugins for this person, in plugin order; one slow plugin does not delay the others."""
    from app.plugins.registry import plugin_registry

    active = [p for p in plugin_registry.all()
              if p.active and type(p).today_cards is not Plugin.today_cards]
    if not active:
        return []
    results = await asyncio.gather(*(_today_cards_of(p, user, db) for p in active))
    return [card for cards in results for card in cards]


def is_plugin_card_id_format(card_id: Any) -> bool:
    """``plugin:<plugin id>:<card id>`` with valid parts, whether or not the plugin is active."""
    if not isinstance(card_id, str) or not card_id.startswith(PLUGIN_CARD_PREFIX):
        return False
    parts = card_id.split(":")
    return len(parts) == 3 and bool(PLUGIN_ID_RE.match(parts[1])) and bool(CARD_ID_RE.match(parts[2]))


def is_plugin_card_id(card_id: Any) -> bool:
    """``plugin:<plugin id>:<card id>`` of an active plugin (what a saved Today layout may contain)."""
    if not is_plugin_card_id_format(card_id):
        return False
    parts = card_id.split(":")
    from app.plugins.registry import plugin_registry

    plugin = plugin_registry.get(parts[1])
    return bool(plugin is not None and plugin.active)


# --- Result of a "Test connection" ---

def _result(value: Any, fallback: str) -> Dict[str, Any]:
    """``{"ok", "level", "message"}`` from whatever a plugin returned."""
    if not isinstance(value, dict):
        return {"ok": False, "level": "error", "message": fallback}
    ok = value.get("ok") is True
    level = value.get("level")
    if level not in ("ok", "info", "warn", "error"):
        level = "ok" if ok else "error"
    message = _clean(value.get("message"), 300) or ("OK" if ok else fallback)
    return {"ok": ok, "level": level, "message": message}


def sanitize_result(value: Any, fallback: str = "Action failed") -> Dict[str, Any]:
    return _result(value, fallback)


async def run_test_settings(plugin: Plugin, values: Dict[str, str]) -> Optional[Dict[str, Any]]:
    """The plugin's own connection test with ``values``; None if it has none. Never raises."""
    if not plugin.has_test:
        return None
    try:
        raw = await asyncio.wait_for(plugin.test_settings(dict(values)), TEST_SETTINGS_TIMEOUT)
    except asyncio.TimeoutError:
        return {"ok": False, "level": "error", "message": "Zeitüberschreitung – Adresse und Netzwerk prüfen"}
    except Exception as exc:  # noqa: BLE001
        logger.warning("Plugin %s: test_settings failed: %s", plugin.id, type(exc).__name__)
        return {"ok": False, "level": "error", "message": "Der Test des Plugins ist fehlgeschlagen"}
    if raw is None:
        return None
    return _result(raw, "Der Test des Plugins ist fehlgeschlagen")


async def run_test_personal_settings(plugin: Plugin, user, values: Dict[str, str]) -> Optional[Dict[str, Any]]:
    """The plugin's own test of one person's ``values``; None if it has none. Never raises."""
    if not plugin.has_personal_test:
        return None
    try:
        raw = await asyncio.wait_for(plugin.test_personal_settings(user, dict(values)), TEST_SETTINGS_TIMEOUT)
    except asyncio.TimeoutError:
        return {"ok": False, "level": "error", "message": "Zeitüberschreitung – Adresse und Netzwerk prüfen"}
    except Exception as exc:  # noqa: BLE001
        logger.warning("Plugin %s: test_personal_settings failed: %s", plugin.id, type(exc).__name__)
        return {"ok": False, "level": "error", "message": "Der Test des Plugins ist fehlgeschlagen"}
    if raw is None:
        return None
    return _result(raw, "Der Test des Plugins ist fehlgeschlagen")


# --- Plugin pages ---

MAX_PAGE_BYTES = 20 * 1024 * 1024
MAX_PAGE_PATH = 300
CONTENT_TYPE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9!#$&^_.+-]{0,60}/[A-Za-z0-9][A-Za-z0-9!#$&^_.+-]{0,60}"
                             r"(; ?charset=[A-Za-z0-9_-]{1,30})?$")


def clean_page_path(path: Any) -> Optional[str]:
    """A relative path below a page ("" is the page itself), or None if it could escape or is malformed.

    The caller passes the percent-decoded path. Dot segments, empty segments, backslashes, control characters and
    leading slashes are refused rather than normalised, so what the plugin sees is what the person asked for.
    """
    if not isinstance(path, str) or len(path) > MAX_PAGE_PATH:
        return None
    if path == "":
        return ""
    if path.startswith("/") or "\\" in path or "%" in path or any(c < " " or c == "\x7f" for c in path):
        return None
    segments = path.split("/")
    if segments[-1] == "":  # one trailing slash ("reports/") is fine
        segments = segments[:-1]
    if not segments or any(seg in ("", ".", "..") for seg in segments):
        return None
    return path


def sanitize_page(raw: Any) -> Optional[Tuple[str, bytes]]:
    """``(content_type, body)`` as the hub serves it, or None if the plugin returned nothing usable."""
    if not isinstance(raw, tuple) or len(raw) != 2:
        return None
    content_type, body = raw
    if isinstance(body, (bytearray, memoryview)):
        body = bytes(body)
    if not isinstance(content_type, str) or not CONTENT_TYPE_RE.match(content_type) or not isinstance(body, bytes):
        return None
    if len(body) > MAX_PAGE_BYTES:
        return None
    return content_type, body


async def run_page(plugin: Plugin, user, page_id: str, path: str) -> Optional[Tuple[str, bytes]]:
    """What ``plugin.page`` returns for this person, sanitised; None on "not found", error, timeout or oversize."""
    raw = await call_safely(plugin, "page", lambda: plugin.page(user, page_id, path), PAGE_TIMEOUT)
    result = sanitize_page(raw)
    if raw is not None and result is None:
        logger.warning("Plugin %s: page returned something unusable (type, size or content type)", plugin.id)
    return result


async def call_safely(plugin: Plugin, name: str, make: Callable[[], Awaitable[Any]], timeout: float) -> Any:
    """``await make()`` with a timeout; exceptions are logged and raise nothing (returns None on failure)."""
    try:
        return await asyncio.wait_for(make(), timeout)
    except asyncio.TimeoutError:
        logger.warning("Plugin %s: %s took longer than %ss", plugin.id, name, timeout)
    except Exception as exc:  # noqa: BLE001
        logger.warning("Plugin %s: %s failed: %s", plugin.id, name, type(exc).__name__)
    return None
