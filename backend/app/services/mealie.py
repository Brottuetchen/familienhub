"""Mealie (https://mealie.io): recipes, household meal plan and shopping list. API v2 (``/api/households/…``).

One household token for the family (meal plan and shopping list are household data in Mealie, not personal).
Errors come as ``MealieUnavailable`` with a short message, never as raw exceptions into the app.
"""

from __future__ import annotations

import re
from datetime import date
from typing import Any, Dict, List, Optional
from urllib.parse import quote

import httpx

from app.core.i18n import current_language
from app.core.logging_config import get_logger
from app.plugins.base import get_setting

logger = get_logger("service.mealie")


# Mealie words ingredients by language ("400 g Möhren", "400 g carrot") and only knows full codes
_LOCALES = {"de": "de-DE", "en": "en-US"}


class MealieUnavailable(Exception):
    pass


def plugin_active() -> bool:
    from app.plugins.registry import plugin_registry

    plugin = plugin_registry.get("mealie")
    return bool(plugin and plugin.active)


def is_recipe_book() -> bool:
    """New recipes (typed in or imported from a link) are stored in Mealie while it is the recipe source."""
    from app.plugins.registry import plugin_registry

    return plugin_registry.serves("meal_planning", "mealie")


def _base() -> str:
    return str(get_setting("MEALIE_URL") or "").rstrip("/")


def _public() -> str:
    return str(get_setting("MEALIE_PUBLIC_URL") or "").rstrip("/") or _base()


def _minutes(recipe: Dict[str, Any]) -> Optional[int]:
    seconds = recipe.get("totalTimeSeconds")
    if isinstance(seconds, (int, float)) and seconds > 0:
        return round(seconds / 60)
    return None


def _servings(recipe: Dict[str, Any]) -> Optional[int]:
    """Whole number: Mealie sends 4.0, which the app does not read as a number of servings."""
    value = recipe.get("recipeServings") or recipe.get("recipeYieldQuantity")
    return max(1, round(value)) if isinstance(value, (int, float)) and value > 0 else None


def _names(thing: Optional[Dict[str, Any]]) -> List[str]:
    """Every spelling of a Mealie food or unit: name, plural, abbreviation, aliases."""
    thing = thing or {}
    keys = ("name", "pluralName", "abbreviation", "pluralAbbreviation")
    names = [thing.get(k) for k in keys] + [(a or {}).get("name") for a in thing.get("aliases") or []]
    return [n for n in names if isinstance(n, str) and n.strip()]


_FRACTIONS = {"½": 1 / 2, "¼": 1 / 4, "¾": 3 / 4, "⅓": 1 / 3, "⅔": 2 / 3, "⅛": 1 / 8}
_AMOUNT = re.compile(r"\s*(?:(\d+)\s+(\d+)/(\d+)|(\d+)/(\d+)|(\d+(?:[.,]\d+)?)\s*([½¼¾⅓⅔⅛])?|([½¼¾⅓⅔⅛]))\s*")


def _amount(line: str) -> tuple:
    """Number at the start of an ingredient line and the text after it; ``(None, line)`` without a clear one."""
    m = _AMOUNT.match(line)
    if not m or re.match(r"(?:[-–—/]|bis\b|to\b)\s*[\d½¼¾⅓⅔⅛]", line[m.end():]):  # "2-3 eggs" stays text
        return None, line
    whole, top, bottom, top2, bottom2, number, extra, alone = m.groups()
    if number and re.fullmatch(r"[1-9]\d{0,2}\.\d{3}", number):  # "1.000 g": a thousand in German, one in English
        return None, line
    if "0" in (bottom, bottom2):
        return None, line
    if whole:
        value = int(whole) + int(top) / int(bottom)
    elif top2:
        value = int(top2) / int(bottom2)
    elif number:
        value = float(number.replace(",", ".")) + _FRACTIONS.get(extra or "", 0)
    else:
        value = _FRACTIONS[alone]
    return (round(value, 3), line[m.end():]) if value > 0 else (None, line)


def _after(text: str, thing: Optional[Dict[str, Any]]) -> Optional[str]:
    """The rest of the text if it starts with a name of this Mealie food or unit, else ``None``."""
    if not (thing or {}).get("id"):
        return None
    for name in sorted(_names(thing), key=len, reverse=True):
        m = re.match(rf"{re.escape(name)}(?![^\W_]|\()\.?[\s,;]*", text, re.I)  # "Zwiebel(n)" stays one word
        if m:
            return text[m.end():]
    return None


