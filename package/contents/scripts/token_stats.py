#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 mortasoft
# SPDX-License-Identifier: MIT
"""Calcula estadísticas locales de uso de tokens para OpenCode y Claude Code.

Uso:
    token_stats.py [--opencode-db RUTA] [--claude-dir RUTA] [--pretty]

Siempre imprime un único objeto JSON por stdout en modo solo lectura sobre los
registros locales de OpenCode (SQLite) y Claude Code (JSONL con caché incremental).
"""

from __future__ import annotations

import argparse
import json
import os
import sqlite3
import sys
import tempfile
import time
from datetime import datetime, timedelta, timezone
from urllib.parse import quote

DEFAULT_OPENCODE_DB = "~/.local/share/opencode/opencode.db"
DEFAULT_CLAUDE_DIR = "~/.claude/projects"
CACHE_VERSION = 1
MAX_TOP_MODELS = 5

# Tarifas por 1M de tokens: (input, output, cache_read, cache_write) en USD.
PRICING_PER_M = (
    ("opus", (15.0, 75.0, 1.5, 18.75)),
    ("sonnet", (3.0, 15.0, 0.3, 3.75)),
    ("haiku", (0.8, 4.0, 0.08, 1.0)),
    ("deepseek", (0.27, 1.10, 0.07, 0.27)),
    ("gemini", (1.25, 10.0, 0.31, 1.25)),
    ("qwen", (0.40, 1.20, 0.10, 0.40)),
    ("gpt-", (2.50, 10.0, 1.25, 2.50)),
)

SPANISH_MONTHS = (
    "ene", "feb", "mar", "abr", "may", "jun",
    "jul", "ago", "sep", "oct", "nov", "dic",
)


def expand(path: str) -> str:
    return os.path.expanduser(os.path.expandvars(path))


def state_dir() -> str:
    override = os.environ.get("AIMETER_STATE_DIR")
    if override:
        return expand(override)
    base = os.environ.get("XDG_STATE_HOME") or "~/.local/state"
    return os.path.join(expand(base), "aimeter")


def cache_path() -> str:
    return os.path.join(state_dir(), "token-cache.json")


def to_int(value) -> int:
    try:
        num = int(float(value))
        return num if num > 0 else 0
    except (TypeError, ValueError):
        return 0


def to_float(value) -> float:
    try:
        num = float(value)
        if num != num:  # NaN
            return 0.0
        return num if num > 0 else 0.0
    except (TypeError, ValueError):
        return 0.0


def parse_iso_ms(value) -> int:
    if not value:
        return 0
    try:
        text = str(value).strip()
        if text.endswith("Z") or text.endswith("z"):
            text = text[:-1] + "+00:00"
        moment = datetime.fromisoformat(text)
        if moment.tzinfo is None:
            moment = moment.replace(tzinfo=timezone.utc)
        return int(moment.timestamp() * 1000)
    except Exception:
        return 0


def estimate_cost(
    model: str,
    provider_id: str,
    inp: int,
    out: int,
    reasoning: int,
    cache_read: int,
    cache_write: int,
    reported_cost: float = 0.0,
) -> float:
    if reported_cost > 0:
        return reported_cost
    pid = (provider_id or "").strip().lower()
    m = (model or "").strip().lower()
    if pid in ("ollama", "strata") or m.endswith("-free"):
        return 0.0
    rates = None
    for needle, price in PRICING_PER_M:
        if needle in m:
            rates = price
            break
    if not rates:
        return 0.0
    r_in, r_out, r_cr, r_cw = rates
    billable_out = out + reasoning
    return (
        (inp * r_in)
        + (billable_out * r_out)
        + (cache_read * r_cr)
        + (cache_write * r_cw)
    ) / 1_000_000.0


def load_cache() -> dict:
    try:
        with open(cache_path(), "r", encoding="utf-8") as handle:
            data = json.load(handle)
        if isinstance(data, dict) and data.get("version") == CACHE_VERSION and isinstance(data.get("files"), dict):
            return data
    except (OSError, ValueError):
        pass
    return {"version": CACHE_VERSION, "files": {}}


