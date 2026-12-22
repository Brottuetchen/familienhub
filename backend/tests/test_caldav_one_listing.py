"""One listing for all calendars, change tags and parallel REPORTs, with servers that sleep and count."""

import time
from types import SimpleNamespace as NS
from unittest.mock import patch

import pytest

from app.connectors.nextcloud_tasks_connector import read_todos
from app.services import caldav_cache
from tests.caldav_fakes import BASE, FakeDAV, ListedCalendar, ListingDAV, Server, app_start, setup_perf_user


@pytest.fixture
def listing(client, monkeypatch):
    h = setup_perf_user(client)
    server = Server()
    monkeypatch.setattr(ListedCalendar, "ical", {})
    monkeypatch.setattr("caldav.Calendar", lambda client, url, name=None, **kw: ListedCalendar(server, name, url))
    with patch("caldav.DAVClient", side_effect=lambda **kw: ListingDAV(server, **kw)):
        yield server, h


def _get(client, h, path):
    r = client.get(path, headers=h)
    assert r.status_code == 200
    return r.json()


def _tasks(client, h, view="mine"):
    return [t["title"] for t in _get(client, h, f"/api/tasks?view={view}")["items"]]


def _infos():
    return caldav_cache.calendars(BASE, "anna", "secret")


def test_one_request_lists_all_calendars(listing):
    server, _ = listing
    infos = _infos()
    assert [i.name for i in infos] == ["Anna", "Familie", "Privat", "Ferien"]
    assert {i.color for i in infos} == {"#112233"}
    assert [i.components for i in infos] == [["VTODO"], ["VTODO"], ["VEVENT"], ["VEVENT"]]
    assert infos[0].url == "https://cloud.perf.example/remote.php/dav/calendars/perf/Anna/"
    assert server.calls == ["principal", "listing"]  # no question per calendar
    caldav_cache.calendars(BASE, "anna", "secret", refresh=True)
    assert server.calls == ["principal", "listing", "listing"]  # the calendar home is not looked up again


def test_today_needs_few_round_trips_and_an_unchanged_one_only_the_listing(client, listing):
    server, h = listing
    first = _get(client, h, "/api/today")
    assert [e["title"] for e in first["events"]] == ["Termin Privat", "Termin Ferien"]
    # home, listing, one REPORT per event calendar, two per task list
    assert len(server.calls) == 8, server.calls
    server.calls.clear()
    caldav_cache._reads.clear()  # 45 seconds later
    with patch.object(caldav_cache, "SHARED_LISTING", 0.5):
        time.sleep(0.6)
        again = _get(client, h, "/api/today")
    assert server.calls == ["listing"]
    assert again["events"] == first["events"] and again["tasks"] == first["tasks"]


def test_a_changed_list_is_read_again_and_only_that_one(client, listing):
    server, h = listing
    assert _tasks(client, h, "all") == ["Aufgabe Anna", "Aufgabe Familie"]
    ListedCalendar.ical["Familie"] = [("9.ics", "UID:neu\nSUMMARY:Neu vom Handy")]  # changed in another app
    server.tags["Familie"] = 1
    server.calls.clear()
    caldav_cache.clear_reads()
    assert _tasks(client, h, "all") == ["Aufgabe Anna", "Neu vom Handy"]
    assert sorted(server.calls) == ["listing", "todos:Familie:COMPLETED", "todos:Familie:STATUS"]


def test_own_change_is_visible_at_once(client, listing):
    """After a write the change tags are listed again, even if the last listing is only a moment old."""
    server, h = listing
    _tasks(client, h)
    ListedCalendar.ical["Anna"] = [("1.ics", "UID:Anna-1\nSUMMARY:Umbenannt")]
    server.tags["Anna"] = 1
    client.post("/api/tasks/gibtsnicht/complete", headers=h)  # any changing request
    assert _tasks(client, h) == ["Umbenannt"]


