"""Boîtier simulé : envoie une vraie trame H02 (SinoTrack) en TCP.

python simulate_device.py IDENTIFIANT [LAT LON]
Par défaut : place de l'Indépendance, Dakar. Hôte : DEVICE_HOST (localhost).
"""

import datetime
import os
import socket
import sys


def h02_frame(identifier, lat, lon, speed_knots=12.0, course=90):
    """Trame « V1 » : *HQ,ID,V1,hhmmss,A,ddmm.mmmm,N,dddmm.mmmm,W,vitesse,cap,jjmmaa,état#"""
    now = datetime.datetime.now(datetime.timezone.utc)

    def degrees_minutes(value, width):
        value = abs(value)
        degrees = int(value)
        minutes = (value - degrees) * 60
        return f"{degrees:0{width}d}{minutes:07.4f}"

    return (
        f"*HQ,{identifier},V1,{now:%H%M%S},A,"
        f"{degrees_minutes(lat, 2)},{'N' if lat >= 0 else 'S'},"
        f"{degrees_minutes(lon, 3)},{'E' if lon >= 0 else 'W'},"
        f"{speed_knots:.2f},{course},{now:%d%m%y},FFFFFBFF#"
    )


def send(identifier, lat=14.66813, lon=-17.43708):
    host = os.environ.get("DEVICE_HOST", "localhost")
    port = int(os.environ.get("H02_PORT", "5013"))
    frame = h02_frame(identifier, lat, lon)
    with socket.create_connection((host, port), timeout=10) as connection:
        connection.sendall(frame.encode())
    print(f"Envoyé à {host}:{port} : {frame}")
    return frame


if __name__ == "__main__":
    if len(sys.argv) not in (2, 4):
        sys.exit(__doc__)
    args = sys.argv[1:]
    send(args[0], *(float(a) for a in args[1:]))