def save_cache(data: dict) -> None:
    path = cache_path()
    directory = os.path.dirname(path)
    try:
        os.makedirs(directory, exist_ok=True)
        fd, tmp_path = tempfile.mkstemp(prefix=".token-cache-", suffix=".tmp", dir=directory)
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
    except OSError:
        pass


def collect_opencode(db_path: str, cutoff_ms: int) -> list[dict]:
    path = expand(db_path or DEFAULT_OPENCODE_DB)
    if not os.path.isfile(path):
        return []

    uri = f"file:{quote(path, safe='/')}?mode=ro"
    entries: list[dict] = []
    seen_ids: set[str] = set()

    try:
        con = sqlite3.connect(uri, uri=True, timeout=3)
    except sqlite3.Error:
        return []

    try:
        cur = con.cursor()
        tables = {
            row[0]
            for row in cur.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()
        }

        if "session_message" in tables:
            query = (
                "SELECT id, session_id, time_created, data "
                "FROM session_message "
                "WHERE type = 'assistant' AND time_created >= ?"
            )
            for row_id, session_id, ts_ms, raw_data in cur.execute(query, (cutoff_ms,)):
                if not raw_data:
                    continue
                try:
                    data = json.loads(raw_data)
                except Exception:
                    continue
                if not isinstance(data, dict):
                    continue
                tokens = data.get("tokens")
                if not isinstance(tokens, dict):
                    continue
                cache = tokens.get("cache") if isinstance(tokens.get("cache"), dict) else {}
                inp = to_int(tokens.get("input"))
                out = to_int(tokens.get("output"))
                reasoning = to_int(tokens.get("reasoning"))
                cache_read = to_int(cache.get("read"))
                cache_write = to_int(cache.get("write"))
                total = inp + out + reasoning + cache_read + cache_write
                if total <= 0:
                    continue
                model_obj = data.get("model")
                if isinstance(model_obj, dict):
                    model_id = str(model_obj.get("id") or "desconocido")
                    provider_id = str(model_obj.get("providerID") or "")
                else:
                    model_id = str(data.get("modelID") or model_obj or "desconocido")
                    provider_id = str(data.get("providerID") or "")
                reported_cost = to_float(data.get("cost"))
                cost = estimate_cost(model_id, provider_id, inp, out, reasoning, cache_read, cache_write, reported_cost)
                rid = str(row_id or "")
                if rid:
                    seen_ids.add(rid)
                entries.append(
                    {
                        "t": to_int(ts_ms),
                        "s": str(session_id or ""),
                        "m": model_id,
                        "i": inp,
                        "o": out,
                        "r": reasoning,
                        "cr": cache_read,
                        "cw": cache_write,
                        "c": cost,
                    }
                )

        if "message" in tables:
            query = (
                "SELECT id, session_id, time_created, data "
                "FROM message "
                "WHERE time_created >= ?"
            )
            for row_id, session_id, ts_ms, raw_data in cur.execute(query, (cutoff_ms,)):
                rid = str(row_id or "")
                if rid and rid in seen_ids:
                    continue
                if not raw_data:
                    continue
                try:
                    data = json.loads(raw_data)
                except Exception:
                    continue
                if not isinstance(data, dict) or data.get("role") != "assistant":
                    continue
                tokens = data.get("tokens")
                if not isinstance(tokens, dict):
                    continue
                cache = tokens.get("cache") if isinstance(tokens.get("cache"), dict) else {}
                inp = to_int(tokens.get("input"))
                out = to_int(tokens.get("output"))
                reasoning = to_int(tokens.get("reasoning"))
                cache_read = to_int(cache.get("read"))
                cache_write = to_int(cache.get("write"))
                total = inp + out + reasoning + cache_read + cache_write
                if total <= 0:
                    continue
                model_id = str(data.get("modelID") or "desconocido")
                provider_id = str(data.get("providerID") or "")
                reported_cost = to_float(data.get("cost"))
                cost = estimate_cost(model_id, provider_id, inp, out, reasoning, cache_read, cache_write, reported_cost)
                entries.append(
                    {
                        "t": to_int(ts_ms),
                        "s": str(session_id or ""),
                        "m": model_id,
                        "i": inp,
                        "o": out,
                        "r": reasoning,
                        "cr": cache_read,
                        "cw": cache_write,
                        "c": cost,
                    }
                )
    except sqlite3.Error:
        pass
    finally:
        try:
            con.close()
        except sqlite3.Error:
            pass

    return entries


