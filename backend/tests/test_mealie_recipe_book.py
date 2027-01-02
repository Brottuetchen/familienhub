"""Mealie keeps the recipe book: new and imported recipes are stored there and listed next to the hub's own ones."""

import json

import httpx
import pytest

from app.core.database import SessionLocal
from app.models.recipe import Recipe
from app.services.mealie import _ingredient, _instructions
from tests.test_mealie import M, mealie  # noqa: F401  (fixture: mocked Mealie)

G = {"id": "u-g", "name": "Gramm", "abbreviation": "g"}
DOSE = {"id": "u-d", "name": "Dose", "pluralName": "Dosen"}
EGG = {"id": "f-e", "name": "Ei", "pluralName": "Eier"}
TOMATO = {"id": "f-t", "name": "Tomate", "pluralName": "Tomaten"}
FLOUR = {"id": "f-m", "name": "Mehl"}
DRAFT = {"title": "Shakshuka", "description": "Aus der Pfanne", "ingredients": ["500 g Tomaten", "4 Eier (Größe M)", "etwas Salz"],
         "instructions": "Sauce:\n1. Tomaten kochen.\nEier einschlagen.", "servings": 4, "prep_minutes": 30,
         "source_url": "https://kochen.example.org/shakshuka", "image_url": "https://kochen.example.org/s.jpg"}


def _hit(quantity=None, unit=None, food=None, note=""):
    return {"ingredient": {"quantity": quantity, "unit": unit, "food": food, "note": note}}


def _hub_recipes():
    with SessionLocal() as db:
        return db.query(Recipe).filter(Recipe.title == "Shakshuka").count()


@pytest.fixture
def saving(mealie):  # noqa: F811
    """Mealie as it answers: the slug on create, the whole recipe on change."""
    return {
        "create": mealie.post(f"{M}/api/recipes").mock(return_value=httpx.Response(201, json="shakshuka")),
        "parse": mealie.post(f"{M}/api/parser/ingredients").mock(return_value=httpx.Response(200, json=[
            _hit(500, G, TOMATO), _hit(4, None, EGG, "Größe M"), _hit(0, None, {"name": "etwas Salz"})])),
        "change": mealie.patch(f"{M}/api/recipes/shakshuka").mock(return_value=httpx.Response(200, json={
            "id": "r1", "name": "Shakshuka", "slug": "shakshuka"})),
        "image": mealie.post(f"{M}/api/recipes/shakshuka/image").mock(return_value=httpx.Response(200, json=None)),
        "delete": mealie.delete(f"{M}/api/recipes/shakshuka").mock(return_value=httpx.Response(200, json={})),
    }


def test_new_recipe_is_stored_in_mealie(client, auth, saving):
    r = client.post("/api/recipes", headers=auth, json=DRAFT)
    assert r.status_code == 200, r.text
    saved = r.json()
    assert saved["id"] is None and saved["title"] == "Shakshuka" and saved["ingredients"] == DRAFT["ingredients"]
    assert (saved["source"], saved["source_name"], saved["recipe_id"]) == ("mealie", "Mealie", "r1")
    assert saved["url"] == "https://mealie.example.org/g/home/r/shakshuka"
    assert _hub_recipes() == 0

    assert json.loads(saving["create"].calls.last.request.content) == {"name": "Shakshuka"}
    body = json.loads(saving["change"].calls.last.request.content)
    assert "name" not in body  # Mealie numbers a name that is taken; sending the plain one again would be refused
    assert (body["recipeServings"], body["totalTimeSeconds"], body["orgURL"]) == (4, 1800, DRAFT["source_url"])
    assert [(i["quantity"], (i["unit"] or {}).get("name"), (i["food"] or {}).get("name"), i["note"]) for i in body["recipeIngredient"]] == [
        (500, "Gramm", "Tomate", ""), (4, None, "Ei", "(Größe M)"), (0, None, None, "etwas Salz")]
    assert body["recipeInstructions"] == [{"title": "Sauce", "text": "Tomaten kochen."}, {"title": "", "text": "Eier einschlagen."}]
    assert json.loads(saving["image"].calls.last.request.content) == {"url": DRAFT["image_url"]}
    assert not saving["delete"].called


def test_parser_or_picture_missing_does_not_stop_saving(client, auth, mealie, saving):  # noqa: F811
    mealie.post(f"{M}/api/parser/ingredients").mock(return_value=httpx.Response(500, text="Internal Server Error"))
    mealie.post(f"{M}/api/recipes/shakshuka/image").mock(return_value=httpx.Response(400, json={}))
    assert client.post("/api/recipes", headers=auth, json=DRAFT).status_code == 200
    body = json.loads(saving["change"].calls.last.request.content)
    assert [i["note"] for i in body["recipeIngredient"]] == DRAFT["ingredients"]


def test_refused_recipe_leaves_nothing_behind(client, auth, mealie, saving):  # noqa: F811
    mealie.patch(f"{M}/api/recipes/shakshuka").mock(return_value=httpx.Response(422, json={}))
    r = client.post("/api/recipes", headers=auth, json=DRAFT)
    assert r.status_code == 503 and "Mealie" in r.json()["detail"]
    assert saving["delete"].called and _hub_recipes() == 0


def test_mealie_down_says_so_and_saves_nothing(client, auth, mealie):  # noqa: F811
    mealie.post(f"{M}/api/recipes").mock(side_effect=httpx.ConnectError("down"))
    r = client.post("/api/recipes", headers=auth, json=DRAFT)
    assert r.status_code == 503 and "Mealie" in r.json()["detail"] and _hub_recipes() == 0


