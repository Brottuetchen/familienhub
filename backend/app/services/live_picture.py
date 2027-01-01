"""Passing on the moving picture of a plugin card (motion JPEG) without exposing the camera server to the app.

The plugin only names the address (``Plugin.card_live``). The hub opens it, checks the type and hands the bytes on
until the person leaves, the source ends or ``MAX_SECONDS`` are over. The app then connects again, which also checks
the login again.
"""

from __future__ import annotations

import re
import time
from typing import Optional

import httpx
from fastapi import HTTPException, Request
from fastapi.responses import StreamingResponse

from app.core.logging_config import get_logger
from app.plugins.base import Live, Plugin

logger = get_logger("services.live_picture")

MAX_SECONDS = 30 * 60
MAX_STREAMS = 20  # of the whole hub
TYPE_RE = re.compile(r"""^multipart/x-mixed-replace;\s*boundary="?[A-Za-z0-9'()+_,./:=?-]{1,72}"?$""", re.I)
UNAVAILABLE = "Kamerabild nicht verfügbar"

_open = 0


def open_streams() -> int:
    return _open


class _LiveResponse(StreamingResponse):
    """Closes the source however the answer ends, even if the person left before the first byte."""

    def __init__(self, upstream: httpx.Response, client: httpx.AsyncClient, request: Request):
        self._upstream, self._client, self._request = upstream, client, request
        super().__init__(self._parts(), media_type=upstream.headers["content-type"], headers={
            "Cache-Control": "private, no-store",
            "X-Accel-Buffering": "no",  # nginx: pass every picture on at once
        })

    async def _parts(self):
        started = checked = time.monotonic()
        try:
            async for chunk in self._upstream.aiter_raw():
                yield chunk
                now = time.monotonic()
                if now - checked >= 1:
                    checked = now
                    if now - started > MAX_SECONDS or await self._request.is_disconnected():
                        return
        except httpx.HTTPError as exc:
            logger.info("Live picture ended: %s", type(exc).__name__)

    async def __call__(self, scope, receive, send) -> None:
        global _open
        try:
            await super().__call__(scope, receive, send)
        finally:
            _open -= 1
            await self._upstream.aclose()
            await self._client.aclose()


async def relay(plugin: Plugin, live: Optional[Live], request: Request) -> StreamingResponse:
    global _open
    if not isinstance(live, Live) or not str(live.url).startswith(("http://", "https://")):
        raise HTTPException(502, UNAVAILABLE)
    if _open >= MAX_STREAMS:
        raise HTTPException(503, "Zu viele Kamerabilder gleichzeitig")
    _open += 1
    client = httpx.AsyncClient(timeout=httpx.Timeout(10, read=20), follow_redirects=False)
    try:
        upstream = await client.send(client.build_request("GET", live.url, headers=live.headers), stream=True)
        if upstream.status_code != 200 or not TYPE_RE.match(upstream.headers.get("content-type", "")):
            logger.warning("Plugin %s: live picture answered %s, %s", plugin.id, upstream.status_code,
                           upstream.headers.get("content-type", "-")[:40])
            await upstream.aclose()
            raise HTTPException(502, UNAVAILABLE)
        return _LiveResponse(upstream, client, request)
    except BaseException as exc:
        _open -= 1
        await client.aclose()
        if isinstance(exc, (httpx.HTTPError, httpx.InvalidURL)):  # never the text: it may contain the address
            logger.warning("Plugin %s: live picture not reachable: %s", plugin.id, type(exc).__name__)
            raise HTTPException(502, UNAVAILABLE) from None
        raise