def _ingredient(line: str, parsed: Any) -> Dict[str, Any]:
    """One ingredient line for Mealie: amount, unit and food where they are certain, so the recipe can be scaled.

    Mealie's parser also guesses similar words, so unit and food only count if the line literally says them, in this
    order. Everything else stays in the note: read in a row, the parts are the line again."""
    plain = {"quantity": 0, "unit": None, "food": None, "note": line, "originalText": line}
    found = (parsed or {}).get("ingredient") if isinstance(parsed, dict) else None
    if not isinstance(found, dict):
        return plain
    amount, rest = _amount(line)
    # A second amount ("3 tbsp milk + 1 tbsp cream") would not be scaled; fine in brackets, in percent or as flour type
    if re.search(r"\d(?![\d.,]*\s*%)", re.sub(r"\([^)]*\)|\btype?\s*\d+|\b\d{3,4}$", "", rest.strip(), flags=re.I)):
        return plain
    unit, food = found.get("unit") if amount else None, found.get("food")
    after = _after(rest, unit)
    unit, rest = (unit, after) if after is not None else (None, rest)
    after = _after(rest, food)
    food, rest = (food, after) if after is not None else (None, rest)
    if not amount and (not food or rest):
        return plain
    return {"quantity": amount or 0, "unit": unit, "food": food, "note": rest.strip(), "originalText": line}


def _instructions(text: Optional[str]) -> List[Dict[str, str]]:
    """Steps from the editor, one per line. A short line ending in ":" is the heading of the steps below it."""
    steps: List[Dict[str, str]] = []
    heading = ""
    for line in (text or "").splitlines():
        line = re.sub(r"^\s*\d+[.)]\s+", "", line).strip()
        if not line:
            continue
        if line.endswith(":") and len(line) <= 80:
            if heading:
                steps.append({"title": "", "text": heading})
            heading = line[:-1].strip()
            continue
        steps.append({"title": heading, "text": line})
        heading = ""
    if heading:
        steps.append({"title": "", "text": heading})
    return steps


