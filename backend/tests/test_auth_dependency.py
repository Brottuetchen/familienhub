"""The auth dependency must not block the event loop (pool deadlock, 2026-10-19)."""
import asyncio
import inspect

from app.core.security import get_current_user


def test_get_current_user_runs_in_thread_pool():
    # async def would run its blocking DB checkout on the event loop: with the pool exhausted the
    # whole server froze, because no other request could finish and return its connection.
    assert not inspect.iscoroutinefunction(get_current_user)
    assert not asyncio.iscoroutinefunction(get_current_user)


def test_plugin_page_holds_no_connection_on_the_event_loop():
    # A story page loads many pictures at once; each page request kept a pool connection checked out on the event
    # loop for the whole plugin call, the pool ran dry and the server froze (prod 2026-11-28).
    from app.routers import plugin_pages

    assert "db" not in inspect.signature(plugin_pages.serve_page).parameters
    assert not inspect.iscoroutinefunction(plugin_pages._page_user)
