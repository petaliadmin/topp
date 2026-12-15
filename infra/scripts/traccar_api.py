"""Petit client de l'API Traccar, sans dépendance (bibliothèque standard)."""

import http.cookiejar
import json
import os
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = os.environ.get("TRACCAR_URL", "http://localhost:8082").rstrip("/")


class Session:
    def __init__(self, token=None):
        self.token = token
        jar = http.cookiejar.CookieJar()
        self.opener = urllib.request.build_opener(
            urllib.request.HTTPCookieProcessor(jar)
        )

    def call(self, method, path, json_body=None, form=None):
        headers = {"Accept": "application/json"}
        data = None
        if json_body is not None:
            data = json.dumps(json_body).encode()
            headers["Content-Type"] = "application/json"
        elif form is not None:
            data = urllib.parse.urlencode(form).encode()
            headers["Content-Type"] = "application/x-www-form-urlencoded"
        if self.token:
            headers["Authorization"] = f"Bearer {self.token}"
        request = urllib.request.Request(
            BASE + path, data=data, headers=headers, method=method
        )
        with self.opener.open(request, timeout=20) as response:
            body = response.read().decode()
        if not body:
            return None
        try:
            return json.loads(body)
        except json.JSONDecodeError:
            return body

    def login(self, email, password):
        return self.call("POST", "/api/session", form={"email": email, "password": password})


def wait_until_up(seconds=180):
    """Attend que Traccar réponde (premier démarrage : création des tables)."""
    deadline = time.time() + seconds
    while time.time() < deadline:
        try:
            Session().call("GET", "/api/server")
            return
        except (urllib.error.URLError, ConnectionError, TimeoutError):
            time.sleep(3)
    raise SystemExit(f"Traccar ne répond pas sur {BASE}")