class MealieService:
    def __init__(self):
        self._group_slug: Optional[str] = None

    async def _call(self, method: str, path: str, **kwargs: Any) -> Any:
        base, token = _base(), get_setting("MEALIE_TOKEN")
        if not base or not token:
            raise MealieUnavailable("Mealie ist nicht eingerichtet")
        try:
            async with httpx.AsyncClient(timeout=15) as client:
                resp = await client.request(method, f"{base}{path}", headers={
                    "Authorization": f"Bearer {token}", "Accept-Language": _LOCALES.get(current_language.get(), "en-US")}, **kwargs)
        except httpx.HTTPError as exc:
            logger.warning("Mealie nicht erreichbar: %s", type(exc).__name__)
            raise MealieUnavailable("Mealie nicht erreichbar") from exc
        if resp.status_code in (401, 403):
            raise MealieUnavailable("Mealie lehnt den Zugang ab (Token prüfen)")
        if resp.status_code >= 400:
            logger.warning("Mealie %s %s → HTTP %d", method, path, resp.status_code)
            raise MealieUnavailable(f"Mealie antwortet mit HTTP {resp.status_code}")
        return resp.json() if resp.content else None

    async def _recipe_url(self, slug: Optional[str]) -> Optional[str]:
        if not slug:
            return None
        if self._group_slug is None:
            try:
                self._group_slug = (await self._call("GET", "/api/groups/self")).get("slug") or ""
            except MealieUnavailable:
                self._group_slug = ""
        return f"{_public()}/g/{self._group_slug}/r/{slug}" if self._group_slug else f"{_public()}/recipe/{slug}"

    def _image(self, recipe: Dict[str, Any]) -> Optional[str]:
        rid = recipe.get("id")
        return f"{_public()}/api/media/recipes/{rid}/images/min-original.webp" if rid and recipe.get("image") else None

    # --- recipes and meal plan ---

    async def search(self, query: str) -> Dict[str, Any]:
        data = await self._call("GET", "/api/recipes", params={"search": query, "perPage": 30, "page": 1})
        items = [{"id": r["id"], "name": r.get("name") or "", "image": self._image(r), "thumbnail": self._image(r),
                  "url": await self._recipe_url(r.get("slug"))} for r in (data or {}).get("items", [])]
        return {"items": items, "total": (data or {}).get("total", len(items))}

    async def book(self, query: str = "") -> List[Dict[str, Any]]:
        """All recipes (or those matching the search) for the recipe book in the app, by name."""
        params: Dict[str, Any] = {"perPage": 500, "page": 1, "orderBy": "name", "orderDirection": "asc"}
        if query:
            params["search"] = query
        data = await self._call("GET", "/api/recipes", params=params)
        return [{"id": r["id"], "title": r.get("name") or "", "minutes": _minutes(r), "servings": _servings(r),
                 "image": self._image(r), "url": await self._recipe_url(r.get("slug"))}
                for r in (data or {}).get("items", [])]

    async def create(self, draft: Dict[str, Any]) -> Dict[str, Any]:
        """Stores a recipe of the hub's editor (typed in or imported from a link) in Mealie."""
        slug = await self._call("POST", "/api/recipes", json={"name": draft["title"]})
        if not isinstance(slug, str) or not slug:
            raise MealieUnavailable("Mealie hat das Rezept nicht angenommen")
        path = f"/api/recipes/{quote(slug, safe='')}"
        minutes = draft.get("prep_minutes")
        # No name here: if it is taken, Mealie has just numbered the new recipe and would refuse the plain name
        body = {
            "description": draft.get("description") or "",
            "recipeServings": draft.get("servings") or 0,
            "recipeIngredient": await self._ingredients(draft.get("ingredients") or []),
            "recipeInstructions": _instructions(draft.get("instructions")),
            "orgURL": draft.get("source_url"),
            "totalTime": f"{minutes} min" if minutes else None,
            "totalTimeSeconds": minutes * 60 if minutes else None,
        }
        try:
            saved = await self._call("PATCH", path, json=body) or {}
        except MealieUnavailable:
            try:  # no empty shell of a recipe left behind
                await self._call("DELETE", path)
            except MealieUnavailable:
                logger.warning("Mealie: unvollständiges Rezept konnte nicht entfernt werden")
            raise
        if draft.get("image_url"):
            try:  # Mealie fetches and keeps its own copy of the picture
                await self._call("POST", f"{path}/image", json={"url": draft["image_url"]}, timeout=40)
            except MealieUnavailable:
                logger.info("Mealie: Bild zum Rezept nicht übernommen")
        return {"recipe_id": saved.get("id") or slug, "title": saved.get("name") or draft["title"],
                "url": await self._recipe_url(saved.get("slug") or slug)}

    async def _ingredients(self, lines: List[str]) -> List[Dict[str, Any]]:
        if not lines:
            return []
        try:
            parsed = await self._call("POST", "/api/parser/ingredients", json={"parser": "brute", "ingredients": lines})
        except MealieUnavailable:
            parsed = None
        if not isinstance(parsed, list) or len(parsed) != len(lines):
            parsed = [None] * len(lines)
        return [_ingredient(line, hit) for line, hit in zip(lines, parsed)]

    async def recipe(self, recipe_id: str) -> Dict[str, Any]:
        """Details for the quick view: ingredients and steps as plain text."""
        r = await self._call("GET", f"/api/recipes/{quote(recipe_id, safe='')}") or {}
        ingredients = [(i.get("display") or i.get("originalText") or i.get("note") or "").strip()
                       for i in r.get("recipeIngredient") or [] if isinstance(i, dict)]
        steps = [": ".join(p for p in ((i.get("title") or "").strip(), (i.get("text") or "").strip()) if p)
                 for i in r.get("recipeInstructions") or [] if isinstance(i, dict)]
        return {"id": r.get("id") or recipe_id, "name": r.get("name") or "", "image": self._image(r),
                "url": await self._recipe_url(r.get("slug")), "minutes": _minutes(r),
                "servings": _servings(r),
                "ingredients": [i for i in ingredients if i], "steps": [x for x in steps if x]}

    async def plan_between(self, start: date, end: date) -> Dict[str, List[Dict[str, Any]]]:
        data = await self._call("GET", "/api/households/mealplans", params={
            "start_date": start.isoformat(), "end_date": end.isoformat(), "perPage": 200, "page": 1})
        out: Dict[str, List[Dict[str, Any]]] = {}
        for e in (data or {}).get("items", []):
            recipe = e.get("recipe") or {}
            out.setdefault(e["date"], []).append({
                "title": recipe.get("name") or e.get("title") or "Mahlzeit",
                "description": e.get("text") or None,
                "source": "mealie", "recipe_id": e.get("recipeId"), "entry_id": e.get("id"),
                "meal_type": e.get("entryType"), "minutes": _minutes(recipe), "image": self._image(recipe),
                "url": await self._recipe_url(recipe.get("slug")),
            })
        return out

    async def add(self, day: date, recipe_id: str) -> None:
        await self._call("POST", "/api/households/mealplans",
                         json={"date": day.isoformat(), "entryType": "dinner", "recipeId": recipe_id})

    async def remove(self, day: date, recipe_id: str) -> None:
        plan = await self.plan_between(day, day)
        for entry in plan.get(day.isoformat(), []):
            if entry["recipe_id"] == recipe_id and entry["entry_id"] is not None:
                await self._call("DELETE", f"/api/households/mealplans/{entry['entry_id']}")
                return

    # --- shopping list ---

    async def _list_id(self) -> str:
        wanted = str(get_setting("MEALIE_SHOPPING_LIST") or "").strip().lower()
        lists = (await self._call("GET", "/api/households/shopping/lists", params={"perPage": 100, "page": 1}) or {}).get("items", [])
        if not lists:
            raise MealieUnavailable("In Mealie gibt es noch keine Einkaufsliste")
        chosen = next((entry for entry in lists if wanted and (entry.get("name") or "").strip().lower() == wanted), lists[0])
        return chosen["id"]

    async def ingredients_to_shopping(self, recipe_ids: List[str]) -> int:
        list_id = await self._list_id()
        for rid in recipe_ids:
            await self._call("POST", f"/api/households/shopping/lists/{list_id}/recipe/{rid}")
        return len(recipe_ids)