def parse_claude_jsonl(path: str) -> list[dict]:
    dedup: dict[str, dict] = {}
    anon_entries: list[dict] = []

    try:
        with open(path, "r", encoding="utf-8", errors="replace") as handle:
            for line in handle:
                if '"usage"' not in line:
                    continue
                try:
                    obj = json.loads(line)
                except Exception:
                    continue
                if not isinstance(obj, dict):
                    continue
                msg = obj.get("message")
                if not isinstance(msg, dict):
                    continue
                usage = msg.get("usage")
                if not isinstance(usage, dict):
                    continue
                model = str(msg.get("model") or "")
                if not model or model == "<synthetic>":
                    continue
                inp = to_int(usage.get("input_tokens"))
                out = to_int(usage.get("output_tokens"))
                cache_read = to_int(usage.get("cache_read_input_tokens"))
                cache_write = to_int(usage.get("cache_creation_input_tokens"))
                total = inp + out + cache_read + cache_write
                if total <= 0:
                    continue
                ts_ms = parse_iso_ms(obj.get("timestamp"))
                if ts_ms <= 0:
                    continue
                session_id = str(obj.get("sessionId") or os.path.basename(path))
                cost = estimate_cost(model, "claude", inp, out, 0, cache_read, cache_write, 0.0)
                entry = {
                    "t": ts_ms,
                    "s": session_id,
                    "m": model,
                    "i": inp,
                    "o": out,
                    "r": 0,
                    "cr": cache_read,
                    "cw": cache_write,
                    "c": cost,
                }
                dedup_key = str(msg.get("id") or obj.get("requestId") or "")
                if dedup_key:
                    prev = dedup.get(dedup_key)
                    if prev is None or out >= prev["o"]:
                        dedup[dedup_key] = entry
                else:
                    anon_entries.append(entry)
    except OSError:
        return []

    return list(dedup.values()) + anon_entries


def collect_claude(claude_dir: str, cutoff_ms: int) -> list[dict]:
    root_dir = expand(claude_dir or DEFAULT_CLAUDE_DIR)
    if not os.path.isdir(root_dir):
        return []

    cache = load_cache()
    files_cache = cache["files"]
    cache_dirty = False
    cutoff_sec = (cutoff_ms / 1000.0) - 86400.0
    entries: list[dict] = []
    seen_paths: set[str] = set()

    for dirpath, _dirnames, filenames in os.walk(root_dir):
        for name in filenames:
            if not name.endswith(".jsonl"):
                continue
            full_path = os.path.join(dirpath, name)
            try:
                st = os.stat(full_path)
            except OSError:
                continue
            if st.st_mtime < cutoff_sec:
                continue
            seen_paths.add(full_path)
            cached = files_cache.get(full_path)
            if (
                isinstance(cached, dict)
                and cached.get("mtime_ns") == st.st_mtime_ns
                and cached.get("size") == st.st_size
                and isinstance(cached.get("entries"), list)
            ):
                file_entries = cached["entries"]
            else:
                file_entries = parse_claude_jsonl(full_path)
                files_cache[full_path] = {
                    "mtime_ns": st.st_mtime_ns,
                    "size": st.st_size,
                    "entries": file_entries,
                }
                cache_dirty = True

            for entry in file_entries:
                if entry.get("t", 0) >= cutoff_ms:
                    entries.append(entry)

    # Limpiar de la caché archivos antiguos o eliminados.
    stale_keys = [k for k in files_cache.keys() if k not in seen_paths]
    if stale_keys:
        for k in stale_keys:
            del files_cache[k]
        cache_dirty = True

    if cache_dirty:
        save_cache(cache)

    return entries


