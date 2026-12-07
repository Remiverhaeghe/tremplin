"""Tests de l'import des offres depuis les alertes e-mail"""

from datetime import datetime, timedelta

import imaplib
import pytest

import job.alert_emails as alert_emails
from job.alert_emails import (
    UNKNOWN_COMPANY,
    find_alert_offers,
    guess_company,
    import_alert_offers,
    is_alert_sender,
    normalize_job_url,
    run_due_alert_import,
)
from job.presentation import ALERT_SOURCE
from storage.database import initialize_database
from storage.job_offers import get_offers
from utils.mail_reader import parse_message

NOW = datetime(2026, 12, 7, 9, 0)
LINKEDIN_SENDER = "Alertes emploi <jobalerts-noreply@linkedin.com>"
INDEED_SENDER = "Indeed <alerts@indeed.com>"


def build_alert(pSender, pLinks):
    """Construit un message d'alerte fictif, au format de utils/mail_reader.py."""

    rMessage = {
        "message_id": "<a1>",
        "sender": pSender,
        "subject": "Nouvelles offres",
        "date": NOW,
        "text": "",
        "links": pLinks,
    }

    return rMessage


@pytest.fixture(name="database_file")
def fixture_database_file(tmp_path):
    """Crée une base vide."""

    rDatabaseFile = tmp_path / "scraper.db"
    initialize_database(rDatabaseFile)

    return rDatabaseFile


def test_sender_must_be_linkedin_or_indeed():
    """Vérifie que seuls les domaines LinkedIn et Indeed sont reconnus."""

    assert is_alert_sender(LINKEDIN_SENDER)
    assert is_alert_sender("Indeed <noreply@alert.indeed.com>")
    assert not is_alert_sender("Pirate <x@linkedin.com.exemple.fr>")
    assert not is_alert_sender("")
    assert not is_alert_sender(None)


@pytest.mark.parametrize(
    ("pUrl", "pExpected"),
    [
        (
            "https://www.linkedin.com/comm/jobs/view/3912345678?trackingId=abc&refId=z",
            "https://www.linkedin.com/jobs/view/3912345678",
        ),
        (
            "https://fr.linkedin.com/jobs/view/developpeur-java-at-acme-3912345678?x=1",
            "https://www.linkedin.com/jobs/view/3912345678",
        ),
        (
            "https://fr.indeed.com/rc/clk?jk=0123456789abcdef&fccid=9",
            "https://fr.indeed.com/viewjob?jk=0123456789abcdef",
        ),
        (
            "https://www.welcometothejungle.com/fr/companies/acme-test/jobs/dev-java_lille?q=1",
            "https://www.welcometothejungle.com/fr/companies/acme-test/jobs/dev-java_lille",
        ),
        (
            "https://candidat.francetravail.fr/offres/recherche/detail/123ABCD?x=1",
            "https://candidat.francetravail.fr/offres/recherche/detail/123ABCD",
        ),
        ("https://exemple.fr/offres/recherche/detail/123ABCD", None),
        ("https://fr.indeed.com/viewjob?jk=zz", None),
        ("https://www.linkedin.com/feed/", None),
        ("https://exemple.fr/jobs/view/3912345678", None),
        ("https://evil.com/?u=linkedin.com/jobs/view/3912345678", None),
        ("javascript:alert(1)", None),
        ("", None),
    ],
)
def test_job_url_is_normalized(pUrl, pExpected):
    """Vérifie l'adresse stable d'une offre, sans suivi, et le refus du reste."""

    assert normalize_job_url(pUrl) == pExpected


def test_offers_are_grouped_by_url_with_the_best_title():
    """Vérifie un titre par offre : le plus long, jamais un texte de bouton."""

    vUrl = "https://www.linkedin.com/comm/jobs/view/3912345678?t=1"
    vMessage = build_alert(
        LINKEDIN_SENDER,
        [
            (vUrl, ""),
            (vUrl, "Voir l'offre"),
            (vUrl, "Développeur Java Acme Test Lille"),
            ("https://www.linkedin.com/jobs/view/3912345678?t=2", "Dev Java"),
            ("https://www.linkedin.com/comm/jobs/view/1111111111", "Voir l'offre"),
            ("https://www.linkedin.com/help", "Centre d'aide à l'utilisateur"),
        ],
    )

    assert find_alert_offers([vMessage]) == {
        "https://www.linkedin.com/jobs/view/3912345678": (
            "Développeur Java Acme Test Lille",
            "",
        )
    }


