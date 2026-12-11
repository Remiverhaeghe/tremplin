"""Récepteur des journaux que le téléphone dépose sur le réseau de la maison

Il écoute un port, n'accepte que les machines du réseau privé, exige un jeton et range
chaque fichier dans <dossier>/<appli>/. Aucune dépendance au-delà de la bibliothèque standard.

    python -m tools.recevoir_diagnostic --dossier ~/diagnostics

Le jeton s'affiche au lancement (ou se donne avec --jeton ou TREMPLIN_JETON) ; l'adresse et
le port à saisir dans l'appli (À propos, Journal, « Régler le PC ») aussi.
"""

import argparse
import hmac
import ipaddress
import os
import re
import secrets
import socket
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

DEFAULT_PORT = 8765
MAX_SIZE = 25 * 1024 * 1024
MIN_TOKEN_LENGTH = 8
_UNSAFE_NAME = re.compile(r"[^A-Za-z0-9._-]")


def safe_name(pValue: str, pDefault: str) -> str:
    """Nom de fichier ou de dossier sans chemin ni caractère spécial"""

    # Ni point au début ni point final : Windows retire ceux de la fin des noms de dossier
    vClean = _UNSAFE_NAME.sub("_", pValue).strip(".")[:80]
    rName = vClean or pDefault

    return rName


def is_private_address(pAddress: str) -> bool:
    """Vrai pour une adresse du réseau privé ou de la machine elle-même"""

    try:
        vIp = ipaddress.ip_address(pAddress)
    except ValueError:
        return False

    return vIp.is_private or vIp.is_loopback


def make_handler(pFolder: Path, pToken: str):
    """Gestionnaire HTTP qui range les dépôts autorisés dans pFolder"""

    class Handler(BaseHTTPRequestHandler):
        """Un seul chemin, POST /depot, protégé par le jeton"""

        server_version = "RecepteurTremplin"

        def _reply(self, pCode: int, pText: str = "") -> None:
            vBody = pText.encode("utf-8")
            self.send_response(pCode)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Content-Length", str(len(vBody)))
            self.end_headers()
            self.wfile.write(vBody)

        def do_POST(self) -> None:  # noqa: N802 (nom imposé par http.server)
            """Vérifie réseau, jeton, chemin et taille, puis range le fichier"""

            if not is_private_address(self.client_address[0]):
                self._reply(403, "réseau non autorisé")
                return
            vGiven = self.headers.get("Authorization", "")
            if not hmac.compare_digest(vGiven.encode(), f"Bearer {pToken}".encode()):
                self._reply(401, "jeton refusé")
                return
            vUrl = urlparse(self.path)
            if vUrl.path != "/depot":
                self._reply(404, "chemin inconnu")
                return
            try:
                vSize = int(self.headers.get("Content-Length", "0"))
            except ValueError:
                vSize = -1
            if vSize <= 0 or vSize > MAX_SIZE:
                self._reply(413, "taille refusée")
                return
            vQuery = parse_qs(vUrl.query)
            vApp = safe_name(vQuery.get("appli", ["appli"])[0], "appli")
            vName = safe_name(vQuery.get("nom", ["rapport.txt"])[0], "rapport.txt")
            vTarget = pFolder / vApp
            vTarget.mkdir(parents=True, exist_ok=True)
            vTemp = vTarget / f".{vName}.tmp"
            vTemp.write_bytes(self.rfile.read(vSize))
            os.replace(vTemp, vTarget / vName)
            print(f"reçu : {vApp}/{vName} ({vSize} octets)", flush=True)
            self._reply(200, "ok")

        def log_message(self, *_args) -> None:
            """Le journal par défaut montrerait le chemin : on écrit nous-mêmes"""

    return Handler


def local_address() -> str:
    """Adresse de cette machine sur le réseau de la maison, sans rien envoyer"""

    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as vSocket:
        try:
            vSocket.connect(("10.255.255.255", 1))
            return vSocket.getsockname()[0]
        except OSError:
            return "127.0.0.1"


def main() -> int:
    """Lance le récepteur jusqu'à Ctrl+C"""

    vParser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    vParser.add_argument(
        "--dossier", default="diagnostics", help="où ranger les fichiers"
    )
    vParser.add_argument("--port", type=int, default=DEFAULT_PORT)
    vParser.add_argument("--jeton", default=os.environ.get("TREMPLIN_JETON"))
    vArgs = vParser.parse_args()
    vToken = vArgs.jeton or secrets.token_urlsafe(9)
    if len(vToken) < MIN_TOKEN_LENGTH:
        print("Le jeton doit faire au moins 8 caractères.", file=sys.stderr)
        return 2
    vFolder = Path(vArgs.dossier).expanduser().resolve()
    vFolder.mkdir(parents=True, exist_ok=True)
    vServer = ThreadingHTTPServer(
        ("0.0.0.0", vArgs.port),  # nosec B104 : le téléphone doit joindre le PC
        make_handler(vFolder, vToken),
    )
    print(f"Adresse : {local_address()}  Port : {vArgs.port}  Jeton : {vToken}")
    print(f"Fichiers rangés dans {vFolder}. Ctrl+C pour arrêter.", flush=True)
    try:
        vServer.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