mealie_service = MealieService()


def _label(item: Dict[str, Any]) -> str:
    return (item.get("display") or item.get("note") or "").strip()


def _recipe_names(item: Dict[str, Any]) -> List[str]:
    """Recipe names Mealie reports for an entry (``recipeReferences``), when it includes them."""
    names: List[str] = []
    for ref in item.get("recipeReferences") or []:
        name = ((ref or {}).get("recipe") or {}).get("name")
        if name and name not in names:
            names.append(name)
    return names


class MealieShopping:
    """Mealie shopping list with the same interface as the hub list (``app.services.hub_shopping``)."""

    async def _items(self) -> List[Dict[str, Any]]:
        list_id = await mealie_service._list_id()
        return (await mealie_service._call("GET", f"/api/households/shopping/lists/{list_id}") or {}).get("listItems", [])

    async def groups(self) -> Dict[str, Any]:
        try:
            items = await self._items()
        except MealieUnavailable as exc:
            return {"status": "unavailable", "error": str(exc), "groups": []}
        return {"status": "ok", "error": None, "groups": [{"key": "manual", "entity": "mealie", "items": [
            {"uid": i["id"], "summary": _label(i), "status": "completed" if i.get("checked") else "needs_action",
             "recipes": _recipe_names(i)}
            for i in items]}]}

    async def add(self, summary: str, user_id: Optional[int]) -> bool:
        summary = summary.strip()[:200]
        if not summary:
            return False
        list_id = await mealie_service._list_id()
        await mealie_service._call("POST", "/api/households/shopping/items",
                                   json={"shoppingListId": list_id, "note": summary, "display": summary, "checked": False})
        return True

    async def _get(self, uid: str) -> Optional[Dict[str, Any]]:
        try:
            return await mealie_service._call("GET", f"/api/households/shopping/items/{uid}")
        except MealieUnavailable:
            return None

    async def set_done(self, uid: str, done: bool) -> bool:
        item = await self._get(uid)
        if not item:
            return False
        # PUT needs the complete item; only "checked" changes
        await mealie_service._call("PUT", f"/api/households/shopping/items/{uid}", json={**item, "checked": done})
        return True

    async def delete(self, uid: str) -> bool:
        if not await self._get(uid):
            return False
        await mealie_service._call("DELETE", f"/api/households/shopping/items/{uid}")
        return True

    async def recent(self) -> List[str]:
        try:
            items = await self._items()
        except MealieUnavailable:
            return []
        seen, out = set(), []
        for i in reversed([i for i in items if i.get("checked")]):
            name = _label(i)
            if name and name.lower() not in seen:
                seen.add(name.lower())
                out.append(name)
        return out[:30]

    async def open_count(self) -> int:
        try:
            return sum(1 for i in await self._items() if not i.get("checked"))
        except MealieUnavailable:
            return 0
