"""Shared CalDAV state: one HTTP client per account, the calendar list per account and a short read cache.

Why: every request used to build a new ``DAVClient`` and repeat principal discovery, ``calendars()``,
``get_supported_components()`` and the colour lookup per calendar before the one REPORT that matters.
On a real hub that was 1.3-2 s per call and ``/api/today`` needed several of them.

- ``client_for``: one ``DAVClient`` (one ``requests`` session with its connection pool) per account. The
  session is safe to share between threads for plain requests; the table is bounded (LRU).
- ``calendars``: calendars of an account with name, colour and supported components, cached for
  ``CALENDAR_TTL`` seconds. One PROPFIND answers all of that; servers that do not play along are asked
  the caldav library's way, property by property. The entries keep the calendar's URL as listed: the caldav library rewrites
  ``calendar.url`` to ``host:443`` after a request, so compare with ``_normalize_url`` only.
- ``recall`` / ``remember``: what a calendar answered to a query, valid as long as the calendar's change tag
  (``getctag``, part of the listing) stays the same. Usually nothing changed since the last look, and then the
  listing is the only request. Servers without change tags are simply asked every time.
- ``run_parallel``: the REPORTs of several calendars at once, so a screen waits for the slowest one and not
  for the sum.
- ``read_get`` / ``read_put``: results of event/task reads for ``READ_TTL`` seconds, keyed by account and
  user. Dropped by ``clear_reads`` on every write (connector writes and, as a safety net, every changing
  HTTP request, see ``app.main``).

Accounts are identified by a hash of URL, user and password, so a changed account never sees old data.
"""

from __future__ import annotations

import json
import threading
import time
from collections import OrderedDict
from concurrent.futures import ThreadPoolExecutor
from copy import deepcopy
from dataclasses import dataclass, field
from hashlib import sha256
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple
from urllib.parse import quote

from app.config import settings

CALENDAR_TTL = 300
READ_TTL = 45
MAX_ACCOUNTS = 32
MAX_READS = 500
REQUEST_TIMEOUT = 30  # seconds; without a limit a server that never answers keeps worker threads forever
MAX_PARALLEL = 3  # requests per read; a small Nextcloud gets slower, not faster, with more
MAX_ANSWERS = 150
SHARED_LISTING = 5  # seconds: reads that start together (events and tasks of "Today") share one listing

_lock = threading.RLock()
_clients: "OrderedDict[str, Any]" = OrderedDict()
_calendars: Dict[str, Tuple[float, List["CalInfo"]]] = {}
_homes: Dict[str, str] = {}  # calendar home per account: finding it takes two round trips and it never moves
_reads: Dict[Any, Tuple[float, Any]] = {}
_answers: "OrderedDict[Any, Tuple[str, Any]]" = OrderedDict()  # (account, calendar, query) -> (change tag, answer)
_changed_at = 0.0  # last write through the hub; change tags listed before it are no longer trusted
_listing_locks: Dict[str, threading.Lock] = {}  # one listing at a time per account: parallel readers share it
stats = {"calendar_listings": 0, "client_builds": 0, "read_hits": 0, "read_misses": 0}


def account_key(url: Any, username: Any, password: Any) -> str:
    return sha256(json.dumps([str(url), str(username), str(password)]).encode()).hexdigest()[:24]


def client_for(url: str, username: str, password: str):
    """The account's shared ``DAVClient``."""
    import caldav

    key = account_key(url, username, password)
    with _lock:
        client = _clients.get(key)
        if client is not None:
            _clients.move_to_end(key)
            return client
        client = caldav.DAVClient(url=url, username=username, password=password, timeout=REQUEST_TIMEOUT,
                                  ssl_verify_cert=settings.verify_tls)
        stats["client_builds"] += 1
        _clients[key] = client
        while len(_clients) > MAX_ACCOUNTS:
            _clients.popitem(last=False)
        return client


