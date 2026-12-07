"""Tests du récepteur de journaux du téléphone"""

import threading
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

import pytest

from tools.recevoir_diagnostic import is_private_address, make_handler, safe_name

TOKEN = "jeton-de-test"


@pytest.fixture(name="receiver")
def fixture_receiver(tmp_path):
    """Récepteur sur un port libre de la machine, avec son dossier"""

    vServer = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(tmp_path, TOKEN))
    vThread = threading.Thread(target=vServer.serve_forever, daemon=True)
    vThread.start()
    yield f"http://127.0.0.1:{vServer.server_address[1]}", tmp_path
    vServer.shutdown()
    vServer.server_close()


def post(pBase, pQuery, pBody=b"journal", pToken=TOKEN, pPath="/depot"):
    """Dépose un texte ; renvoie le code HTTP"""

    vRequest = urllib.request.Request(
        f"{pBase}{pPath}?{pQuery}",
        data=pBody,
        method="POST",
        headers={"Authorization": f"Bearer {pToken}"},
    )
    try:
        with urllib.request.urlopen(vRequest, timeout=5) as vResponse:
            return vResponse.status
    except urllib.error.HTTPError as vError:
        return vError.code


def test_deposit_is_stored_under_the_app_folder(receiver):
    """Un dépôt valide est rangé dans <dossier>/<appli>/<nom>"""

    vBase, vFolder = receiver

    assert post(vBase, "appli=tremplin&nom=journal.txt", "été".encode()) == 200
    assert (vFolder / "tremplin" / "journal.txt").read_text(encoding="utf-8") == "été"
    assert not list(vFolder.rglob(".*.tmp"))


def test_wrong_token_is_refused_and_nothing_is_written(receiver):
    """Un mauvais jeton donne 401 et ne laisse aucun fichier"""

    vBase, vFolder = receiver

    assert post(vBase, "appli=tremplin&nom=a.txt", pToken="autre-jeton-x") == 401
    assert not list(vFolder.rglob("*.txt"))


def test_unknown_path_and_empty_body_are_refused(receiver):
    """Seul /depot existe, et un dépôt vide est refusé"""

    vBase, _ = receiver

    assert post(vBase, "nom=a.txt", pPath="/autre") == 404
    assert post(vBase, "nom=a.txt", pBody=b"") == 413


def test_path_traversal_stays_inside_the_folder(receiver):
    """Un nom avec des .. ou des / ne sort pas du dossier"""

    vBase, vFolder = receiver

    assert post(vBase, "appli=..%2F..&nom=..%2F..%2Fpirate.txt") == 200
    vFiles = [vPath for vPath in vFolder.rglob("*") if vPath.is_file()]
    assert len(vFiles) == 1
    assert vFolder in vFiles[0].parents
    assert ".." not in vFiles[0].relative_to(vFolder).parts


def test_private_addresses_only():
    """Réseau privé et machine locale seulement"""

    assert is_private_address("192.168.1.20")
    assert is_private_address("10.0.0.4")
    assert is_private_address("127.0.0.1")
    assert not is_private_address("8.8.8.8")
    assert not is_private_address("pas une adresse")


def test_safe_name_never_returns_a_hidden_or_empty_name():
    """Le nom est nettoyé, jamais caché ni vide"""

    assert safe_name("../.secret", "x") == "_.secret"
    assert safe_name("...", "defaut") == "defaut"
    assert safe_name("a b/é.txt", "x") == "a_b__.txt"
