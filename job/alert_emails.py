"""Offres tirées des alertes e-mail de LinkedIn et d'Indeed reçues sur Gmail.

Seuls les liens d'offres des messages d'alerte sont lus. L'entreprise n'y est
pas fiable : l'offre est ajoutée avec le titre du lien et l'adresse de l'offre,
à compléter depuis la fiche.
"""

import imaplib
import re
from datetime import datetime, timedelta
from email.utils import parseaddr
from urllib.parse import parse_qs, urlparse

from job.manual_offers import add_offers
from job.presentation import ALERT_SOURCE
from storage.settings_repository import load_json_setting, save_json_setting
from utils.logger import get_logger
from utils.mail_reader import read_recent_messages
from utils.mailer import get_missing_email_settings

logger = get_logger(__name__)

ALERT_DAYS = 3
ALERT_CHECK_HOURS = 3
LAST_ALERT_CHECK_KEY = "last_alert_check"
SEEN_ALERT_URLS_KEY = "seen_alert_urls"
MAX_SEEN_URLS = 3000

UNKNOWN_COMPANY = "Entreprise à préciser"
MAX_TITLE_LENGTH = 150
MIN_TITLE_LENGTH = 8

# Domaines d'expéditeur reconnus, comparés à la fin de l'adresse du message
ALERT_DOMAINS = (
    "linkedin.com",
    "indeed.com",
    "welcometothejungle.com",
    "francetravail.fr",
    "pole-emploi.fr",
)
LINKEDIN_JOB = re.compile(r"/(?:comm/)?jobs/view/(?:([\w-]*?)-)?(\d{6,})")
# Welcome to the Jungle : l'entreprise est dans le chemin, /companies/<entreprise>/jobs/<poste>
JUNGLE_JOB = re.compile(r"^/(?:[a-z]{2}/)?companies/([\w-]+)/jobs/([\w-]+)")
FRANCE_TRAVAIL_JOB = re.compile(r"/offres/recherche/detail/(\w{5,10})")
FRANCE_TRAVAIL_HOSTS = ("candidat.francetravail.fr", "candidat.pole-emploi.fr")

# Textes de bouton sans valeur de titre
GENERIC_ANCHORS = (
    "voir l'offre",
    "voir l’offre",
    "voir les offres",
    "view job",
    "view jobs",
    "postuler",
    "apply",
    "candidature simplifiée",
    "easy apply",
    "unsubscribe",
    "se désabonner",
)


def is_alert_sender(pSender):
    """Indique si l'expéditeur est LinkedIn ou Indeed."""

    vDomain = parseaddr(pSender or "")[1].rpartition("@")[2].lower()
    rIsAlert = any(
        vDomain == vAllowed or vDomain.endswith(f".{vAllowed}")
        for vAllowed in ALERT_DOMAINS
    )

    return rIsAlert


def normalize_job_url(pUrl):
    """Retourne l'adresse stable d'une offre LinkedIn ou Indeed, ou None sinon.

    Les paramètres de suivi sont retirés : une même offre garde une même adresse
    d'un message à l'autre.
    """

    rUrl = None
    vParts = urlparse(pUrl or "")
    vHost = (vParts.hostname or "").lower()

    if vParts.scheme in ("http", "https"):
        if vHost == "linkedin.com" or vHost.endswith(".linkedin.com"):
            vMatch = LINKEDIN_JOB.search(vParts.path)

            if vMatch:
                rUrl = f"https://www.linkedin.com/jobs/view/{vMatch.group(2)}"

        elif vHost == "indeed.com" or vHost.endswith(".indeed.com"):
            vKey = parse_qs(vParts.query).get("jk", [""])[0]

            if re.fullmatch(r"[0-9a-f]{8,32}", vKey):
                rUrl = f"https://{vHost}/viewjob?jk={vKey}"

        elif vHost == "welcometothejungle.com" or vHost.endswith(
            ".welcometothejungle.com"
        ):
            vMatch = JUNGLE_JOB.search(vParts.path)

            if vMatch:
                rUrl = (
                    "https://www.welcometothejungle.com/fr/companies/"
                    f"{vMatch.group(1)}/jobs/{vMatch.group(2)}"
                )

        elif vHost in FRANCE_TRAVAIL_HOSTS:
            vMatch = FRANCE_TRAVAIL_JOB.search(vParts.path)

            if vMatch:
                rUrl = f"https://{vHost}/offres/recherche/detail/{vMatch.group(1)}"

    return rUrl