@dataclass
class CalInfo:
    """A calendar of an account. Name, colour and components are looked up once and remembered."""

    cal: Any
    url: str  # as listed, before any request rewrote it
    account: str = ""
    tag: Optional[str] = None  # changes with every change in the calendar; None: the server has no such tag
    _memo: Dict[str, Any] = field(default_factory=dict)
    _lock: Any = field(default_factory=threading.Lock, repr=False)

    def _once(self, key: str, fn: Callable[[], Any]) -> Any:
        with self._lock:
            if key not in self._memo:
                self._memo[key] = fn()
            return self._memo[key]

    @property
    def name(self) -> Optional[str]:
        return self._once("name", lambda: _safe(lambda: str(self.cal.name)))

    @property
    def color(self) -> Optional[str]:
        from app.connectors.caldav_connector import calendar_color

        return self._once("color", lambda: calendar_color(self.cal))

    @property
    def components(self) -> Optional[List[str]]:
        """Upper-case component names, or None when the server could not tell."""
        with self._lock:
            if "components" not in self._memo:
                found = _safe(lambda: [str(c).upper() for c in self.cal.get_supported_components()])
                if found is None:
                    return None  # a failed lookup is retried on the next request, never remembered
                self._memo["components"] = found
            return self._memo["components"]

    def supports(self, component: str) -> Optional[bool]:
        comps = self.components
        return None if comps is None else component in comps


_DAV, _CALDAV, _APPLE = "{DAV:}", "{urn:ietf:params:xml:ns:caldav}", "{http://apple.com/ns/ical/}"
_CALSERVER = "{http://calendarserver.org/ns/}"
_LISTING = (
    '<?xml version="1.0" encoding="utf-8"?>'
    '<d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav" xmlns:a="http://apple.com/ns/ical/"'
    ' xmlns:s="http://calendarserver.org/ns/"><d:prop>'
    "<d:resourcetype/><d:displayname/><a:calendar-color/><c:supported-calendar-component-set/><s:getctag/>"
    "</d:prop></d:propfind>"
)


def is_network_error(exc: BaseException) -> bool:
    """The server was not reached (or did not answer in time): asking again differently does not help."""
    from requests.exceptions import ConnectionError as Unreachable, Timeout

    return isinstance(exc, (Unreachable, Timeout))


def _list_home(client: Any, home_url: str, account: str) -> List[CalInfo]:
    """All calendars below ``home_url`` with name, colour, components and change tag from a single PROPFIND."""
    import caldav

    from app.connectors.caldav_connector import normalize_color

    response = client.propfind(home_url, _LISTING, 1)
    if response.status != 207:
        return []
    home = caldav.CalendarSet(client=client, url=home_url)
    infos = []
    for path, props in response.find_objects_and_props().items():
        kind = props.get(_DAV + "resourcetype")
        if kind is None or kind.find(_CALDAV + "calendar") is None:
            continue  # the home itself, inbox, outbox, trash bin
        name, color, tag = (e.text if e is not None else None for e in (
            props.get(_DAV + "displayname"), props.get(_APPLE + "calendar-color"), props.get(_CALSERVER + "getctag")))
        url = home.url.join(quote(path))  # like the caldav library, so stored calendar ids stay the same
        cal = caldav.Calendar(client=client, url=url, parent=home, name=name, id=path.rstrip("/").rsplit("/", 1)[-1])
        info = CalInfo(cal=cal, url=str(url), account=account, tag=tag or None)
        info._memo.update(name=name, color=normalize_color(color))
        components = props.get(_CALDAV + "supported-calendar-component-set")
        if components is not None:  # otherwise asked per calendar, see CalInfo.components
            info._memo["components"] = [str(c.get("name")).upper() for c in components]
        infos.append(info)
    return infos


def _list_calendars(client: Any, key: str) -> List[CalInfo]:
    home = _homes.get(key)
    if home:
        infos = _try(lambda: _list_home(client, home, key))
        if infos:
            return infos
        _homes.pop(key, None)  # moved or refused: look for it again
    principal = client.principal()
    home = _try(lambda: str(principal.calendar_home_set.url))
    infos = _try(lambda: _list_home(client, home, key)) if home else None
    if infos:
        _homes[key] = home
        return infos
    return [CalInfo(cal=c, url=str(c.url)) for c in principal.calendars()]


def _try(fn: Callable[[], Any]) -> Any:
    """None when the server does not support this; an unreachable server still raises."""
    try:
        return fn()
    except Exception as exc:  # noqa: BLE001
        if is_network_error(exc):
            raise
        return None


