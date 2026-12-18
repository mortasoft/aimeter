#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 mortasoft
# SPDX-License-Identifier: MIT
"""Obtiene y normaliza la cuota de OpenCode Go, Claude Code y Antigravity.

Uso:
    quotas.py opencode [--bin RUTA]
    quotas.py claude [--credentials RUTA]
    quotas.py antigravity [--bin RUTA]

Siempre imprime un único objeto JSON por stdout. Los errores esperados se
devuelven como {"ok": false, "error": "..."} para que el widget los muestre.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone

try:
    import quota_history
except Exception:  # el historial es opcional; nunca debe romper la consulta
    quota_history = None

FETCH_TIMEOUT = 20
CLAUDE_USAGE_URL = "https://api.anthropic.com/api/oauth/usage"
CLAUDE_WEB_USAGE_URL = "https://claude.ai/settings/usage"
DEFAULT_CLAUDE_CREDENTIALS = "~/.claude/.credentials.json"
DEFAULT_CLAUDE_CONFIG = "~/.claude.json"
AGY_TOKEN_PATH = "~/.gemini/antigravity-cli/antigravity-oauth-token"


def now_ms() -> int:
    return int(time.time() * 1000)


def expand(path: str) -> str:
    return os.path.expanduser(os.path.expandvars(path))


def shorten(text: str, limit: int = 300) -> str:
    text = " ".join(str(text or "").split())
    return text if len(text) <= limit else text[: limit - 1] + "…"


def clamp_percent(value) -> float:
    try:
        number = float(value)
    except (TypeError, ValueError):
        return 0.0
    if number != number:  # NaN
        return 0.0
    return max(0.0, min(100.0, number))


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


def to_int(value) -> int:
    try:
        return int(float(value))
    except (TypeError, ValueError):
        return 0


def to_float(value):
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def base_result(provider: str, title: str) -> dict:
    return {
        "ok": True,
        "provider": provider,
        "title": title,
        "error": "",
        "account": "",
        "plan": "",
        "usageUrl": "",
        "groups": [],
        "budgets": [],
    }


def fail(provider: str, title: str, error: str, **extra) -> dict:
    result = base_result(provider, title)
    result["ok"] = False
    result["error"] = error
    result.update(extra)
    return result


def read_json_file(path: str):
    with open(path, "r", encoding="utf-8") as handle:
        return json.load(handle)


# ---------------------------------------------------------------------------
# OpenCode Go
# ---------------------------------------------------------------------------


def fetch_opencode(bin_path: str) -> dict:
    title = "OpenCode Go"
    binary = (bin_path or "").strip() or "opencode"
    resolved = shutil.which(binary)
    if not resolved and os.path.isfile(expand(binary)):
        resolved = expand(binary)
    if not resolved:
        return fail("opencode", title, f"No se encontró el ejecutable de opencode («{binary}»).")

    try:
        proc = subprocess.run(
            [resolved, "api", "get", "/api/experimental/usage/limits"],
            capture_output=True,
            text=True,
            timeout=FETCH_TIMEOUT,
        )
    except subprocess.TimeoutExpired:
        return fail("opencode", title, "Tiempo de espera agotado al consultar la cuota de OpenCode.")
    except OSError as exc:
        return fail("opencode", title, f"No se pudo ejecutar opencode: {shorten(exc)}")

    stdout = (proc.stdout or "").strip()
    stderr = (proc.stderr or "").strip()

    payload = None
    if stdout:
        try:
            payload = json.loads(stdout)
        except Exception:
            payload = None

    if not isinstance(payload, dict):
        if proc.returncode != 0:
            detail = shorten(stderr) or shorten(stdout)
            message = f"No se pudo consultar la cuota de OpenCode (código {proc.returncode})."
            if detail:
                message += f" {detail}"
            return fail("opencode", title, message)
        return fail("opencode", title, f"Respuesta no válida de OpenCode: {shorten(stderr or stdout)}")

    if proc.returncode != 0:
        detail = shorten(stderr)
        error_obj = payload.get("error")
        if not detail and isinstance(error_obj, dict):
            detail = shorten(error_obj.get("message") or "")
        if not detail:
            detail = shorten(payload.get("message") or payload.get("error") or stdout)
        message = f"OpenCode devolvió un error ({proc.returncode})"
        if detail:
            message += f": {detail}"
        return fail("opencode", title, message)

    if payload.get("error"):
        error_obj = payload.get("error")
        if isinstance(error_obj, dict):
            detail = error_obj.get("message") or json.dumps(error_obj, ensure_ascii=False)
        else:
            detail = str(error_obj)
        return fail("opencode", title, f"OpenCode devolvió un error: {shorten(detail)}")

    data = payload.get("data")
    if not isinstance(data, dict):
        return fail(
            "opencode",
            title,
            "No hay una sesión activa de OpenCode Console. Inicia sesión con «opencode auth login» o abre la consola de OpenCode.",
        )

    workspace = data.get("workspace") if isinstance(data.get("workspace"), dict) else {}
    go = data.get("go") if isinstance(data.get("go"), dict) else {}

    meters = []
    for key, window in (("rolling", "5h"), ("weekly", "weekly"), ("monthly", "monthly")):
        raw = go.get(key)
        if not isinstance(raw, dict):
            continue
        percent = clamp_percent(raw.get("percent", 0))
        limited = bool(raw.get("limited")) or raw.get("status") == "rate-limited" or percent >= 100
        meters.append(
            {
                "key": key,
                "window": window,
                "percent": percent,
                "limited": limited,
                "resetsAt": to_int(raw.get("resetsAt")),
            }
        )

    budgets = []
    raw_budgets = data.get("budgets")
    if isinstance(raw_budgets, list):
        for index, raw in enumerate(raw_budgets):
            if not isinstance(raw, dict):
                continue
            limit = to_float(raw.get("limit"))
            spent = to_float(raw.get("spent"))
            if limit is None or limit <= 0 or spent is None:
                continue
            percent = clamp_percent((spent / limit) * 100.0)
            budgets.append(
                {
                    "key": f"budget-{index}",
                    "percent": percent,
                    "limited": percent >= 100,
                    "spent": spent,
                    "limit": limit,
                    "resetsAt": to_int(raw.get("resetsAt")),
                    "index": index + 1,
                }
            )

    groups = [{"name": "", "meters": meters}] if meters else []

    if not meters and not budgets:
        result = fail("opencode", title, "La cuenta no tiene una suscripción OpenCode Go activa.")
        result["account"] = str(workspace.get("name") or "")
        result["usageUrl"] = str(workspace.get("usageURL") or "")
        return result

    result = base_result("opencode", title)
    result["account"] = str(workspace.get("name") or "")
    result["usageUrl"] = str(workspace.get("usageURL") or "")
    result["groups"] = groups
    result["budgets"] = budgets
    return result


# ---------------------------------------------------------------------------
# Claude Code
# ---------------------------------------------------------------------------


def claude_meter(payload: dict, field: str, key: str, window: str, label: str = "", short_label: str = ""):
    raw = payload.get(field)
    if not isinstance(raw, dict):
        return None
    value = raw.get("utilization_precise")
    if value is None:
        value = raw.get("utilization")
    if value is None:
        return None
    percent = clamp_percent(value)
    meter = {
        "key": key,
        "window": window,
        "percent": percent,
        "limited": bool(raw.get("locked_reason")) or percent >= 100,
        "resetsAt": parse_iso_ms(raw.get("resets_at")),
    }
    if label:
        meter["label"] = label
    if short_label:
        meter["shortLabel"] = short_label
    return meter


def fetch_claude(credentials_path: str) -> dict:
    title = "Claude"
    path = expand((credentials_path or "").strip() or DEFAULT_CLAUDE_CREDENTIALS)
    if not os.path.isfile(path):
        return fail(
            "claude",
            title,
            "No se encontraron credenciales de Claude Code. Inicia sesión ejecutando «claude».",
        )

    try:
        credentials = read_json_file(path)
    except Exception as exc:
        return fail("claude", title, f"No se pudieron leer las credenciales de Claude Code: {shorten(exc)}")

    oauth = credentials.get("claudeAiOauth") if isinstance(credentials, dict) else None
    if not isinstance(oauth, dict):
        return fail("claude", title, "Las credenciales de Claude Code no contienen una sesión OAuth válida.")

    token = oauth.get("accessToken")
    if not token:
        return fail("claude", title, "Las credenciales de Claude Code no contienen un token de acceso.")

    expires_at = to_int(oauth.get("expiresAt"))
    if expires_at and expires_at < now_ms() - 60000:
        return fail(
            "claude",
            title,
            "La sesión de Claude Code ha caducado. Ejecuta «claude» para renovarla.",
        )

    account = ""
    try:
        claude_config = read_json_file(expand(DEFAULT_CLAUDE_CONFIG))
        oauth_account = claude_config.get("oauthAccount") if isinstance(claude_config, dict) else None
        if isinstance(oauth_account, dict):
            account = str(oauth_account.get("emailAddress") or "")
    except Exception:
        pass

    raw_plan = str(oauth.get("subscriptionType") or "").strip()
    plan_names = {
        "pro": "Pro",
        "max": "Max",
        "team": "Team",
        "enterprise": "Enterprise",
        "free": "Free",
    }
    plan = plan_names.get(raw_plan.lower(), raw_plan)

    headers = {
        "Authorization": f"Bearer {token}",
        "anthropic-beta": "oauth-2025-04-20",
        "Accept": "application/json",
        "Content-Type": "application/json",
        "User-Agent": "claude-code/2.1.352",
    }
    request = urllib.request.Request(CLAUDE_USAGE_URL, headers=headers)

    try:
        with urllib.request.urlopen(request, timeout=FETCH_TIMEOUT) as response:
            body = response.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as exc:
        detail = ""
        try:
            error_body = json.loads(exc.read().decode("utf-8", "replace"))
            error_obj = error_body.get("error") if isinstance(error_body, dict) else None
            if isinstance(error_obj, dict):
                detail = str(error_obj.get("message") or "")
            elif isinstance(error_body, dict):
                detail = str(error_body.get("message") or "")
        except Exception:
            pass
        if exc.code in (401, 403):
            message = "La sesión de Claude Code ha caducado o no es válida. Ejecuta «claude» para renovarla."
        elif exc.code == 429:
            message = "Claude ha limitado temporalmente las consultas de uso. Se reintentará en la próxima actualización."
        else:
            message = f"Claude devolvió un error HTTP {exc.code}"
            if detail:
                message += f": {shorten(detail)}"
        return fail("claude", title, message, account=account, plan=plan)
    except Exception as exc:
        return fail(
            "claude",
            title,
            f"No se pudo consultar la cuota de Claude: {shorten(exc)}",
            account=account,
            plan=plan,
        )

    try:
        payload = json.loads(body)
    except Exception:
        return fail("claude", title, "Respuesta no válida de Claude.", account=account, plan=plan)

    if not isinstance(payload, dict):
        return fail("claude", title, "Respuesta no válida de Claude.", account=account, plan=plan)

    if payload.get("error"):
        error_obj = payload.get("error")
        if isinstance(error_obj, dict):
            detail = error_obj.get("message") or json.dumps(error_obj, ensure_ascii=False)
        else:
            detail = str(error_obj)
        return fail("claude", title, f"Claude devolvió un error: {shorten(detail)}", account=account, plan=plan)

    meters = []
    used_keys = set()

    for field, key, window in (
        ("five_hour", "five_hour", "5h"),
        ("seven_day", "seven_day", "weekly"),
    ):
        meter = claude_meter(payload, field, key, window)
        if meter:
            meters.append(meter)
            used_keys.add(key)

    for field, key, label, short_label in (
        ("seven_day_opus", "seven_day_opus", "Semanal (Opus)", "Opus"),
        ("seven_day_sonnet", "seven_day_sonnet", "Semanal (Sonnet)", "Sonnet"),
    ):
        meter = claude_meter(payload, field, key, "weekly", label, short_label)
        if meter:
            meters.append(meter)
            used_keys.add(key)

    extra = payload.get("extra_usage")
    if isinstance(extra, dict) and extra.get("is_enabled") and extra.get("utilization") is not None:
        percent = clamp_percent(extra.get("utilization"))
        meters.append(
            {
                "key": "extra_usage",
                "window": "other",
                "label": "Créditos extra",
                "shortLabel": "Extra",
                "percent": percent,
                "limited": bool(extra.get("spend_limit_reached")) or percent >= 100,
                "resetsAt": 0,
            }
        )
        used_keys.add("extra_usage")

    # Algunas cuentas/versiones traen la información en «limits»; se usa como
    # respaldo si faltan las ventanas principales y para límites adicionales.
    limits = payload.get("limits")
    if isinstance(limits, list):
        for index, limit in enumerate(limits):
            if not isinstance(limit, dict):
                continue
            kind = str(limit.get("kind") or "")
            percent_value = limit.get("percent_precise")
            if percent_value is None:
                percent_value = limit.get("percent")
            if percent_value is None:
                continue
            percent = clamp_percent(percent_value)
            if kind == "session":
                key, window, label, short_label = "five_hour", "5h", "", ""
            elif kind == "weekly_all":
                key, window, label, short_label = "seven_day", "weekly", "", ""
            elif kind.startswith("weekly_"):
                suffix = kind[len("weekly_") :].replace("_", " ").strip()
                key = f"limit_{kind}"
                window = "weekly"
                label = f"Semanal ({suffix.capitalize()})"
                short_label = suffix.capitalize()
            else:
                key = f"limit_{kind or index}"
                window = "other"
                label = kind.replace("_", " ").capitalize() or "Límite"
                short_label = label
            if key in used_keys:
                continue
            meter = {
                "key": key,
                "window": window,
                "percent": percent,
                "limited": percent >= 100,
                "resetsAt": parse_iso_ms(limit.get("resets_at")),
            }
            if label:
                meter["label"] = label
            if short_label:
                meter["shortLabel"] = short_label
            meters.append(meter)
            used_keys.add(key)

    if not meters:
        return fail(
            "claude",
            title,
            "Claude no devolvió datos de cuota para esta cuenta.",
            account=account,
            plan=plan,
        )

    result = base_result("claude", title)
    result["account"] = account
    result["plan"] = plan
    result["usageUrl"] = CLAUDE_WEB_USAGE_URL
    result["groups"] = [{"name": "", "meters": meters}]
    return result


# ---------------------------------------------------------------------------
# Antigravity (CLI «agy»)
# ---------------------------------------------------------------------------


def find_agy(bin_path: str):
    candidates = []
    if bin_path and bin_path.strip():
        candidates.append(expand(bin_path.strip()))
    else:
        which = shutil.which("agy")
        if which:
            candidates.append(which)
        candidates.extend(
            [
                expand("~/.local/bin/agy"),
                expand("~/.gemini/bin/agy"),
            ]
        )
    for candidate in candidates:
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return None


def antigravity_account() -> str:
    try:
        token = read_json_file(expand(AGY_TOKEN_PATH))
        if isinstance(token, dict):
            return str(token.get("id_token_email") or "")
    except Exception:
        pass
    return ""


def normalize_agy_window(window: str) -> str:
    value = str(window or "").strip().lower()
    if value in ("5h", "5-hour", "5_hour", "five_hour", "five-hour", "five_hour_limit", "short-term", "short_term"):
        return "5h"
    if value in ("weekly", "week", "7d", "long-term", "long_term"):
        return "weekly"
    if value in ("monthly", "month"):
        return "monthly"
    return "other"


def fetch_antigravity(bin_path: str) -> dict:
    title = "Antigravity"
    binary = find_agy(bin_path)
    if not binary:
        return fail(
            "antigravity",
            title,
            "No se encontró el ejecutable «agy» de Antigravity. Instálalo o indica su ruta en la configuración.",
        )

    try:
        proc = subprocess.run(
            [binary, "usage", "--json"],
            capture_output=True,
            text=True,
            timeout=FETCH_TIMEOUT,
        )
    except subprocess.TimeoutExpired:
        return fail("antigravity", title, "Tiempo de espera agotado al consultar la cuota de Antigravity.")
    except OSError as exc:
        return fail("antigravity", title, f"No se pudo ejecutar el CLI de Antigravity: {shorten(exc)}")

    stdout = (proc.stdout or "").strip()
    stderr = (proc.stderr or "").strip()
    if not stdout:
        detail = shorten(stderr)
        message = f"No se pudo consultar la cuota de Antigravity (código {proc.returncode})."
        if detail:
            message += f" {detail}"
        return fail("antigravity", title, message)

    try:
        payload = json.loads(stdout)
    except Exception:
        return fail("antigravity", title, f"Respuesta no válida de Antigravity: {shorten(stderr or stdout)}")

    if not isinstance(payload, dict):
        return fail("antigravity", title, "Respuesta no válida de Antigravity.")

    status = str(payload.get("status") or "").upper()
    if status and status not in ("SUCCESS", "OK"):
        detail = payload.get("error") or payload.get("response") or payload.get("message") or ""
        return fail("antigravity", title, f"Antigravity devolvió un error: {shorten(detail or status)}")

    command = payload.get("command") if isinstance(payload.get("command"), dict) else {}
    data = command.get("data") if isinstance(command.get("data"), dict) else {}
    raw_groups = data.get("groups")
    if not isinstance(raw_groups, list):
        return fail("antigravity", title, "Antigravity no devolvió datos de cuota.")

    groups = []
    for raw_group in raw_groups:
        if not isinstance(raw_group, dict):
            continue
        group_name = str(raw_group.get("name") or "")
        raw_buckets = raw_group.get("buckets")
        if not isinstance(raw_buckets, list):
            continue
        meters = []
        for bucket in raw_buckets:
            if not isinstance(bucket, dict):
                continue
            remaining = to_float(bucket.get("remaining_fraction"))
            if remaining is None:
                continue
            percent = clamp_percent((1.0 - remaining) * 100.0)
            window = normalize_agy_window(bucket.get("window") or "")
            meter = {
                "key": str(bucket.get("id") or bucket.get("name") or f"bucket-{len(meters)}"),
                "window": window,
                "percent": percent,
                "limited": remaining <= 0.0001 or percent >= 99.99,
                "resetsAt": parse_iso_ms(bucket.get("reset_time")),
            }
            if window == "other":
                meter["label"] = str(bucket.get("name") or bucket.get("description") or "Cuota")
            meters.append(meter)
        if meters:
            window_order = {"5h": 0, "weekly": 1, "monthly": 2, "other": 3}
            meters.sort(key=lambda item: window_order.get(item.get("window"), 9))
            groups.append({"name": group_name, "meters": meters})

    if not groups:
        return fail("antigravity", title, "Antigravity no devolvió datos de cuota.")

    result = base_result("antigravity", title)
    result["account"] = antigravity_account()
    result["groups"] = groups
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description="Consulta cuotas de IA y las normaliza en JSON.")
    subparsers = parser.add_subparsers(dest="provider", required=True)

    opencode_parser = subparsers.add_parser("opencode", help="Cuota de OpenCode Go")
    opencode_parser.add_argument("--bin", default="", help="Ejecutable de opencode")

    claude_parser = subparsers.add_parser("claude", help="Cuota de Claude Code")
    claude_parser.add_argument("--credentials", default="", help="Archivo .credentials.json de Claude Code")

    antigravity_parser = subparsers.add_parser("antigravity", help="Cuota de Antigravity")
    antigravity_parser.add_argument("--bin", default="", help="Ejecutable agy de Antigravity")

    args = parser.parse_args()

    titles = {"opencode": "OpenCode Go", "claude": "Claude", "antigravity": "Antigravity"}
    try:
        if args.provider == "opencode":
            result = fetch_opencode(args.bin)
        elif args.provider == "claude":
            result = fetch_claude(args.credentials)
        else:
            result = fetch_antigravity(args.bin)
    except Exception as exc:  # nunca dejar al widget sin JSON
        result = fail(args.provider, titles.get(args.provider, args.provider), f"Error interno: {shorten(exc)}")

    if result.get("ok") and quota_history is not None:
        try:
            quota_history.record_result(result)
        except Exception:
            pass

    json.dump(result, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
