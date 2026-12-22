"""scripts.create_admin follows the same rules as the setup page."""

import sys

import pytest

from app.core.database import SessionLocal
from app.models.user import User
from scripts import create_admin


@pytest.mark.parametrize("args, code", [
    (["Script.Admin", "script.admin@example.org", "lang-genug-123"], 0),
    (["script.admin", "other@example.org", "lang-genug-123"], 1),  # username taken
    (["script.short", "short@example.org", "kurz"], 1),
    (["with space", "space@example.org", "lang-genug-123"], 1),
])
def test_create_admin(client, monkeypatch, args, code):
    monkeypatch.setattr(sys, "argv", ["create_admin", *args])
    assert create_admin.main() == code


def test_created_admin_can_sign_in(client):
    login = client.post("/api/auth/login", json={"username": "script.admin", "password": "lang-genug-123"})
    client.cookies.clear()
    assert login.status_code == 200 and login.json()["user"]["is_admin"] is True
    with SessionLocal() as db:
        db.delete(db.query(User).filter(User.username == "script.admin").one())
        db.commit()