def run_parallel(jobs: Sequence[Callable[[], Any]]) -> List[Any]:
    """Results in the order of ``jobs``; a job that failed yields its exception instead of a result."""

    def attempt(job: Callable[[], Any]) -> Any:
        try:
            return job()
        except Exception as exc:  # noqa: BLE001 - handed to the caller
            return exc

    if len(jobs) < 2:
        return [attempt(job) for job in jobs]
    with ThreadPoolExecutor(max_workers=min(len(jobs), MAX_PARALLEL), thread_name_prefix="caldav") as pool:
        return list(pool.map(attempt, jobs))


def calendars(url: str, username: str, password: str, refresh: bool = False, current: bool = False) -> List[CalInfo]:
    """Calendars of the account (cached). Raises what the server raises; errors are never cached.

    ``current``: the change tags are going to be compared, so the listing must be a new one. Without change tags
    that would only cost time, the cached listing is as good then.
    """
    key = account_key(url, username, password)
    with _lock:
        gate = _listing_locks.setdefault(key, threading.Lock())
    with gate:
        with _lock:
            hit = _calendars.get(key)
            if hit and not refresh:
                listed_at, infos = hit
                age = time.monotonic() - listed_at
                outdated = current and any(i.tag for i in infos) and (age > SHARED_LISTING or listed_at <= _changed_at)
                if age < CALENDAR_TTL and not outdated:
                    return list(infos)
        client = client_for(url, username, password)
        started = time.monotonic()
        infos = _list_calendars(client, key)
        stats["calendar_listings"] += 1
        with _lock:
            _calendars[key] = (started, infos)
        return list(infos)


def recall(info: CalInfo, query: Any) -> Optional[Any]:
    """The calendar's earlier answer to ``query`` if nothing in it has changed since. Read only, do not modify."""
    if query is None:
        return None
    with _lock:
        tag, answer = _answers.get((info.account, info.url, query), (None, None))
        if tag is None or tag != info.tag:
            return None
        _answers.move_to_end((info.account, info.url, query))
        return answer


def remember(info: CalInfo, query: Any, answer: Any) -> None:
    """``answer`` was read after ``info`` was listed, so it is at least as new as the tag says."""
    if info.tag is None or query is None:
        return
    with _lock:
        _answers[(info.account, info.url, query)] = (info.tag, answer)
        while len(_answers) > MAX_ANSWERS:
            _answers.popitem(last=False)


def ask_changed(infos: List[CalInfo], query: Any, ask: Callable[[List[CalInfo]], List[Any]]) -> List[Any]:
    """The answer of each calendar (or its exception); ``ask`` gets only the calendars that may have changed.

    ``query``: what is asked, the same value for the same question; None if it will not be asked again."""
    answers = [recall(info, query) for info in infos]
    changed = [i for i, answer in enumerate(answers) if answer is None]
    for i, answer in zip(changed, ask([infos[i] for i in changed]) if changed else []):
        answers[i] = answer
        if not isinstance(answer, Exception):
            remember(infos[i], query, answer)
    return answers


def invalidate_account(url: Any = None, username: Any = None, password: Any = None) -> None:
    """Forget client and calendar list (all accounts without arguments)."""
    with _lock:
        if url is None:
            _clients.clear()
            _calendars.clear()
            _homes.clear()
            return
        key = account_key(url, username, password)
        _clients.pop(key, None)
        _calendars.pop(key, None)
        _homes.pop(key, None)


# --- short read cache ---


def read_get(key: Any) -> Optional[Any]:
    with _lock:
        hit = _reads.get(key)
        if hit and hit[0] > time.monotonic():
            stats["read_hits"] += 1
            return deepcopy(hit[1])
        _reads.pop(key, None)
        stats["read_misses"] += 1
    return None


def read_put(key: Any, value: Any, ttl: float = READ_TTL) -> None:
    with _lock:
        if len(_reads) >= MAX_READS:
            now = time.monotonic()
            for k in [k for k, (exp, _) in _reads.items() if exp <= now] or list(_reads)[:50]:
                _reads.pop(k, None)
        _reads[key] = (time.monotonic() + ttl, deepcopy(value))


def clear_reads() -> None:
    global _changed_at
    with _lock:
        _reads.clear()
        _changed_at = time.monotonic()


def reset() -> None:
    """Forget everything (tests)."""
    with _lock:
        _clients.clear()
        _calendars.clear()
        _homes.clear()
        _reads.clear()
        _answers.clear()
        _listing_locks.clear()
        for k in stats:
            stats[k] = 0


def _safe(fn):
    try:
        return fn()
    except Exception:  # noqa: BLE001
        return None
