"""The browser demo carries the built-in themes as the server sends them (tools/demo_themes.py)."""

import importlib.util
from pathlib import Path


def test_demo_themes_are_up_to_date():
    path = Path(__file__).resolve().parents[2] / "tools" / "demo_themes.py"
    spec = importlib.util.spec_from_file_location("demo_themes", path)
    tool = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tool)
    assert tool.TARGET.read_text(encoding="utf-8") == tool.render(), \
        "run: cd backend && PYTHONPATH=. python ../tools/demo_themes.py"
