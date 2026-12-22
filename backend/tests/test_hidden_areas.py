"""Areas an admin hides for the whole family."""

from typing import get_args

from app.core.database import SessionLocal
from app.core.security import get_password_hash
from app.models.config import ConfigOverride
from app.models.user import User
from app.routers.modules import HiddenAreasIn
from app.services import hidden_areas

URL = "/api/admin/hidden-areas"


def _hidden(client, headers):
    return client.get("/api/modules", headers=headers).json()["hidden"]


def _member(client):
    with SessionLocal() as db:
        if not db.query(User).filter(User.username == "areas-member").first():
            db.add(User(username="areas-member", email="areas-member@test.de", role="adult",
                        hashed_password=get_password_hash("pw-12345")))
            db.commit()
    tok = client.post("/api/auth/login", json={"username": "areas-member", "password": "pw-12345"}).json()["access_token"]
    return {"Authorization": f"Bearer {tok}"}


def test_hide_and_show_again(client, auth):
    member = _member(client)
    assert _hidden(client, auth) == []
    try:
        r = client.put(URL, headers=auth, json={"hidden": ["stars", "timetable", "stars"]})
        assert r.status_code == 200
        assert r.json() == {"hidden": ["timetable", "stars"]}
        assert _hidden(client, member) == ["timetable", "stars"]  # for everyone
        # Display only: the area still answers
        assert client.get("/api/stars/me", headers=auth).status_code == 200
        assert client.get("/api/modules", headers=auth).json()["modules"]["meals"]["enabled"] is True
    finally:
        assert client.put(URL, headers=auth, json={"hidden": []}).json() == {"hidden": []}
    assert _hidden(client, member) == []


def test_only_admins_and_known_areas(client, auth):
    assert client.put(URL, headers=_member(client), json={"hidden": ["stars"]}).status_code == 403
    for area in ("today", "tasks", "nonsense"):
        assert client.put(URL, headers=auth, json={"hidden": [area]}).status_code == 422
    assert _hidden(client, auth) == []


def test_broken_value_hides_nothing(client, auth):
    for value in ("{broken", '"stars"', '[1, null, "today"]'):
        with SessionLocal() as db:
            db.merge(ConfigOverride(key=hidden_areas.KEY, value=value, secret=False))
            db.commit()
        assert _hidden(client, auth) == []
    client.put(URL, headers=auth, json={"hidden": []})


def test_request_model_matches_the_service():
    item = get_args(HiddenAreasIn.model_fields["hidden"].annotation)[0]
    assert get_args(item) == hidden_areas.HIDEABLE
