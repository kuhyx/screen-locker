"""Tests for the 44 px target padding (no display: stand-in widgets)."""

from __future__ import annotations

import tkinter as tk
from unittest.mock import MagicMock

from screen_locker._targets import grow_button, grow_field


def _widget(width: int, height: int) -> MagicMock:
    widget = MagicMock()
    widget.winfo_reqwidth.return_value = width
    widget.winfo_reqheight.return_value = height
    widget.cget.return_value = "3"
    return widget


def test_small_button_is_padded_both_ways() -> None:
    button = _widget(33, 25)
    grow_button(button)
    button.configure.assert_any_call(pady=13)
    button.configure.assert_any_call(padx=9)


def test_large_button_is_left_alone() -> None:
    button = _widget(44, 52)
    grow_button(button)
    button.configure.assert_not_called()


def test_low_field_gets_a_flat_wider_border() -> None:
    field = _widget(200, 21)
    grow_field(field)
    field.configure.assert_any_call(relief=tk.FLAT)
    field.configure.assert_any_call(borderwidth=15)


def test_tall_field_is_left_alone() -> None:
    field = _widget(200, 44)
    grow_field(field)
    field.configure.assert_not_called()


def test_widget_without_a_display_is_left_alone() -> None:
    widget = MagicMock()
    grow_button(widget)
    grow_field(widget)
    widget.configure.assert_not_called()