def test_server_without_change_tags_is_always_asked(client, listing):
    server, h = listing
    server.with_tags = False
    _tasks(client, h)
    ListedCalendar.ical["Anna"] = [("1.ics", "UID:Anna-1\nSUMMARY:Umbenannt")]
    server.calls.clear()
    caldav_cache.clear_reads()
    assert _tasks(client, h) == ["Umbenannt"]
    assert "listing" not in server.calls  # the list of calendars itself stays cached for its five minutes


def test_requests_run_side_by_side_but_not_all_at_once(client, listing):
    server, h = listing
    _tasks(client, h, "all")
    assert 1 < server.most_running <= caldav_cache.MAX_PARALLEL


def test_open_tasks_like_the_library(listing):
    """Same rule and order as ``Calendar.todos()``, which needs three requests for it."""
    ListedCalendar.ical["Anna"] = [
        ("late.ics", "UID:1\nSUMMARY:spaeter\nDUE;VALUE=DATE:20270105"),
        ("none.ics", "UID:2\nSUMMARY:ohne Datum\nPRIORITY:5"),
        ("done.ics", "UID:3\nSUMMARY:fertig\nSTATUS:COMPLETED\nCOMPLETED:20261201T080000Z"),
        ("cancelled.ics", "UID:4\nSUMMARY:abgesagt\nSTATUS:CANCELLED"),
        ("again.ics", "UID:5\nSUMMARY:kommt wieder\nSTATUS:NEEDS-ACTION\nCOMPLETED:20261201T080000Z\nDUE:20270101T080000Z"),
        ("both.ics", "UID:6\nSUMMARY:offen\nSTATUS:NEEDS-ACTION\nDUE;VALUE=DATE:20270102"),
    ]
    todos = read_todos(_infos()[:1])[0]
    assert [str(t.icalendar_component["summary"]) for t in todos] == ["kommt wieder", "offen", "spaeter", "ohne Datum"]


def test_server_that_refuses_the_listing_is_asked_the_long_way(client, monkeypatch):
    """No calendar home, an error answer or no calendars in it: fall back to the caldav library."""
    setup_perf_user(client)
    for propfind in (lambda *a: NS(status=501), lambda *a: 1 / 0,
                     lambda *a: NS(status=207, find_objects_and_props=lambda: {})):
        caldav_cache.reset()
        server = Server(latency=0)
        fake = FakeDAV(server)
        fake.propfind = propfind
        principal = fake.principal()
        principal.calendar_home_set = NS(url=f"{BASE}/calendars/perf/")
        monkeypatch.setattr(fake, "principal", lambda principal=principal: principal, raising=False)
        with patch("caldav.DAVClient", return_value=fake):
            assert [i.name for i in _infos()] == ["Anna", "Familie", "Privat", "Ferien"]


def test_unreachable_server_is_not_asked_twice(client):
    from requests.exceptions import ConnectTimeout

    setup_perf_user(client)
    server = Server(latency=0)
    fake = ListingDAV(server)
    calls = []

    def propfind(*args):
        calls.append(args)
        raise ConnectTimeout("down")

    fake.propfind = propfind
    with patch("caldav.DAVClient", return_value=fake):
        with pytest.raises(ConnectTimeout):
            _infos()
    assert len(calls) == 1


def test_refused_task_filter_falls_back_to_the_library():
    class Old:
        url = "x"

        def search(self, **kwargs):
            raise RuntimeError("400 Bad Request")

        def todos(self, include_completed=False):
            return ["offen"]

    class Broken(Old):
        def todos(self, include_completed=False):
            raise RuntimeError("500")

    good, bad = read_todos([caldav_cache.CalInfo(cal=c, url=c.url) for c in (Old(), Broken())])
    assert good == ["offen"] and isinstance(bad, RuntimeError)


def test_app_start_with_one_listing(client, listing):
    server, h = listing
    took = app_start(client, h)
    assert len(server.calls) <= 14, server.calls
    assert took < 2, took