def empty_totals() -> dict:
    return {
        "total": 0,
        "input": 0,
        "output": 0,
        "reasoning": 0,
        "cacheRead": 0,
        "cacheWrite": 0,
        "cache": 0,
        "cost": 0.0,
        "messages": 0,
        "sessions": 0,
    }


def make_buckets(range_name: str, now_local: datetime) -> tuple[int, list[dict], callable]:
    today_start = now_local.replace(hour=0, minute=0, second=0, microsecond=0)

    if range_name == "today":
        start_ms = int(today_start.timestamp() * 1000)
        buckets = [
            {"label": f"{h:02d}h", "total": 0, "input": 0, "output": 0, "cache": 0, "cost": 0.0}
            for h in range(24)
        ]

        def indexer(ts_ms: int) -> int:
            dt = datetime.fromtimestamp(ts_ms / 1000.0).astimezone()
            return dt.hour if dt.date() == today_start.date() else -1

        return start_ms, buckets, indexer

    days = 7 if range_name == "7d" else 30
    first_day = today_start - timedelta(days=days - 1)
    start_ms = int(first_day.timestamp() * 1000)
    buckets = []
    for offset in range(days):
        d = first_day + timedelta(days=offset)
        label = f"{d.day} {SPANISH_MONTHS[d.month - 1]}"
        buckets.append({"label": label, "total": 0, "input": 0, "output": 0, "cache": 0, "cost": 0.0})

    first_date = first_day.date()

    def indexer(ts_ms: int) -> int:
        dt = datetime.fromtimestamp(ts_ms / 1000.0).astimezone()
        idx = (dt.date() - first_date).days
        return idx if 0 <= idx < days else -1

    return start_ms, buckets, indexer


def aggregate_provider(entries: list[dict], range_name: str, now_local: datetime) -> dict:
    start_ms, buckets, bucket_idx = make_buckets(range_name, now_local)
    totals = empty_totals()
    sessions: set[str] = set()
    models_map: dict[str, dict] = {}

    for e in entries:
        ts_ms = e.get("t", 0)
        if ts_ms < start_ms:
            continue
        idx = bucket_idx(ts_ms)
        if idx < 0:
            continue
        inp = e["i"]
        out = e["o"]
        reasoning = e["r"]
        cr = e["cr"]
        cw = e["cw"]
        cache = cr + cw
        out_all = out + reasoning
        total = inp + out_all + cache
        cost = e["c"]

        totals["input"] += inp
        totals["output"] += out
        totals["reasoning"] += reasoning
        totals["cacheRead"] += cr
        totals["cacheWrite"] += cw
        totals["cache"] += cache
        totals["total"] += total
        totals["cost"] += cost
        totals["messages"] += 1
        if e["s"]:
            sessions.add(e["s"])

        b = buckets[idx]
        b["total"] += total
        b["input"] += inp
        b["output"] += out_all
        b["cache"] += cache
        b["cost"] += cost

        model_name = e["m"] or "desconocido"
        m_entry = models_map.get(model_name)
        if m_entry is None:
            m_entry = {
                "model": model_name,
                "total": 0,
                "input": 0,
                "output": 0,
                "cache": 0,
                "cost": 0.0,
                "messages": 0,
            }
            models_map[model_name] = m_entry
        m_entry["total"] += total
        m_entry["input"] += inp
        m_entry["output"] += out_all
        m_entry["cache"] += cache
        m_entry["cost"] += cost
        m_entry["messages"] += 1

    totals["sessions"] = len(sessions)
    totals["cost"] = round(totals["cost"], 4)
    for b in buckets:
        b["cost"] = round(b["cost"], 4)

    sorted_models = sorted(models_map.values(), key=lambda x: x["total"], reverse=True)
    if len(sorted_models) > MAX_TOP_MODELS:
        top = sorted_models[:MAX_TOP_MODELS]
        rest = sorted_models[MAX_TOP_MODELS:]
        others = {
            "model": "Otros",
            "total": sum(x["total"] for x in rest),
            "input": sum(x["input"] for x in rest),
            "output": sum(x["output"] for x in rest),
            "cache": sum(x["cache"] for x in rest),
            "cost": round(sum(x["cost"] for x in rest), 4),
            "messages": sum(x["messages"] for x in rest),
        }
        top.append(others)
        sorted_models = top

    for m in sorted_models:
        m["cost"] = round(m["cost"], 4)

    return {
        "totals": totals,
        "buckets": buckets,
        "models": sorted_models,
    }


