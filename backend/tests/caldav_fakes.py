"""Fake CalDAV servers for the performance tests: they sleep and count every round trip.

``FakeDAV`` is a server that has to be asked property by property. ``ListingDAV`` answers one PROPFIND with
everything about all calendars, like Nextcloud does, and parses it with the caldav library's own code.
"""

import threading
import time
from datetime import datetime, timedelta
from types import SimpleNamespace as NS

from icalendar import Calendar

HOME = "/remote.php/dav/calendars/perf/"

BASE = "https://cloud.perf.example/remote.php/dav"
LATENCY = 0.05


class Server:
    """Counts every round trip and sleeps for each one."""

    def __init__(self, latency=LATENCY):
        self.latency = latency
        self.calls = []
        self.clients = 0
        self.running = self.most_running = 0
        self.tags = {}  # calendar -> change tag; counted up by a test that changes a calendar
        self.with_tags = True
        self._count = threading.Lock()

    def hit(self, what):
        with self._count:
            self.calls.append(what)
            self.running += 1
            self.most_running = max(self.most_running, self.running)
        time.sleep(self.latency)
        with self._count:
            self.running -= 1


class FakeTodo:
    def __init__(self, uid, summary):
        cal = Calendar.from_ical(f"BEGIN:VCALENDAR\nBEGIN:VTODO\nUID:{uid}\nSUMMARY:{summary}\nEND:VTODO\nEND:VCALENDAR\n")
        self.icalendar_component = next(c for c in cal.walk() if c.name == "VTODO")


class FakeEvent:
    def __init__(self, uid, summary):
        start = datetime.now().replace(hour=23, minute=0, second=0, microsecond=0)
        cal = Calendar.from_ical(
            f"BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:{uid}\nSUMMARY:{summary}\n"
            f"DTSTART:{start:%Y%m%dT%H%M%S}\nDTEND:{start + timedelta(hours=1):%Y%m%dT%H%M%S}\nEND:VEVENT\nEND:VCALENDAR\n")
        self.icalendar_component = next(c for c in cal.walk() if c.name == "VEVENT")


class FakeCalendar:
    def __init__(self, server, name, components):
        self.server, self.name, self.components = server, name, components
        self.url = f"{BASE}/calendars/perf/{name}"

    def get_supported_components(self):
        self.server.hit("components")
        return self.components

    def get_properties(self, props):
        self.server.hit("color")
        return {"{http://apple.com/ns/ical/}calendar-color": "#112233"}

    def todos(self, include_completed=False):
        self.server.hit("todos")
        return [FakeTodo(f"{self.name}-1", f"Aufgabe {self.name}")]

    def search(self, todo=None, **kwargs):
        if todo:
            raise RuntimeError("400 unsupported filter")  # tasks only the library's way, with todos()
        self.server.hit("events")
        return [FakeEvent(f"{self.name}-e", f"Termin {self.name}")]


class FakeDAV:
    def __init__(self, server, **kwargs):
        self.server = server
        server.clients += 1

    def principal(self):
        self.server.hit("principal")
        return NS(calendars=self._calendars)

    def _calendars(self):
        self.server.hit("calendars")
        return [FakeCalendar(self.server, "Anna", ["VTODO"]), FakeCalendar(self.server, "Familie", ["VTODO"]),
                FakeCalendar(self.server, "Privat", ["VEVENT"]), FakeCalendar(self.server, "Ferien", ["VEVENT"])]



class ListedCalendar(FakeCalendar):
    """A calendar whose tasks and events are read with ``search``, as the real library does."""

    ical = {}  # calendar name -> list of (url, VTODO lines); set by a test

    def __init__(self, server, name, url):
        super().__init__(server, name, [])
        self.url = str(url)

    def search(self, todo=None, filters=(), **kwargs):
        if not todo:
            return super().search(**kwargs)
        prop = filters[0].attributes["name"]
        self.server.hit(f"todos:{self.name}:{prop}")
        out = []
        for url, lines in self.ical.get(self.name, [("1.ics", f"UID:{self.name}-1\nSUMMARY:Aufgabe {self.name}")]):
            if (prop == "COMPLETED") == ("COMPLETED:" not in lines) or (prop == "STATUS" and "NEEDS-ACTION" in lines):
                data = f"BEGIN:VCALENDAR\nBEGIN:VTODO\n{lines}\nEND:VTODO\nEND:VCALENDAR\n"
                comp = next(c for c in Calendar.from_ical(data).walk() if c.name == "VTODO")
                out.append(NS(url=url, data=data, icalendar_component=comp))
        return out


