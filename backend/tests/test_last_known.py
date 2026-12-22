"""Slow and failing outside services: what "Today" gets instead of waiting."""

import asyncio

import pytest

from app.services.last_known import LastKnown


class Service:
    def __init__(self):
        self.calls, self.value, self.delay, self.error = 0, "alt", 0.0, None

    async def __call__(self):
        self.calls += 1
        value, error = self.value, self.error
        await asyncio.sleep(self.delay)
        if error:
            raise error
        return {"value": value}


def _run(scenario, **options):
    service = Service()
    asyncio.run(scenario(LastKnown(**{"keep": 60, "patience": 0.05, **options}), service))


def test_quick_answers_are_always_new():
    async def scenario(known, service):
        assert await known.get("k", service) == {"value": "alt"}
        service.value = "neu"
        assert await known.get("k", service) == {"value": "neu"}

    _run(scenario)


def test_slow_answer_is_replaced_by_the_last_one_and_arrives_later():
    async def scenario(known, service):
        await known.get("k", service)
        service.value, service.delay = "neu", 0.15
        assert await known.get("k", service) == {"value": "alt"}
        await asyncio.sleep(0.2)
        assert known._values["k"][1] == {"value": "neu"}
        assert not known._running

    _run(scenario)


def test_without_a_usable_answer_the_caller_waits():
    async def scenario(known, service):
        service.delay = 0.1
        assert await known.get("k", service) == {"value": "alt"}
        service.value = "neu"
        assert await known.get("andere", service) == {"value": "neu"}  # another key is another question
        known.keep = 0
        assert await known.get("k", service) == {"value": "neu"}  # too old to stand in

    _run(scenario)


def test_fresh_answer_is_not_asked_again():
    async def scenario(known, service):
        first = await known.get("k", service)
        first["value"] = "verändert"  # a caller cannot damage what is stored
        assert await known.get("k", service) == {"value": "alt"}
        assert service.calls == 1

    _run(scenario, fresh=60)


@pytest.mark.parametrize("on_error", [True, False])
def test_failure(on_error):
    async def scenario(known, service):
        await known.get("k", service)
        service.error = RuntimeError("503")
        if on_error:
            assert await known.get("k", service) == {"value": "alt"}
        else:
            with pytest.raises(RuntimeError):
                await known.get("k", service)
        with pytest.raises(RuntimeError):
            await known.get("neu", service)  # nothing to show instead

    _run(scenario, on_error=on_error)


def test_clear_also_discards_what_is_on_its_way():
    async def scenario(known, service):
        await known.get("k", service)
        service.delay = 0.1
        await known.get("k", service)  # still running
        known.clear()
        await asyncio.sleep(0.15)
        assert known._values == {}

    _run(scenario)


def test_caller_that_gives_up_does_not_stop_the_request():
    async def scenario(known, service):
        service.delay = 0.1
        with pytest.raises(asyncio.TimeoutError):
            await asyncio.wait_for(known.get("k", service), 0.02)
        await asyncio.sleep(0.15)
        assert known._values["k"][1] == {"value": "alt"}

    _run(scenario)


# --- where it is used ---


def test_weather_survives_a_short_outage_but_the_connection_test_does_not(monkeypatch):
    from app.connectors.weather_connector import WeatherConnector

    weather = WeatherConnector()
    monkeypatch.setattr(WeatherConnector, "is_configured", True)
    answers = [{"current": {"temperature_2m": 3, "weather_code": 0}}]

    async def ask(path, **kwargs):
        if not answers:
            raise RuntimeError("503")
        return answers.pop()

    monkeypatch.setattr(weather, "_get_json", ask)

    async def scenario():
        assert (await weather.get_current())["temperature"] == 3
        assert (await weather.get_current())["temperature"] == 3  # same ten minutes: not asked again
        weather._answers.fresh = 0
        assert (await weather.get_current())["temperature"] == 3
        with pytest.raises(RuntimeError):
            await weather._probe()

    asyncio.run(scenario())


def test_cookidoo_login_does_not_hold_up_the_plan(monkeypatch):
    from datetime import date
    from types import SimpleNamespace as NS

    from app.services import cookidoo

    service = cookidoo.CookidooService()
    service._weeks.patience = 0.05
    monday = date(2026, 12, 21)
    recipe = NS(name="Suppe", id="r1", total_time=600, thumbnail=None, image=None, url="u")
    delay = [0.0]

    async def call(fn):
        await asyncio.sleep(delay[0])
        return [NS(id="2026-12-22", recipes=[recipe])]

    monkeypatch.setattr(service, "call", call)

    async def scenario():
        plan = await service.plan_between(monday, monday.replace(day=22))
        assert [r["title"] for r in plan["2026-12-22"]] == ["Suppe"]
        delay[0] = 1.0
        started = asyncio.get_running_loop().time()
        assert await service.plan_between(monday, monday.replace(day=22)) == plan
        assert asyncio.get_running_loop().time() - started < 0.5
        await service.add(monday, "r2")
        assert service._weeks._values == {}  # a changed plan is never answered from memory

    asyncio.run(scenario())


def test_connectors_share_one_tls_context(monkeypatch):
    from app.connectors.base import BaseConnector, tls_context

    tls_context.cache_clear()
    BaseConnector()._client()
    BaseConnector()._client()
    assert tls_context.cache_info().misses == 1
