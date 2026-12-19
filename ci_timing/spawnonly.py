"""
Temporary pytest plugin (not for merging): when SPAWN_ONLY is set, keep only
tests whose function was observed to spawn a Python subprocess
(listed in spawn_python_tests.json, all parametrizations included).
"""
import json
import os
import pathlib
import re

_KEYS = set(json.loads(
    (pathlib.Path(__file__).parent / "spawn_python_tests.json").read_text()))


def _key(nodeid):
    return re.sub(r"\[.*\]$", "", nodeid).split("/")[-1]


def pytest_collection_modifyitems(config, items):
    if not os.environ.get("SPAWN_ONLY"):
        return
    keep, drop = [], []
    for item in items:
        (keep if _key(item.nodeid) in _KEYS else drop).append(item)
    config.hook.pytest_deselected(items=drop)
    items[:] = keep
