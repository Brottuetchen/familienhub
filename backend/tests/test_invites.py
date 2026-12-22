"""Einladungen: Person anlegen, Code einlösen (eigenes Passwort), erneuern, zurückziehen."""

import re
from datetime import datetime, timedelta

import pytest

from app.core.database import SessionLocal
from app.models.invite import Invite
from app.models.user import User


def _invite(client, auth, email, name="Oma", role="guest"):
    return client.post("/api/admin/invites", headers=auth, json={"display_name": name, "email": email, "role": role})


def test_invite_creates_person_and_code(client, auth):
    r = _invite(client, auth, "oma.inv1@example.org")
    assert r.status_code == 201, r.text
    body = r.json()
    assert body["display_name"] == "Oma" and body["role"] == "guest" and body["username"].startswith("oma.inv1")
    assert len(body["code"]) == 14 and body["code"].count("-") == 2
    with SessionLocal() as db:
        inv = db.get(Invite, body["id"])
        assert inv.code_hash != body["code"] and inv.code_hash == Invite.hash(body["code"])  # nur Hash gespeichert
    listed = client.get("/api/admin/invites", headers=auth).json()["items"]
    assert any(i["id"] == body["id"] for i in listed) and all("code" not in i for i in listed)


def test_only_admins_and_unique_email(client, auth):
    assert client.post("/api/admin/invites", json={"display_name": "X", "email": "x@example.org"}).status_code == 401
    assert _invite(client, auth, "dup.inv@example.org").status_code == 201
    assert _invite(client, auth, "DUP.inv@example.org").status_code == 409
    assert _invite(client, auth, "kein-at").status_code == 422
    assert _invite(client, auth, "rolle.inv@example.org", role="superuser").status_code == 422


def test_accept_sets_password_and_logs_in_once(client, auth):
    body = _invite(client, auth, "ben.inv2@example.org", name="Ben", role="partner").json()
    r = client.post("/api/invites/accept", json={"code": body["code"].lower().replace("-", " "), "password": "mein-eigenes-pw", "client": "app"})
    assert r.status_code == 200, r.text
    assert r.json()["user"]["username"] == body["username"] and r.json()["refresh_token"]
    login = client.post("/api/auth/login", json={"username": body["username"], "password": "mein-eigenes-pw"})
    assert login.status_code == 200
    again = client.post("/api/invites/accept", json={"code": body["code"], "password": "anderes-passwort"})
    assert again.status_code == 403  # nur einmal
    assert all(i["id"] != body["id"] for i in client.get("/api/admin/invites", headers=auth).json()["items"])


def test_expired_and_short_password(client, auth):
    body = _invite(client, auth, "alt.inv3@example.org").json()
    assert client.post("/api/invites/accept", json={"code": body["code"], "password": "kurz"}).status_code == 422
    with SessionLocal() as db:
        db.get(Invite, body["id"]).expires_at = datetime.utcnow() - timedelta(minutes=1)
        db.commit()
    assert client.post("/api/invites/accept", json={"code": body["code"], "password": "lang-genug-123"}).status_code == 403


def test_renew_invalidates_old_code(client, auth):
    first = _invite(client, auth, "neu.inv4@example.org").json()
    second = client.post(f"/api/admin/invites/{first['id']}/renew", headers=auth).json()
    assert second["code"] != first["code"]
    assert client.post("/api/invites/accept", json={"code": first["code"], "password": "lang-genug-123"}).status_code == 403
    assert client.post("/api/invites/accept", json={"code": second["code"], "password": "lang-genug-123"}).status_code == 200


def test_revoke_deactivates_unused_account(client, auth):
    body = _invite(client, auth, "weg.inv5@example.org").json()
    r = client.delete(f"/api/admin/invites/{body['id']}", headers=auth)
    assert r.json() == {"revoked": True, "deactivated": True}
    with SessionLocal() as db:
        assert db.get(User, body["user_id"]).is_active is False
    assert client.post("/api/invites/accept", json={"code": body["code"], "password": "lang-genug-123"}).status_code == 403


def test_wrong_codes_are_rate_limited(client):
    codes = [client.post("/api/invites/accept", json={"code": "AAAA-AAAA-AAAA", "password": "lang-genug-123"}).status_code
             for _ in range(7)]
    assert codes[:5] == [403] * 5 and 429 in codes[5:]