def combine_range(providers_data: dict[str, dict], range_name: str, now_local: datetime) -> dict:
    totals = empty_totals()
    _start_ms, buckets, _indexer = make_buckets(range_name, now_local)

    for pdata in providers_data.values():
        pt = pdata["totals"]
        totals["total"] += pt["total"]
        totals["input"] += pt["input"]
        totals["output"] += pt["output"]
        totals["reasoning"] += pt["reasoning"]
        totals["cacheRead"] += pt["cacheRead"]
        totals["cacheWrite"] += pt["cacheWrite"]
        totals["cache"] += pt["cache"]
        totals["cost"] += pt["cost"]
        totals["messages"] += pt["messages"]
        totals["sessions"] += pt["sessions"]

        for i, pb in enumerate(pdata["buckets"]):
            gb = buckets[i]
            gb["total"] += pb["total"]
            gb["input"] += pb["input"]
            gb["output"] += pb["output"]
            gb["cache"] += pb["cache"]
            gb["cost"] += pb["cost"]

    totals["cost"] = round(totals["cost"], 4)
    for gb in buckets:
        gb["cost"] = round(gb["cost"], 4)

    return {
        "totals": totals,
        "buckets": buckets,
        "providers": providers_data,
    }


def build_stats(opencode_db: str, claude_dir: str) -> dict:
    now_local = datetime.now().astimezone()
    today_start = now_local.replace(hour=0, minute=0, second=0, microsecond=0)
    cutoff_30d_ms = int((today_start - timedelta(days=29)).timestamp() * 1000)

    opencode_entries = collect_opencode(opencode_db, cutoff_30d_ms)
    claude_entries = collect_claude(claude_dir, cutoff_30d_ms)

    ranges = {}
    for range_name in ("today", "7d", "30d"):
        providers_data = {
            "opencode": aggregate_provider(opencode_entries, range_name, now_local),
            "claude": aggregate_provider(claude_entries, range_name, now_local),
        }
        ranges[range_name] = combine_range(providers_data, range_name, now_local)

    return {
        "ok": True,
        "updatedAt": int(time.time() * 1000),
        "ranges": ranges,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Estadísticas locales de uso de tokens.")
    parser.add_argument("--opencode-db", default=DEFAULT_OPENCODE_DB, help="Ruta a opencode.db")
    parser.add_argument("--claude-dir", default=DEFAULT_CLAUDE_DIR, help="Directorio de proyectos de Claude Code")
    parser.add_argument("--pretty", action="store_true", help="Formatea el JSON")
    args = parser.parse_args()

    try:
        payload = build_stats(args.opencode_db, args.claude_dir)
    except Exception as exc:
        payload = {"ok": False, "error": str(exc), "ranges": {}}

    if args.pretty:
        print(json.dumps(payload, ensure_ascii=False, indent=2))
    else:
        json.dump(payload, sys.stdout, ensure_ascii=False, separators=(",", ":"))
        sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