def test_other_senders_are_ignored():
    """Vérifie qu'un message d'un autre expéditeur ne donne aucune offre."""

    vMessage = build_alert(
        "Pub <promo@exemple.fr>",
        [("https://www.linkedin.com/jobs/view/3912345678", "Développeur Java")],
    )

    assert find_alert_offers([vMessage]) == {}


def test_links_are_read_from_the_html_of_a_message():
    """Vérifie l'extraction des liens et de leur texte dans un message brut."""

    vRaw = (
        b"From: Indeed <alerts@indeed.com>\r\n"
        b"Subject: Nouvelles offres\r\n"
        b"Content-Type: text/html; charset=utf-8\r\n\r\n"
        b'<p><a href="https://fr.indeed.com/rc/clk?jk=0123456789abcdef">'
        b"Technicien support</a></p>"
    )

    assert parse_message(vRaw)["links"] == [
        ("https://fr.indeed.com/rc/clk?jk=0123456789abcdef", "Technicien support")
    ]


def test_import_adds_offers_once_then_skips_seen_urls(database_file):
    """Vérifie l'ajout avec l'entreprise à préciser, puis l'absence de doublon."""

    vMessage = build_alert(
        INDEED_SENDER,
        [("https://fr.indeed.com/rc/clk?jk=0123456789abcdef", "Technicien support")],
    )

    assert import_alert_offers(database_file, [vMessage], NOW) == 1
    assert import_alert_offers(database_file, [vMessage], NOW) == 0

    vOffers = get_offers(database_file)

    assert list(vOffers["source"]) == [ALERT_SOURCE]
    assert list(vOffers["company"]) == [UNKNOWN_COMPANY]
    assert list(vOffers["url"]) == ["https://fr.indeed.com/viewjob?jk=0123456789abcdef"]


def test_import_without_offer_adds_nothing(database_file):
    """Vérifie qu'un lot sans offre n'écrit rien."""

    assert import_alert_offers(database_file, [], NOW) == 0
    assert get_offers(database_file).empty


def test_due_import_is_spaced_and_needs_gmail(database_file, monkeypatch):
    """Vérifie : rien sans Gmail, une lecture toutes les trois heures, erreur IMAP tolérée."""

    monkeypatch.delenv("GMAIL_ADDRESS", raising=False)

    assert run_due_alert_import(database_file, NOW) is None

    monkeypatch.setenv("GMAIL_ADDRESS", "moi@exemple.fr")
    monkeypatch.setenv("GMAIL_APP_PASSWORD", "secret")
    vMessage = build_alert(
        LINKEDIN_SENDER,
        [("https://www.linkedin.com/jobs/view/3912345678", "Développeur Java")],
    )
    monkeypatch.setattr(
        alert_emails, "read_recent_messages", lambda pNow, pDays: [vMessage]
    )

    assert run_due_alert_import(database_file, NOW) == 1
    assert run_due_alert_import(database_file, NOW + timedelta(hours=1)) is None

    def fail(pNow, pDays):
        raise imaplib.IMAP4.error("refus")

    monkeypatch.setattr(alert_emails, "read_recent_messages", fail)

    assert run_due_alert_import(database_file, NOW + timedelta(hours=4)) is None


def test_company_is_read_from_the_url_when_it_is_there():
    """Vérifie l'entreprise lue dans les adresses Welcome to the Jungle et LinkedIn."""

    vJungle = "https://www.welcometothejungle.com/fr/companies/acme-test/jobs/dev-java"
    vLinkedin = "https://fr.linkedin.com/jobs/view/dev-java-at-acme-test-3912345678"

    assert guess_company(vJungle) == "Acme Test"
    assert guess_company(vLinkedin) == "Acme Test"
    assert guess_company("https://www.linkedin.com/jobs/view/3912345678") == ""
    assert guess_company("https://fr.indeed.com/viewjob?jk=0123456789abcdef") == ""


def test_import_uses_the_company_from_the_url(database_file):
    """Vérifie que l'entreprise connue remplace « Entreprise à préciser »."""

    vMessage = build_alert(
        "Welcome <jobs@welcometothejungle.com>",
        [
            (
                "https://www.welcometothejungle.com/fr/companies/acme-test/jobs/dev-java",
                "Développeur Java H/F",
            )
        ],
    )

    assert import_alert_offers(database_file, [vMessage], NOW) == 1
    assert list(get_offers(database_file)["company"]) == ["Acme Test"]
