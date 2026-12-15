"""Premier réglage du serveur, à lancer avant d'ouvrir le HTTPS au public.

- crée le compte administrateur (le premier compte créé devient admin) ;
- ferme l'inscription libre ;
- crée un compte « application » sans droits d'admin, et son jeton,
  à coller dans Topp › Réglages › Serveur Traccar.

docker compose run --rm tools python /scripts/init_admin.py
Les mots de passe sont demandés ou lus dans ADMIN_PASSWORD / APP_PASSWORD.
"""

import datetime
import getpass
import os
import sys
import urllib.error

from traccar_api import Session, wait_until_up


def ask(name, prompt):
    value = os.environ.get(name)
    if value:
        return value
    value = getpass.getpass(prompt)
    if len(value) < 12:
        sys.exit("Mot de passe trop court : 12 caractères au moins.")
    return value


def main():
    admin_email = os.environ.get("ADMIN_EMAIL", "admin@topp.local")
    app_email = os.environ.get("APP_EMAIL", "application@topp.local")
    token_days = int(os.environ.get("TOKEN_DAYS", "365"))
    wait_until_up()

    server = Session().call("GET", "/api/server")
    admin_password = ask("ADMIN_PASSWORD", "Mot de passe administrateur : ")
    try:
        Session().call(
            "POST",
            "/api/users",
            json_body={"name": "Administrateur", "email": admin_email, "password": admin_password},
        )
        print(f"Administrateur créé : {admin_email}")
    except urllib.error.HTTPError as error:
        # Déjà fait : l'inscription est fermée ou le compte existe.
        print(f"Administrateur non créé ({error.code}), on se connecte.")

    admin = Session()
    admin.login(admin_email, admin_password)

    server = admin.call("GET", "/api/server")
    if server.get("registration"):
        server["registration"] = False
        admin.call("PUT", "/api/server", json_body=server)
    print("Inscription libre fermée.")

    app_password = ask("APP_PASSWORD", "Mot de passe du compte application : ")
    users = admin.call("GET", "/api/users")
    account = next((u for u in users if u["email"] == app_email), None)
    if account is None:
        account = admin.call(
            "POST",
            "/api/users",
            json_body={"name": "Application Topp", "email": app_email, "password": app_password},
        )
        print(f"Compte application créé : {app_email}")
    # Traccar crée les comptes avec 0 appareil permis : l'application doit
    # pouvoir déclarer ses traceurs, mais pas créer d'autres comptes.
    if account.get("deviceLimit") != -1 or account.get("userLimit"):
        account.update(deviceLimit=-1, userLimit=0)
        admin.call("PUT", f"/api/users/{account['id']}", json_body=account)

    app = Session()
    app.login(app_email, app_password)
    expiration = (
        datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=token_days)
    ).strftime("%Y-%m-%dT%H:%M:%SZ")
    token = app.call("POST", "/api/session/token", form={"expiration": expiration})
    print(f"\nJeton de l'application (valable {token_days} jours) :\n{token}\n")
    print("À coller dans Topp › Réglages › Serveur Traccar. Ne le mettez dans aucun fichier du dépôt.")


if __name__ == "__main__":
    main()
