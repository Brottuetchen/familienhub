"""Cards that can do something: a switch, a moving picture, their own refresh (docs/plugins.md, "Today cards")."""

import socket
import threading
import time

import httpx
import pytest

from app.plugins import Live, Plugin, hooks
from app.plugins.registry import plugin_registry
from app.services import live_picture
from tests.test_plugin_extension_points import _person

PID = "ext_cam"
URL = f"/api/plugin-cards/{PID}"
FRAME = b"--frame\r\nContent-Type: image/jpeg\r\nContent-Length: 4\r\n\r\n\xff\xd8\xff\xd9\r\n"


class Cam(Plugin):
    """Shows a switch to grown-ups and a moving picture while it is on."""

    def __init__(self, source=None):
        super().__init__(id=PID, name="Cam")
        self.on, self.source, self.fails = False, source, False

    async def today_cards(self, user, db):
        card = {"id": "cam", "title": "Cam", "live": self.on, "wide": self.on, "refresh": 1}
        if user.role != "guest":
            card["switch"] = {"on": self.on, "confirm_off": "Turn it off?"}
        return [card]

    async def card_switch(self, user, card_id, on, db):
        if self.fails:
            return {"ok": False, "message": "Server is down"}
        self.on = on
        return {"ok": True}

    async def card_live(self, user, card_id):
        return self.source


@pytest.fixture
def cam():
    plugin = Cam()
    assert plugin_registry.register(plugin)
    yield plugin
    plugin_registry.unregister(PID)


def test_extras_are_checked_and_need_their_hook(cam):
    card = hooks.sanitize_card(cam, {"id": "a", "title": "A", "switch": {"on": True, "confirm_off": "x\ny", "path": "/etc"},
                                     "live": True, "wide": True, "refresh": 99999})
    assert card["switch"] == {"on": True, "confirm_off": "x y"}
    assert card["live"] is True and card["wide"] is True and card["refresh"] == hooks.MAX_REFRESH
    bad = hooks.sanitize_card(cam, {"id": "a", "title": "A", "switch": {"on": "yes"}, "live": "http://cam", "wide": 1,
                                    "refresh": True})
    assert not {"switch", "live", "wide", "refresh"} & set(bad)
    plain = hooks.sanitize_card(Plugin(id="plain", name="P"), {"id": "a", "title": "A", "switch": {"on": True}, "live": True})
    assert not {"switch", "live"} & set(plain)


def test_switch_moves_and_answers_with_the_new_card(client, cam):
    parent, _ = _person(client, "cam_parent")
    assert client.get(URL, headers=parent).json()["items"][0]["switch"]["on"] is False
    r = client.post(f"{URL}/cam/switch", json={"on": True}, headers=parent)
    assert r.status_code == 200 and cam.on
    card = r.json()["items"][0]
    assert card["switch"]["on"] is True and card["live"] is True and card["refresh"] == hooks.MIN_REFRESH
    assert client.post(f"{URL}/cam/switch", json={"on": "yes"}, headers=parent).status_code == 422
    cam.fails = True
    r = client.post(f"{URL}/cam/switch", json={"on": False}, headers=parent)
    assert r.status_code == 502 and r.json()["detail"] == "Server is down" and cam.on


def test_who_sees_no_switch_cannot_move_it(client, cam):
    guest, _ = _person(client, "cam_guest", role="guest")
    assert "switch" not in client.get(URL, headers=guest).json()["items"][0]
    assert client.post(f"{URL}/cam/switch", json={"on": True}, headers=guest).status_code == 404
    assert not cam.on
    assert client.post(f"{URL}/cam/switch", json={"on": True}).status_code == 401
    assert client.get(f"{URL}/cam/live").status_code == 401


def test_live_needs_a_card_that_shows_it_and_hides_the_source(client, cam):
    parent, _ = _person(client, "cam_parent")
    assert client.get(f"{URL}/cam/live", headers=parent).status_code == 404  # switched off: no picture
    cam.on = True
    for source in (None, Live("file:///etc/passwd"), Live("http://127.0.0.1:9/secret-cam")):
        cam.source = source
        r = client.get(f"{URL}/cam/live", headers=parent)
        assert r.status_code == 502 and "secret-cam" not in r.text
    assert client.get("/api/plugin-cards/nobody/cam/live", headers=parent).status_code == 404
    assert live_picture.open_streams() == 0


class _Source:
    """A camera server that sends pictures until the other side leaves."""

    def __init__(self, content_type=b"multipart/x-mixed-replace; boundary=frame"):
        self.content_type, self.key, self.left = content_type, None, threading.Event()
        self.sock = socket.create_server(("127.0.0.1", 0))
        self.url = f"http://127.0.0.1:{self.sock.getsockname()[1]}/cam"
        threading.Thread(target=self._serve, daemon=True).start()

    def _serve(self):
        try:
            conn, _ = self.sock.accept()
            self.key = b"x-key: geheim" in conn.recv(4096).lower()
            conn.sendall(b"HTTP/1.1 200 OK\r\nContent-Type: " + self.content_type + b"\r\n\r\n")
            while True:
                conn.sendall(FRAME)
                time.sleep(0.02)
        except OSError:
            self.left.set()

    def close(self):
        self.sock.close()


def test_live_refuses_what_is_no_moving_picture(client, cam):
    source = _Source(content_type=b"text/html")
    cam.on, cam.source = True, Live(source.url)
    parent, _ = _person(client, "cam_parent")
    assert client.get(f"{URL}/cam/live", headers=parent).status_code == 502
    assert source.left.wait(5) and live_picture.open_streams() == 0
    source.close()


def test_live_passes_pictures_on_and_lets_go_when_the_person_leaves(client, cam):
    """With a real server: an endless answer must not outlive its reader, and holds no database connection."""
    import uvicorn

    from app.core.database import engine
    from app.main import app

    parent, _ = _person(client, "cam_parent")
    source = _Source()
    cam.on, cam.source = True, Live(source.url, {"X-Key": "geheim"})
    sock = socket.create_server(("127.0.0.1", 0))
    server = uvicorn.Server(uvicorn.Config(app, lifespan="off", log_level="error"))
    thread = threading.Thread(target=lambda: server.run(sockets=[sock]), daemon=True)
    thread.start()
    try:
        base = f"http://127.0.0.1:{sock.getsockname()[1]}"
        with httpx.stream("GET", f"{base}{URL}/cam/live", headers=parent, timeout=10) as r:
            assert r.status_code == 200 and r.headers["content-type"] == "multipart/x-mixed-replace; boundary=frame"
            assert r.headers["x-accel-buffering"] == "no" and "no-store" in r.headers["cache-control"]
            got = b""
            for chunk in r.iter_raw():
                got += chunk
                if got.count(b"\xff\xd8\xff\xd9") >= 5:
                    break
            assert source.key and live_picture.open_streams() == 1
            assert getattr(engine.pool, "checkedout", lambda: 0)() == 0
        assert source.left.wait(8), "the camera is still being read although nobody watches"
        for _ in range(50):
            if live_picture.open_streams() == 0:
                break
            time.sleep(0.1)
        assert live_picture.open_streams() == 0
    finally:
        server.should_exit = True
        thread.join(10)
        source.close()