def test_book_lists_the_recipes_of_mealie(client, auth, mealie):  # noqa: F811
    route = mealie.get(f"{M}/api/recipes").mock(return_value=httpx.Response(200, json={"items": [
        {"id": "r1", "name": "Shakshuka", "slug": "shakshuka", "image": None, "totalTimeSeconds": 1800, "recipeServings": 4.0}]}))
    book = client.get("/api/recipe-sources/book", headers=auth).json()
    assert (book["source"], book["name"], book["status"]) == ("mealie", "Mealie", "ok")
    assert book["items"] == [{"id": "r1", "title": "Shakshuka", "minutes": 30, "servings": 4, "image": None,
                              "url": "https://mealie.example.org/g/home/r/shakshuka"}]
    assert "search" not in route.calls.last.request.url.params
    client.get("/api/recipe-sources/book", params={"q": " shak "}, headers=auth)
    assert route.calls.last.request.url.params["search"] == "shak"

    mealie.get(f"{M}/api/recipes").mock(side_effect=httpx.ConnectError("down"))
    book = client.get("/api/recipe-sources/book", headers=auth).json()
    assert book["status"] == "unavailable" and "Mealie" in book["error"] and book["items"] == []


def test_without_mealie_the_hub_keeps_its_recipes(client, auth, monkeypatch):
    assert client.get("/api/recipe-sources/book", headers=auth).json() == {
        "source": None, "name": None, "status": "ok", "error": None, "items": []}
    r = client.post("/api/recipes", headers=auth, json=DRAFT)
    assert isinstance(r.json()["id"], int) and "source" not in r.json()
    client.delete(f"/api/recipes/{r.json()['id']}", headers=auth)


def test_mealie_not_chosen_as_recipe_source_keeps_recipes_in_the_hub(client, auth, mealie, monkeypatch):  # noqa: F811
    from app.services import config_store

    monkeypatch.setitem(config_store._extra, "MEAL_PLANNING_SOURCES", "cookidoo")
    r = client.post("/api/recipes", headers=auth, json=DRAFT)
    assert isinstance(r.json()["id"], int)
    client.delete(f"/api/recipes/{r.json()['id']}", headers=auth)


@pytest.mark.parametrize("line, hit, expected", [
    ("500g Mehl", _hit(500, G, FLOUR), (500, "Gramm", "Mehl", "")),
    ("1 ½ Dosen Tomaten, stückig", _hit(1.5, DOSE, TOMATO), (1.5, "Dose", "Tomate", "stückig")),
    ("1 1/2 Dosen Tomaten", _hit(1.5, DOSE, TOMATO), (1.5, "Dose", "Tomate", "")),
    ("1 Dose (400 g) Tomaten", _hit(1, DOSE, TOMATO), (1, "Dose", None, "(400 g) Tomaten")),
    ("2 große Zwiebeln", _hit(2, {"name": "große"}, {"name": "Zwiebeln"}), (2, None, None, "große Zwiebeln")),
    ("250 g Mehl Type 405", _hit(250, G, {"name": "Type 405"}, "Mehl"), (250, "Gramm", None, "Mehl Type 405")),
    # the parser guesses a similar word: the line wins
    ("300 g passierte Tomaten", _hit(300, G, TOMATO), (300, "Gramm", None, "passierte Tomaten")),
    ("2 Tomate(n)", _hit(2, None, TOMATO), (2, None, None, "Tomate(n)")),
    ("200 g Mehlbeeren", _hit(200, G, FLOUR), (200, "Gramm", None, "Mehlbeeren")),
    # no clear single amount: plain text, never a wrong number
    ("1.000 g Mehl", _hit(1, G, FLOUR), (0, None, None, "1.000 g Mehl")),
    ("2-3 Eier", _hit(2, None, EGG, "2-3"), (0, None, None, "2-3 Eier")),
    ("2 x 200 g Mehl", _hit(2, None, FLOUR), (0, None, None, "2 x 200 g Mehl")),
    ("100 g Mehl + 50 g Tomaten", _hit(100, G, FLOUR), (0, None, None, "100 g Mehl + 50 g Tomaten")),
    ("Mehl", _hit(0, None, FLOUR), (0, None, "Mehl", "")),
    ("Mehl für die Form", _hit(0, None, FLOUR), (0, None, None, "Mehl für die Form")),
    ("500 g Mehl", None, (0, None, None, "500 g Mehl")),
])
def test_ingredient_lines_keep_their_words(line, hit, expected):
    i = _ingredient(line, hit)
    assert (i["quantity"], (i["unit"] or {}).get("name"), (i["food"] or {}).get("name"), i["note"]) == expected
    assert i["originalText"] == line


def test_steps_and_headings():
    assert _instructions(None) == []
    assert _instructions("Teig:\nKneten.\n\n2) Ruhen lassen.\nFertig:") == [
        {"title": "Teig", "text": "Kneten."}, {"title": "", "text": "Ruhen lassen."}, {"title": "", "text": "Fertig"}]


def test_mealie_words_the_ingredients_in_the_language_of_the_reader(client, auth, mealie):  # noqa: F811
    def answer(request):
        words = {"de-DE": "400 g Möhren", "en-US": "400 g Möhre"}[request.headers["Accept-Language"]]
        return httpx.Response(200, json={"id": "r7", "name": "Suppe", "slug": "suppe", "recipeIngredient": [{"display": words}]})

    mealie.get(f"{M}/api/recipes/r7").mock(side_effect=answer)
    for lang, words in (("de", "400 g Möhren"), ("en", "400 g Möhre"), ("de", "400 g Möhren")):
        r = client.get("/api/recipe-sources/mealie/recipes/r7", headers={**auth, "X-App-Language": lang}).json()
        assert r["ingredients"] == [words]
