"""Shared part of the seed scripts that build on seed-throwaway.py (loopback only; all data is synthetic)."""
import json, os, re, subprocess, sys, urllib.error, urllib.request


def start(flags=()):
    """Starts a seeded backend from this script's argv; returns (server url, session token, call)."""
    binary, workdir, port = sys.argv[1], sys.argv[2], sys.argv[3]
    base_seed = os.path.join(os.path.dirname(os.path.abspath(__file__)), "seed-throwaway.py")
    out = subprocess.run([sys.executable, base_seed, binary, workdir, port, *flags], capture_output=True, text=True, check=True).stdout
    token = re.search(r"TT_DEV_COOKIE=(\S+)", out).group(1)
    server = f"http://127.0.0.1:{port}"
    headers = {"Cookie": f"tt_session={token}", "Content-Type": "application/json"}

    def call(method, path, body=None):
        request = urllib.request.Request(server + "/api/v1" + path, method=method, headers=headers,
                                         data=json.dumps(body).encode() if body is not None else None)
        try:
            with urllib.request.urlopen(request) as response:
                data = response.read()
                return json.loads(data) if data else None
        except urllib.error.HTTPError as error:
            raise SystemExit(f"{method} {path} -> {error.code} {error.read()[:300]}")

    headers["X-CSRF-Token"] = call("GET", "/auth/session")["csrfToken"]
    return server, token, call