class ListingDAV(FakeDAV):
    calendars = {"Anna": "VTODO", "Familie": "VTODO", "Privat": "VEVENT", "Ferien": "VEVENT"}

    def __init__(self, server, **kwargs):
        from caldav.lib.url import URL

        super().__init__(server, **kwargs)
        self.url = URL.objectify(BASE)

    def principal(self):
        self.server.hit("principal")
        return NS(calendars=self._calendars, calendar_home_set=NS(url=f"https://cloud.perf.example{HOME}"))

    def propfind(self, url, body, depth):
        from caldav.davclient import DAVResponse

        assert depth == 1 and url.endswith(HOME)
        self.server.hit("listing")
        rows = [f"<d:response><d:href>{HOME}</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype>"
                "</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>"]
        for name, component in self.calendars.items():
            tag = f"<s:getctag>{self.server.tags.get(name, 0)}-x</s:getctag>" if self.server.with_tags else ""
            rows.append(
                f"<d:response><d:href>{HOME}{name}/</d:href><d:propstat><d:prop>"
                f"<d:resourcetype><d:collection/><c:calendar/></d:resourcetype><d:displayname>{name}</d:displayname>"
                f"<a:calendar-color>#112233FF</a:calendar-color>{tag}<c:supported-calendar-component-set>"
                f'<c:comp name="{component}"/></c:supported-calendar-component-set></d:prop>'
                "<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>")
        xml = ('<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav" '
               'xmlns:a="http://apple.com/ns/ical/" xmlns:s="http://calendarserver.org/ns/">' + "".join(rows)
               + "</d:multistatus>").encode()
        return DAVResponse(NS(headers={"Content-Type": "application/xml"}, content=xml, status_code=207, reason=""))


def setup_perf_user(client):
    """A user with a CalDAV account (2 task lists, 2 event calendars); returns the auth header."""
    from app.core.crypto import encrypt
    from app.core.database import SessionLocal
    from app.core.security import get_password_hash
    from app.models.caldav import CalDAVAccount, TaskList
    from app.models.user import User

    with SessionLocal() as db:
        user = db.query(User).filter(User.username == "perf_anna").first()
        if not user:
            user = User(username="perf_anna", email="perf@test.de", hashed_password=get_password_hash("pw-12345"),
                        role="partner")
            db.add(user)
            db.commit()
            db.refresh(user)
        db.query(CalDAVAccount).filter(CalDAVAccount.user_id == user.id).delete()
        db.query(TaskList).filter(TaskList.user_id == user.id).delete()
        db.add(CalDAVAccount(user_id=user.id, url=BASE, username="anna", password_enc=encrypt("secret")))
        db.add(TaskList(user_id=user.id, caldav_url=f"{BASE}/calendars/perf/Anna", display_name="Anna",
                        kind="personal", owner_user_id=user.id))
        db.add(TaskList(user_id=user.id, caldav_url=f"{BASE}/calendars/perf/Familie", display_name="Familie", kind="family"))
        db.commit()
    tok = client.post("/api/auth/login", json={"username": "perf_anna", "password": "pw-12345"}).json()["access_token"]
    return {"Authorization": f"Bearer {tok}"}


def app_start(client, h):
    """What the app asks for when it opens: today, three task views, calendar list, a month of events."""
    started = time.monotonic()
    for path in ("/api/today", "/api/tasks?view=mine", "/api/tasks?view=for_me", "/api/tasks?view=family",
                 "/api/calendar/calendars", "/api/calendar/events?days=31"):
        assert client.get(path, headers=h).status_code == 200, path
    return time.monotonic() - started
