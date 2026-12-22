"""Answers of slow outside services: fresh when they are quick, the last known one when they are not.

"Today" is only as fast as its slowest source. Some of them (a weather service, a shop that wants a new login
once a day) answer within milliseconds most of the time and take several seconds now and then. ``LastKnown``
waits ``patience`` seconds for the real answer. After that it returns the previous one, if there is one that is
not too old, and lets the request finish in the background so that the next caller gets the new answer.
"""

from __future__ import annotations

import asyncio
import time
from copy import deepcopy
from typing import Any, Awaitable, Callable, Dict, Set, Tuple

from app.core.logging_config import get_logger

logger = get_logger("service.last_known")

MAX_KEYS = 100


class LastKnown:
    """``fresh``: seconds an answer is used without asking again. ``keep``: seconds it may stand in for a slow
    (``on_error``: also for a failed) request."""

    def __init__(self, *, keep: float, fresh: float = 0.0, patience: float = 1.0, on_error: bool = False):
        self.keep, self.fresh, self.patience, self.on_error = keep, fresh, patience, on_error
        self._values: Dict[Any, Tuple[float, Any]] = {}
        self._running: Set["asyncio.Task[Any]"] = set()  # the event loop itself keeps only weak references
        self._generation = 0

    def clear(self) -> None:
        """Forget everything, also what is still on its way (it was asked before the change)."""
        self._generation += 1
        self._values.clear()

    async def get(self, key: Any, load: Callable[[], Awaitable[Any]]) -> Any:
        stored = self._values.get(key)
        age = time.monotonic() - stored[0] if stored else None
        if stored and age < self.fresh:
            return deepcopy(stored[1])
        task = asyncio.create_task(self._load(key, load, self._generation))
        self._running.add(task)
        task.add_done_callback(self._finished)
        if not stored or age >= self.keep:
            return await asyncio.shield(task)  # a caller that gives up does not stop the request
        done, _ = await asyncio.wait({task}, timeout=self.patience)
        if done and (task.exception() is None or not self.on_error):
            return task.result()
        return deepcopy(stored[1])

    async def _load(self, key: Any, load: Callable[[], Awaitable[Any]], generation: int) -> Any:
        value = await load()
        if generation == self._generation:
            if len(self._values) >= MAX_KEYS:
                self._values.pop(min(self._values, key=lambda k: self._values[k][0]))
            self._values[key] = (time.monotonic(), deepcopy(value))
        return value

    def _finished(self, task: "asyncio.Task[Any]") -> None:
        self._running.discard(task)
        if not task.cancelled() and task.exception() is not None:
            logger.debug("request failed: %s", type(task.exception()).__name__)
