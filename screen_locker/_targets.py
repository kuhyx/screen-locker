"""Make Tk controls big enough to hit: WCAG 2.5.5, 44 by 44 pixels."""

from __future__ import annotations

import tkinter as tk
from typing import Protocol

MIN_TARGET_PX = 44


class Sizable(Protocol):
    """The part of a Tk widget that sizing needs."""

    def winfo_reqwidth(self) -> int:
        """Return the width the widget asks for."""

    def winfo_reqheight(self) -> int:
        """Return the height the widget asks for."""

    def cget(self, key: str) -> object:
        """Read an option."""

    def configure(self, **options: object) -> object:
        """Set options."""


def _missing(size: object) -> int:
    """Return the padding per side that lifts ``size`` to the minimum.

    A size that is no number comes from a stand-in widget with no display
    behind it; there is nothing to pad then.
    """
    if not isinstance(size, int) or size >= MIN_TARGET_PX:
        return 0
    return (MIN_TARGET_PX - size + 1) // 2


def _grow(widget: Sizable, option: str, extra: int) -> None:
    """Add ``extra`` pixels to the padding option ``option``."""
    if extra:
        widget.configure(**{option: int(str(widget.cget(option))) + extra})


def grow_button(button: Sizable) -> None:
    """Pad a button or radio button up to the minimum target size."""
    _grow(button, "pady", _missing(button.winfo_reqheight()))
    _grow(button, "padx", _missing(button.winfo_reqwidth()))


def grow_field(field: Sizable) -> None:
    """Widen an entry's or spinbox's border up to the minimum target height.

    The border is flat, so it shows as more of the field's own background.
    """
    extra = _missing(field.winfo_reqheight())
    if extra:
        field.configure(relief=tk.FLAT)
        _grow(field, "borderwidth", extra)
