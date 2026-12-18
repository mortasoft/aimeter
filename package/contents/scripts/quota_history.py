#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 mortasoft
# SPDX-License-Identifier: MIT
"""Historial local de cuotas por proveedor.

Guarda una muestra cada 5 minutos en un archivo JSON por proveedor dentro de
~/.local/state/aimeter (o $XDG_STATE_HOME/aimeter), conserva 7 días y expone
las series compactadas para las sparklines del widget.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import tempfile
import time

SAMPLE_INTERVAL_MS = 5 * 60 * 1000
RETENTION_MS = 7 * 24 * 60 * 60 * 1000
MAX_24H_POINTS = 144
MAX_7D_POINTS = 168
MAX_POINTS_PER_SERIES = 5000


def now_ms() -> int:
    return int(time.time() * 1000)


def state_dir() -> str:
    override = os.environ.get("AIMETER_STATE_DIR")
    if override:
        return os.path.expanduser(os.path.expandvars(override))
    base = os.environ.get("XDG_STATE_HOME") or "~/.local/state"
    return os.path.join(os.path.expanduser(os.path.expandvars(base)), "aimeter")


def provider_path(provider: str) -> str:
    safe = re.sub(r"[^A-Za-z0-9_.-]+", "_", str(provider or "unknown"))
    return os.path.join(state_dir(), f"history-{safe}.json")


def clamp_percent(value) -> float:
    try:
        number = float(value)
    except (TypeError, ValueError):
        return 0.0
    if number != number:  # NaN
        return 0.0
    return max(0.0, min(100.0, number))


def load_provider_file(path: str) -> dict:
    try:
        with open(path, "r", encoding="utf-8") as handle:
            data = json.load(handle)
        if isinstance(data, dict) and isinstance(data.get("series"), dict):
            return data
    except (OSError, ValueError):
        pass
    return {"version": 1, "series": {}}


def save_provider_file(path: str, data: dict) -> None:
    directory = os.path.dirname(path)
    os.makedirs(directory, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(prefix=".history-", suffix=".tmp", dir=directory)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(data, handle, ensure_ascii=False, separators=(",", ":"))
        os.replace(tmp_path, path)
    finally:
        if os.path.exists(tmp_path):
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


def append_sample(series: dict, key: str, at_ms: int, percent: float) -> bool:
    raw_points = series.get(key)
    points = raw_points if isinstance(raw_points, list) else []
    changed = False

    last_t = None
    last_p = None
    if points:
        last = points[-1]
        if isinstance(last, list) and len(last) >= 2:
            try:
                last_t = int(last[0])
                last_p = float(last[1])
            except (TypeError, ValueError):
                last_t = None
                last_p = None

    if last_t is not None:
        if at_ms < last_t:
            at_ms = last_t
        elapsed = at_ms - last_t
        # Muestreo cada 5 minutos; se guarda antes si hay un descenso claro
        # (reinicio de ventana o corrección a la baja).
        if elapsed < SAMPLE_INTERVAL_MS and percent >= (last_p or 0.0) - 0.5:
            should_append = False
        else:
            should_append = True
            if at_ms <= last_t:
                at_ms = last_t + 1
    else:
        should_append = True

    if should_append:
        points.append([at_ms, round(percent, 2)])
        changed = True

    cutoff = at_ms - RETENTION_MS
    pruned = []
    for point in points:
        if not isinstance(point, list) or len(point) < 2:
            continue
        try:
            if int(point[0]) >= cutoff:
                pruned.append([int(point[0]), round(float(point[1]), 2)])
        except (TypeError, ValueError):
            continue
    if len(pruned) != len(points):
        points = pruned
        changed = True
    if len(points) > MAX_POINTS_PER_SERIES:
        points = points[-MAX_POINTS_PER_SERIES:]
        changed = True

    if points:
        series[key] = points
    elif key in series:
        del series[key]
        changed = True
    return changed


def record_result(result: dict, at_ms: int | None = None) -> bool:
    if not isinstance(result, dict) or not result.get("ok"):
        return False
    provider = str(result.get("provider") or "").strip()
    if not provider:
        return False

    at = int(at_ms if at_ms is not None else now_ms())
    path = provider_path(provider)
    data = load_provider_file(path)
    series = data.setdefault("series", {})
    changed = False

    for group in result.get("groups") or []:
        if not isinstance(group, dict):
            continue
        group_name = str(group.get("name") or "")
        for meter in group.get("meters") or []:
            if not isinstance(meter, dict):
                continue
            key = f"{provider}:{group_name}:{meter.get('key', '')}"
            if append_sample(series, key, at, clamp_percent(meter.get("percent"))):
                changed = True

    for budget in result.get("budgets") or []:
        if not isinstance(budget, dict):
            continue
        key = f"{provider}::budget:{budget.get('key', '')}"
        if append_sample(series, key, at, clamp_percent(budget.get("percent"))):
            changed = True

    if changed:
        data["version"] = 1
        data["provider"] = provider
        save_provider_file(path, data)
    return changed


def downsample(points: list, max_points: int) -> list:
    if len(points) <= max_points:
        return [[int(t), round(float(p), 2)] for t, p in points]
    if max_points <= 1:
        last = points[-1]
        return [[int(last[0]), round(float(last[1]), 2)]]

    start = int(points[0][0])
    end = int(points[-1][0])
    span = max(1, end - start)
    bucket_size = span / float(max_points)
    out = []
    last_bucket = -1
    for t, p in points:
        bucket = int((int(t) - start) / bucket_size)
        if bucket >= max_points:
            bucket = max_points - 1
        sample = [int(t), round(float(p), 2)]
        if bucket != last_bucket:
            out.append(sample)
            last_bucket = bucket
        else:
            out[-1] = sample
    return out


def read_payload(at_ms: int | None = None) -> dict:
    now = int(at_ms if at_ms is not None else now_ms())
    result = {}
    directory = state_dir()
    try:
        names = sorted(os.listdir(directory))
    except OSError:
        names = []

    for name in names:
        if not name.startswith("history-") or not name.endswith(".json"):
            continue
        data = load_provider_file(os.path.join(directory, name))
        series = data.get("series")
        if not isinstance(series, dict):
            continue
        for key, raw_points in series.items():
            if not isinstance(raw_points, list):
                continue
            clean = []
            for point in raw_points:
                if not isinstance(point, list) or len(point) < 2:
                    continue
                try:
                    clean.append((int(point[0]), clamp_percent(point[1])))
                except (TypeError, ValueError):
                    continue
            if not clean:
                continue
            clean.sort(key=lambda item: item[0])
            cutoff_24h = now - 24 * 60 * 60 * 1000
            cutoff_7d = now - 7 * 24 * 60 * 60 * 1000
            p24 = [point for point in clean if point[0] >= cutoff_24h]
            p7 = [point for point in clean if point[0] >= cutoff_7d]
            if not p7:
                continue
            result[key] = {
                "24h": downsample(p24, MAX_24H_POINTS),
                "7d": downsample(p7, MAX_7D_POINTS),
            }

    return {"ok": True, "now": now, "series": result}


def main() -> int:
    parser = argparse.ArgumentParser(description="Historial local de cuotas de IA.")
    subparsers = parser.add_subparsers(dest="command", required=True)

    read_parser = subparsers.add_parser("read", help="Devuelve las series del historial en JSON")
    read_parser.add_argument("--pretty", action="store_true", help="Formatea el JSON")

    args = parser.parse_args()
    try:
        payload = read_payload()
    except Exception as exc:  # nunca dejar al widget sin JSON
        payload = {"ok": False, "error": str(exc), "series": {}}

    if args.pretty:
        print(json.dumps(payload, ensure_ascii=False, indent=2))
    else:
        json.dump(payload, sys.stdout, ensure_ascii=False, separators=(",", ":"))
        sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
