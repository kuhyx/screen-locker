"""An executor that runs each job on the calling thread.

The unlock credit runs on a worker in production. Most tests only care what
the unlock screen shows, so they run it inline: the future is done by the time
``unlock_screen`` polls it. ``test_unlock_off_thread`` uses the real executor.
"""

from __future__ import annotations

from concurrent.futures import Future
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Callable


class InlineExecutor:
    """``ThreadPoolExecutor`` look-alike with no threads."""

    def __init__(self, *_args: object, **_kwargs: object) -> None:
        """Accept (and ignore) ``max_workers`` and the rest."""

    def submit[T](self, fn: Callable[[], T]) -> Future[T]:
        """Run ``fn`` now. An error it raises escapes here, as it did inline."""
        future: Future[T] = Future()
        future.set_result(fn())
        return future

    def shutdown(self, *, wait: bool = True) -> None:
        """Nothing to stop."""