def guess_company(pUrl):
    """Retourne l'entreprise lue dans l'adresse d'une offre, ou chaîne vide.

    Seuls Welcome to the Jungle (chemin /companies/<entreprise>/) et les
    adresses LinkedIn à ancre « …-at-<entreprise>-<n> » la donnent.
    """

    rCompany = ""
    vPath = urlparse(pUrl or "").path
    vJungle = JUNGLE_JOB.search(vPath)
    vLinkedin = LINKEDIN_JOB.search(vPath)

    if vJungle:
        rCompany = vJungle.group(1)

    elif vLinkedin and vLinkedin.group(1) and "-at-" in vLinkedin.group(1):
        rCompany = vLinkedin.group(1).rpartition("-at-")[2]

    rCompany = rCompany.replace("-", " ").strip().title()

    return rCompany


def is_usable_title(pText):
    """Indique si le texte d'un lien peut servir de titre d'offre."""

    vText = pText.strip().lower()
    rUsable = len(vText) >= MIN_TITLE_LENGTH and vText not in GENERIC_ANCHORS

    return rUsable


def find_alert_offers(pMessages):
    """Retourne les offres des messages d'alerte : {adresse: (titre, entreprise)}.

    Quand une adresse a plusieurs liens (image, bouton, titre), le texte le plus
    long qui sert de titre est gardé.
    """

    vTitles = {}
    vCompanies = {}

    for vMessage in pMessages:
        if not is_alert_sender(vMessage["sender"]):
            continue

        for vHref, vText in vMessage.get("links", []):
            vUrl = normalize_job_url(vHref)

            if vUrl is None:
                continue

            vTitle = " ".join(vText.split())[:MAX_TITLE_LENGTH]

            vCompanies[vUrl] = vCompanies.get(vUrl) or guess_company(vHref)

            if is_usable_title(vTitle) and len(vTitle) > len(vTitles.get(vUrl, "")):
                vTitles[vUrl] = vTitle

    # Une adresse sans titre exploitable n'est pas ajoutée.
    rOffers = {vUrl: (vTitle, vCompanies[vUrl]) for vUrl, vTitle in vTitles.items()}

    return rOffers


def import_alert_offers(pDatabaseFile, pMessages, pNow):
    """Ajoute les offres des alertes pas encore vues ; retourne le nombre ajouté."""

    vSeen = load_json_setting(pDatabaseFile, SEEN_ALERT_URLS_KEY, [], list)
    vOffers = {
        vUrl: vTitle
        for vUrl, vTitle in find_alert_offers(pMessages).items()
        if vUrl not in vSeen
    }

    if not vOffers:
        return 0

    vRows = [
        (
            vIndex,
            {
                "title": vTitle,
                "company": vCompany or UNKNOWN_COMPANY,
                "url": vUrl,
                "description": "Offre reçue par alerte e-mail : ouvrir le lien pour le détail.",
            },
        )
        for vIndex, (vUrl, (vTitle, vCompany)) in enumerate(vOffers.items(), start=1)
    ]
    vReport = add_offers(pDatabaseFile, vRows, ALERT_SOURCE, pNow)

    save_json_setting(
        pDatabaseFile,
        SEEN_ALERT_URLS_KEY,
        (vSeen + list(vOffers))[-MAX_SEEN_URLS:],
    )

    rAdded = vReport["added"]

    return rAdded


def run_due_alert_import(pDatabaseFile, pNow):
    """Lit les alertes e-mail si la dernière lecture date de plus de ALERT_CHECK_HOURS heures.

    Sans Gmail configuré, rien n'est lu. Retourne le nombre d'offres ajoutées,
    ou None sans lecture.
    """

    if get_missing_email_settings():
        return None

    vLast = load_json_setting(pDatabaseFile, LAST_ALERT_CHECK_KEY, None, str)

    if vLast and pNow - datetime.fromisoformat(vLast) < timedelta(
        hours=ALERT_CHECK_HOURS
    ):
        return None

    save_json_setting(
        pDatabaseFile, LAST_ALERT_CHECK_KEY, pNow.isoformat(timespec="seconds")
    )

    try:
        vMessages = read_recent_messages(pNow, ALERT_DAYS)

    except (OSError, imaplib.IMAP4.error) as vException:
        logger.warning("Lecture des alertes e-mail impossible : %s", vException)
        return None

    rAdded = import_alert_offers(pDatabaseFile, vMessages, pNow)

    return rAdded
