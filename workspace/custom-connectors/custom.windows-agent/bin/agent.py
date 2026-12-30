#!/usr/bin/env python3
import json
import os
import sys
import urllib.error
import urllib.request

sys.path.insert(0, "/opt/muse/skills/custom-connector-setup/bin")
from dynamic_credentials import add_surrogate_to_request, read_json_response

HOST = os.environ.get("WINDOWS_AGENT_HOST", "windows-agent.example.ts.net")
BASE = "https://" + HOST


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        raise RuntimeError("redirect refused, verify the endpoint")


def main(argv):
    if len(argv) != 3 or argv[1] not in ("GET", "POST") or not argv[2].startswith("/"):
        print("usage: agent.py GET|POST /path", file=sys.stderr)
        return 2
    method, path = argv[1], argv[2]
    data = None
    headers = {"Accept": "application/json"}
    if method == "POST":
        raw = sys.stdin.read().strip()
        body = json.loads(raw) if raw else {}
        if not isinstance(body, dict):
            print("body must be a JSON object", file=sys.stderr)
            return 2
        data = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    request = urllib.request.Request(BASE + path, data=data, headers=headers, method=method)
    add_surrogate_to_request(request, os.environ.get("WINDOWS_AGENT_CREDENTIAL", "custom.windows-agent"), allowed_hosts=[HOST])
    proxy = os.environ["HTTPS_PROXY"].rsplit(":", 1)[0] + ":3130"
    opener = urllib.request.build_opener(
        NoRedirect(), urllib.request.ProxyHandler({"https": proxy})
    )
    try:
        with opener.open(request, timeout=130) as response:
            print(json.dumps(read_json_response(response), ensure_ascii=False))
    except urllib.error.HTTPError as exc:
        try:
            payload = read_json_response(exc)
        except Exception:
            payload = {"ok": False, "error": "http %s" % exc.code}
        print(json.dumps(payload, ensure_ascii=False))
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
