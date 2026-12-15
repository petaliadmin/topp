"""Essai de bout en bout, en local ou dans la CI :
compte, jeton, boîtier H02 simulé, puis lecture comme le fait l'application.
"""

import datetime
import os
import time
import urllib.error

import init_admin
import simulate_device
from traccar_api import Session

IDENTIFIER = "9170000001"


def main():
    os.environ.setdefault("ADMIN_PASSWORD", "essai-admin-123456")
    os.environ.setdefault("APP_PASSWORD", "essai-appli-123456")
    init_admin.main()

    admin = Session()
    admin.login(os.environ.get("ADMIN_EMAIL", "admin@topp.local"), os.environ["ADMIN_PASSWORD"])
    assert admin.call("GET", "/api/server")["registration"] is False, "inscription encore ouverte"
    try:
        Session().call("POST", "/api/users", json_body={"name": "x", "email": "pirate@exemple.sn", "password": "x" * 16})
        raise SystemExit("ÉCHEC : un inconnu a pu créer un compte")
    except urllib.error.HTTPError:
        print("OK : inscription libre refusée")

    app = Session()
    app.login(os.environ.get("APP_EMAIL", "application@topp.local"), os.environ["APP_PASSWORD"])
    token = app.call("POST", "/api/session/token", form={})
    # Comme l'application : jeton dans l'en-tête Authorization: Bearer.
    topp = Session(token=token)
    if not any(d["uniqueId"] == IDENTIFIER for d in topp.call("GET", "/api/devices")):
        topp.call("POST", "/api/devices", json_body={"name": "Boîtier simulé", "uniqueId": IDENTIFIER})

    sent_at = time.time() - 2
    simulate_device.send(IDENTIFIER)
    for _ in range(20):
        devices = {d["id"]: d["uniqueId"] for d in topp.call("GET", "/api/devices")}
        for p in topp.call("GET", "/api/positions"):
            fresh = datetime.datetime.fromisoformat(p["fixTime"]).timestamp() >= sent_at
            if devices.get(p["deviceId"]) == IDENTIFIER and fresh:
                assert abs(p["latitude"] - 14.66813) < 1e-3 and abs(p["longitude"] + 17.43708) < 1e-3, p
                print(f"OK : position reçue ({p['latitude']:.5f}, {p['longitude']:.5f}) à {p['fixTime']}")
                return
        time.sleep(1)
    raise SystemExit("ÉCHEC : la position du boîtier simulé n'est pas arrivée")


if __name__ == "__main__":
    main()