def _member(client, auth, email, password="altes-passwort"):
    """A person who redeemed their invite and is signed in on one device."""
    body = _invite(client, auth, email, name="Mia", role="partner").json()
    done = client.post("/api/invites/accept", json={"code": body["code"], "password": password, "client": "app"}).json()
    client.cookies.clear()
    return body["user_id"], body["username"], done["refresh_token"]


def test_reset_code_sets_new_password_and_ends_old_sessions(client, auth):
    uid, username, old_refresh = _member(client, auth, "mia.reset1@example.org")
    r = client.post(f"/api/admin/users/{uid}/reset-code", headers=auth)
    assert r.status_code == 201, r.text
    assert r.json()["reset"] is True and len(r.json()["code"]) == 14

    def login(pw):
        code = client.post("/api/auth/login", json={"username": username, "password": pw}).status_code
        client.cookies.clear()
        return code

    assert login("altes-passwort") == 200  # still valid until the code is redeemed
    done = client.post("/api/invites/accept", json={"code": r.json()["code"], "password": "neues-passwort", "client": "app"})
    client.cookies.clear()
    assert done.status_code == 200
    assert login("altes-passwort") == 401 and login("neues-passwort") == 200
    assert client.post("/api/auth/refresh", json={"refresh_token": old_refresh}).status_code == 401
    assert client.post("/api/auth/refresh", json={"refresh_token": done.json()["refresh_token"]}).status_code == 200


def test_second_reset_code_replaces_the_first(client, auth):
    uid, _, _ = _member(client, auth, "mia.reset2@example.org")
    first = client.post(f"/api/admin/users/{uid}/reset-code", headers=auth).json()["code"]
    second = client.post(f"/api/admin/users/{uid}/reset-code", headers=auth).json()["code"]
    assert client.post("/api/invites/accept", json={"code": first, "password": "neues-passwort"}).status_code == 403
    assert client.post("/api/invites/accept", json={"code": second, "password": "neues-passwort"}).status_code == 200
    client.cookies.clear()


def test_reset_code_limits(client, auth):
    uid, username, _ = _member(client, auth, "mia.reset3@example.org")
    url = f"/api/admin/users/{uid}/reset-code"
    assert client.post(url).status_code == 401
    member = client.post("/api/auth/login", json={"username": username, "password": "altes-passwort"}).json()["access_token"]
    client.cookies.clear()
    assert client.post(url, headers={"Authorization": f"Bearer {member}"}).status_code == 403
    me = client.get("/api/auth/me", headers=auth).json()["id"]
    assert client.post(f"/api/admin/users/{me}/reset-code", headers=auth).status_code == 400  # own password: profile
    assert client.post("/api/admin/users/999999/reset-code", headers=auth).status_code == 404
    client.patch(f"/api/auth/users/{uid}", headers=auth, json={"is_active": False})
    assert client.post(url, headers=auth).status_code == 409


def test_withdrawing_a_reset_code_keeps_the_account(client, auth):
    uid, _, _ = _member(client, auth, "mia.reset4@example.org")
    code = client.post(f"/api/admin/users/{uid}/reset-code", headers=auth).json()
    assert client.delete(f"/api/admin/invites/{code['id']}", headers=auth).json() == {"revoked": True, "deactivated": False}


def test_reset_script_prints_a_working_code(client, auth, capsys):
    from scripts.reset_password import main

    _, username, _ = _member(client, auth, "mia.reset5@example.org")
    assert main([]) == 2 and username in capsys.readouterr().out
    assert main(["gibt-es-nicht"]) == 1
    capsys.readouterr()
    assert main([username.upper()]) == 0
    code = re.search(r"[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}", capsys.readouterr().out).group(0)
    assert client.post("/api/invites/accept", json={"code": code, "password": "neues-passwort"}).status_code == 200
    client.cookies.clear()


def test_invite_says_whether_the_hub_serves_the_apk(client, auth, monkeypatch, tmp_path):
    from app.routers import invites

    monkeypatch.setattr(invites.settings, "downloads_dir", None)
    assert _invite(client, auth, "apk.inv1@example.org").json()["downloads"] is False
    monkeypatch.setattr(invites.settings, "downloads_dir", str(tmp_path))
    assert _invite(client, auth, "apk.inv2@example.org").json()["downloads"] is True


@pytest.fixture(autouse=True)
def _clear_attempts():
    from app.models.user import LoginAttempt
    with SessionLocal() as db:
        db.query(LoginAttempt).filter(LoginAttempt.username == "einladung").delete()
        db.commit()
    yield
