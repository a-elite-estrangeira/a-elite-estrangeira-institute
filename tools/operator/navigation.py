from __future__ import annotations

import re


NAVIGATION_SENSITIVE_QUERY = {
    "access_token", "auth", "authorization", "code", "cookie",
    "key", "otp", "password", "passwd", "secret", "session",
    "sig", "signature", "token",
}
NAVIGATION_SLA_MS = {
    "career": 15000,
    "bhv_telegram": 10000,
    "mission_control": 5000,
    "dwb_monitoring": 10000,
    "whatsapp": 10000,
    "browser": 15000,
}


def sanitize_navigation_url(url):
    from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit
    text = str(url or "").strip()
    if not text:
        return None
    if "://" not in text:
        text = "https://" + text
    try:
        parts = urlsplit(text)
    except ValueError:
        return None
    if parts.scheme not in ("http", "https") or not parts.hostname:
        return None
    host = parts.hostname.lower()
    if parts.port:
        host = f"{host}:{parts.port}"
    query = []
    for key, value in parse_qsl(parts.query, keep_blank_values=True):
        lowered = key.lower()
        if lowered in NAVIGATION_SENSITIVE_QUERY or any(
                marker in lowered for marker in
                ("token", "password", "secret", "session", "cookie")):
            query.append((key, "[removed]"))
        else:
            query.append((key, value[:100]))
    path = re.sub(r"/[A-Za-z0-9_-]{32,}(?=/|$)", "/[id]",
                  parts.path or "/")
    return urlunsplit((parts.scheme, host, path,
                       urlencode(query), ""))


def classify_navigation_url(url, surface="browser"):
    from urllib.parse import parse_qsl, urlsplit
    clean = sanitize_navigation_url(url)
    if not clean:
        return None
    parts = urlsplit(clean)
    host = parts.hostname or ""
    path = parts.path or "/"
    lowered = f"{host}{path}".lower()
    query = dict(parse_qsl(parts.query, keep_blank_values=True))
    if surface == "career" or "/jobs" in lowered:
        category = "job_search"
    elif surface in ("bhv_telegram", "whatsapp") or any(
            marker in lowered for marker in
            ("/messages", "/messaging", "/chat")):
        category = "messaging"
    elif surface == "mission_control":
        category = "mission_control"
    elif surface == "dwb_monitoring":
        category = "monitoring"
    elif any(marker in lowered for marker in
             ("/login", "/checkpoint", "/verify", "/auth")):
        category = "auth_checkpoint"
    else:
        category = "web_surface"
    signals = []
    score = 0
    if parts.scheme != "https":
        signals.append("plain_http")
        score += 25
    if re.fullmatch(r"\d{1,3}(?:\.\d{1,3}){3}", host):
        signals.append("ip_host")
        score += 20
    if "xn--" in host:
        signals.append("punycode_host")
        score += 15
    if host.count(".") >= 4:
        signals.append("deep_subdomain")
        score += 10
    for marker in ("wallet", "seed", "password", "verify-account",
                   "download", "update-now"):
        if marker in lowered:
            signals.append(f"path:{marker}")
            score += 15
    removed = sum(1 for value in query.values()
                  if value == "[removed]")
    if removed:
        signals.append("sensitive_query_removed")
        score += 5
    if category == "auth_checkpoint":
        signals.append("auth_checkpoint")
        score += 20
    score = min(score, 100)
    level = ("critical" if score >= 70 else
             "high" if score >= 45 else
             "medium" if score >= 20 else "low")
    return {
        "url_sanitized": clean,
        "host": host,
        "path": path,
        "query_keys": sorted(query),
        "category": category,
        "risk_score": score,
        "risk_level": level,
        "signals": signals,
    }


def navigation_sla_ms(surface, url):
    return NAVIGATION_SLA_MS.get(surface, 10000)


def predict_navigation(events, current_url):
    current = sanitize_navigation_url(current_url)
    transitions = {}
    durations = []
    breaches = 0
    total = 0
    previous = None
    for event in events or []:
        if not isinstance(event, dict):
            continue
        url = sanitize_navigation_url(event.get("url_sanitized")
                                      or event.get("url"))
        if not url:
            continue
        if previous == current:
            item = transitions.setdefault(
                url, {"url": url, "count": 0, "durations": [],
                      "breaches": 0})
            item["count"] += 1
            duration = event.get("duration_ms")
            if isinstance(duration, (int, float)):
                item["durations"].append(duration)
                durations.append(duration)
            sla = event.get("sla_ms") or navigation_sla_ms(
                event.get("surface"), url)
            if isinstance(duration, (int, float)) and duration > sla:
                item["breaches"] += 1
                breaches += 1
            total += 1
        previous = url
    ranked = sorted(transitions.values(),
                    key=lambda item: (-item["count"], item["url"]))
    for item in ranked:
        values = sorted(item.pop("durations"))
        item["expected_duration_ms"] = (
            values[len(values) // 2] if values else None)
        item["sla_breach_rate"] = (
            (item["breaches"] + 1) / (item["count"] + 2))
    durations.sort()
    return {
        "current_url": current,
        "sample_size": total,
        "next": ranked[:5],
        "expected_duration_ms": (
            durations[len(durations) // 2] if durations else None),
        "sla_breach_rate": (breaches + 1) / (total + 2),
        "basis": "transition history" if total else "cold start",
    }
