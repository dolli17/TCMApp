package de.tcmuckensturm.app.bildschirme.verwaltung

import de.tcmuckensturm.app.daten.Beitragsart
import de.tcmuckensturm.app.daten.Beitragszuordnung
import de.tcmuckensturm.app.daten.PfandHinweis
import de.tcmuckensturm.kern.AkteMitgliedschaft
import de.tcmuckensturm.kern.ForderungVerlaufEintrag
import de.tcmuckensturm.kern.SchluesselStand
import de.tcmuckensturm.kern.StaffelZeile
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Texte und kleine Regeln der Verwaltung Mitglieder (TCM-134). */
class MitgliederLogikTest {
    private val L = MitgliederLogik

    /** Ohne Preis fuer dieses Jahr ein Strich wie im Web, nicht "0,00 € im Jahr". */
    @Test
    fun jahrespreisOhnePreisIstEinStrich() {
        assertEquals("120,00\u00a0€ im Jahr", MitgliederLogik.jahrespreis(Beitragsart("a", preisCent = 12000)))
        assertEquals("—", MitgliederLogik.jahrespreis(Beitragsart("a", preisCent = null)))
    }

    @Test
    fun datumUndNaechsterErster() {
        assertEquals("20.12.2026", L.datum("2026-12-20"))
        assertEquals("20.12.2026", L.datum("2026-12-20T10:00:00Z"))
        assertEquals("", L.datum(null))
        assertEquals("01.01.2027", L.naechsterErster("2026-12-22"))
        assertEquals("seit 20.12.2026", L.seit("2026-12-20"))
    }

    @Test
    fun beendetErstNachDemLetztenTag() {
        assertFalse(L.beendet(AkteMitgliedschaft(ende = "2026-12-22"), "2026-12-22"))
        assertTrue(L.beendet(AkteMitgliedschaft(ende = "2026-12-21"), "2026-12-22"))
        assertFalse(L.beendet(AkteMitgliedschaft(), "2026-12-22"))
    }

    @Test
    fun hinweiseZuErledigen() {
        val zahlen = PfandHinweis("m", "p", "Clara", null, "zurueckzahlen", 5000, "2026-12-20")
        val fordern = PfandHinweis("m", "p", "Kai", null, "zurueckfordern", null, "2026-12-20", schluessel = true)
        val beides = zahlen.copy(schluessel = true)
        assertEquals("Pfand zurückzahlen · 50,00\u00a0€", L.hinweisZeile(zahlen))
        assertEquals("Schlüssel zurückfordern", L.hinweisZeile(fordern))
        assertEquals("Pfand zurückzahlen", L.hinweisTitel(zahlen))
        // Ist der Schluessel noch draussen, steht das zuerst (pfandHinweisText, Golden File).
        assertEquals("Schlüssel zurückfordern und Pfand zurückzahlen · 50,00\u00a0€", L.hinweisZeile(beides))
        assertEquals(
            "Pfand zurückzahlen: Bitte erst abhaken, wenn das erledigt ist.",
            L.abhakenText("Pfand zurückzahlen"),
        )
        // In "Zu erledigen" mit der Person davor (PfandAbhakenFrage im Web).
        assertEquals(
            "Clara Beispiel, Pfand zurückzahlen: Bitte erst abhaken, wenn das erledigt ist.",
            L.abhakenText("Pfand zurückzahlen", "Clara Beispiel"),
        )
    }

    @Test
    fun pfandSatzImBlattSchluesselAusgeben() {
        val neu = SchluesselStand("Kein Schlüssel ausgegeben", null, null, null, null, emptyList())
        val liegt = neu.copy(keinNeuesPfand = "Das Pfand liegt noch beim Verein und gilt weiter. Es entsteht keine neue Forderung.")
        val zuvor = neu.copy(keinNeuesPfand = "Die Pfandforderung von zuvor gilt weiter. Es entsteht keine neue.")
        assertEquals("Der Verein fordert 50,00\u00a0€ Schlüsselpfand, fällig heute.", L.pfandSatz(neu, 5000, false))
        assertEquals("Es entsteht keine Forderung.", L.pfandSatz(neu, 5000, true))
        assertEquals("Das Pfand liegt noch beim Verein und gilt weiter. Es entsteht keine neue Forderung.", L.pfandSatz(liegt, 5000, false))
        assertEquals("Zurzeit verlangt der Verein kein Pfand.", L.pfandSatz(neu, 0, false))
        assertTrue(L.pfandSchalter(neu, 5000))
        assertFalse(L.pfandSchalter(liegt, 5000))
        // Der Satz aus dem Kern steht genau so im Blatt, ohne Schalter.
        assertEquals("Die Pfandforderung von zuvor gilt weiter. Es entsteht keine neue.", L.pfandSatz(zuvor, 5000, false))
        assertFalse(L.pfandSchalter(zuvor, 5000))
        assertFalse(L.pfandSchalter(neu, 0))
    }

    @Test
    fun personStandAlsMarke() {
        assertNull(L.personStand("mitglied"))
        assertEquals("Eintritt folgt", L.personStand("kuenftig")?.first)
        assertEquals("ausgetreten", L.personStand("ausgetreten")?.first)
        assertEquals("ohne Mitgliedschaft", L.personStand("ohne_mitgliedschaft")?.first)
    }

    @Test
    fun aktuelleZuordnungUndBeitragText() {
        val diesJahr = Beitragszuordnung("1", jahr = 2026, gueltigAb = "2026-01-01", gueltigBis = "2026-12-31", preisCent = 12000, betragCent = 6000, anteilProzent = 50)
        val naechstes = Beitragszuordnung("2", jahr = 2027, gueltigAb = "2027-01-01", preisCent = 20000, betragCent = 10000, anteilProzent = 100)
        assertEquals("1", L.aktuelleZuordnung(listOf(diesJahr, naechstes), "2026-12-22")?.id)
        assertEquals("2", L.aktuelleZuordnung(listOf(diesJahr, naechstes), "2027-01-01")?.id)
        // Nur die heute gueltige, wie Web und iOS; sonst ein Satz.
        assertNull(L.aktuelleZuordnung(listOf(naechstes), "2026-12-22"))
        assertNull(L.aktuelleZuordnung(emptyList(), "2026-12-22"))
        assertEquals("Heute gilt keine Beitragsart", L.ohneZuordnung(listOf(naechstes)))
        assertEquals("Noch keine Beitragsart", L.ohneZuordnung(emptyList()))
        assertEquals("60,00\u00a0€ im Jahr 2026 (50 %)", L.beitragText(diesJahr))
        assertEquals("100,00\u00a0€ im Jahr 2027", L.beitragText(naechstes))
    }

    /** Ohne Preis fuer das Jahr kein "0,00 €": der Betrag faellt weg wie im Web (BeitragsartenKarte). */
    @Test
    fun beitragTextOhnePreis() {
        assertNull(L.beitragText(Beitragszuordnung("1", jahr = 2027, gueltigAb = "2027-01-01")))
        assertEquals("50 % im Eintrittsjahr", L.beitragText(Beitragszuordnung("1", jahr = 2026, gueltigAb = "2026-07-01", anteilProzent = 50)))
    }

    @Test
    fun gemeinschaftSatzJeNachSchalter() {
        assertEquals(
            "Der Beitrag wechselt für beide zum 01.01.2027. Wer noch keine Beitragsart hat, bekommt sie ab dem Beginn der Mitgliedschaft.",
            L.gemeinschaftSatz(korrektur = false, heute = "2026-12-22"),
        )
        assertEquals(
            "Die Beitragsart gilt für beide schon in diesem Jahr. Beide brauchen dafür schon eine Beitragsart. " +
                "Ein offener Beitrag wird neu berechnet. Ist er bezahlt, erlassen oder bei der Bank, bleibt er stehen, " +
                "und du gleichst den Unterschied von Hand aus.",
            L.gemeinschaftSatz(korrektur = true, heute = "2026-12-22"),
        )
    }

    @Test
    fun zuruecknehmenJeNachStand() {
        assertEquals("Erlass zurücknehmen", L.zuruecknehmenKnopf("erlassen"))
        assertEquals("Zahlung zurücknehmen", L.zuruecknehmenKnopf("bezahlt"))
        assertEquals("Erlass zurückgenommen.", L.zurueckgenommenMeldung("erlassen"))
        assertEquals("Zahlung zurückgenommen.", L.zurueckgenommenMeldung("bezahlt"))
        assertEquals("Danach ist die Forderung wieder offen.", L.zuruecknehmenSatz("beitrag"))
        assertEquals("Danach ist die Forderung wieder offen.", L.zuruecknehmenSatz(null))
        assertEquals(
            "Danach ist die Forderung wieder offen. Ist der Schlüssel schon zurück oder die Mitgliedschaft beendet, " +
                "wird sie storniert, außer das Pfand war schon ausgezahlt.",
            L.zuruecknehmenSatz("schluesselpfand"),
        )
    }

    @Test
    fun verlaufWieImWeb() {
        assertEquals(Triple("Angelegt", "01.02.2026", Ton.GRUEN), L.verlaufZeile(ForderungVerlaufEintrag("angelegt", "2026-02-01T09:00:00Z")))
        assertEquals(
            Triple("Lastschrift · Zurückgegeben", "Abbuchung 02.03.2026 · nicht mehr dabei", Ton.ROT),
            L.verlaufZeile(ForderungVerlaufEintrag("lastschrift", "2026-02-10", stand = "zurueckgegeben", einzugstag = "2026-03-02", gilt = false)),
        )
        assertEquals(
            Triple("Bezahlt", "Überweisung, 10.03.2026 · von Vera", Ton.GRUEN),
            L.verlaufZeile(ForderungVerlaufEintrag("zahlung", "2026-03-10", betragCent = 100, datum = "2026-03-10", weg = "ueberweisung", gebuchtVon = "Vera")),
        )
        assertEquals(
            Triple("Zahlung zurückgenommen", "Bar, 11.03.2026 · Doppelt", Ton.ROT),
            L.verlaufZeile(ForderungVerlaufEintrag("zahlung", "2026-03-11", betragCent = -100, datum = "2026-03-11", weg = "bar", notiz = "Doppelt")),
        )
        assertEquals(
            Triple("Erlass zurückgenommen", "12.03.2026", Ton.GRAU),
            L.verlaufZeile(ForderungVerlaufEintrag("zahlung", "2026-03-12", betragCent = -100, datum = "2026-03-12", weg = "erlass")),
        )
        assertEquals(
            Triple("Zurückgegeben", "06.03.2026 · Konto erloschen · Folge: Zur Klärung · Bankgebühr 3,00\u00a0€", Ton.ROT),
            L.verlaufZeile(ForderungVerlaufEintrag("rueckgabe", "2026-03-06", datum = "2026-03-06", grund = "Konto erloschen", folge = "melden", bankgebuehrCent = 300)),
        )
        assertEquals(Triple("Storniert", "07.03.2026 · Irrtum", Ton.GRAU), L.verlaufZeile(ForderungVerlaufEintrag("storniert", "2026-03-07", grund = "Irrtum")))
        // Zeitstempel zaehlen nach Berliner Tag: 23:10 UTC ist schon der naechste Tag.
        assertEquals(Triple("Angelegt", "11.03.2026", Ton.GRUEN), L.verlaufZeile(ForderungVerlaufEintrag("angelegt", "2026-03-10T23:10:00+00:00")))
        assertEquals(
            Triple("Storniert", "11.03.2026 · Irrtum", Ton.GRAU),
            L.verlaufZeile(ForderungVerlaufEintrag("storniert", "2026-03-10T23:10:00+00:00", grund = "Irrtum")),
        )
        assertEquals(
            Triple("Erlassen", "11.03.2026", Ton.GRAU),
            L.verlaufZeile(ForderungVerlaufEintrag("zahlung", "2026-03-10T23:10:00+00:00", betragCent = 100, weg = "erlass")),
        )
        // Ein reines Datum bleibt, wie es ist.
        assertEquals(
            Triple("Erlassen", "10.03.2026", Ton.GRAU),
            L.verlaufZeile(ForderungVerlaufEintrag("zahlung", "2026-03-10T23:10:00+00:00", betragCent = 100, datum = "2026-03-10", weg = "erlass")),
        )
    }

    @Test
    fun staffelHinUndZurueck() {
        val zeilen = listOf(StaffelZeile(7, 9, 50.0), StaffelZeile(10, 12, 25.0))
        val eingaben = L.staffelEingaben(zeilen)
        assertEquals(listOf(StaffelEingabe(7, 9, "50"), StaffelEingabe(10, 12, "25")), eingaben)
        assertEquals(zeilen, L.staffel(eingaben))
        assertNull(L.staffelPruefen(eingaben))
        // Keine Zahl faellt im Kern auf, nicht erst in der Datenbank.
        assertTrue(L.staffelPruefen(listOf(StaffelEingabe(7, 12, "halb"))) != null)
        // Nur ganze Prozent, wie beitragsstaffel_setzen sie nimmt.
        assertTrue(L.staffelPruefen(listOf(StaffelEingabe(7, 12, "25,5"))) != null)
        assertEquals(StaffelEingabe(1, 6, ""), L.neueZeile(listOf(StaffelEingabe(7, 9, "50"))))
        assertEquals(StaffelEingabe(7, 12, ""), L.neueZeile(emptyList()))
        assertNull(L.neueZeile(listOf(StaffelEingabe(1, 12, "50"))))
        assertEquals(StaffelEingabe(4, 6, ""), L.neueZeile(listOf(StaffelEingabe(7, 12, "50"), StaffelEingabe(1, 3, "75"))))
    }

    @Test
    fun fassungText() {
        val f = MitgliederAttrappe.FASSUNGEN.first()
        assertEquals("Fassung 2 · gültig ab 01.10.2026", L.fassungText(f))
        assertEquals("Fassung 2", L.fassungText(f.copy(gueltigAb = null)))
    }

    @Test
    fun markdownUeberschriftenAufzaehlungenAbsaetze() {
        val bloecke = L.markdown("## § 1 Name\n\nDer Verein heißt **TCM**.\nZweite Zeile.\n\n- Eins\n* Zwei\r\n\r\n\n")
        assertEquals(
            listOf(
                MdBlock.Ueberschrift(2, "§ 1 Name"),
                MdBlock.Absatz(listOf("Der Verein heißt **TCM**.", "Zweite Zeile.")),
                MdBlock.Liste(listOf("Eins", "Zwei")),
            ),
            bloecke,
        )
    }

    /** Zeilenweise wie MarkdownText im Web: Ueberschrift und Aufzaehlung auch ohne Leerzeile davor. */
    @Test
    fun markdownZeilenweise() {
        assertEquals(
            listOf(
                MdBlock.Ueberschrift(1, "Satzung"),
                MdBlock.Ueberschrift(2, "§ 1 Name"),
                MdBlock.Absatz(listOf("Der Verein heißt:")),
                MdBlock.Liste(listOf("TC Muckensturm", "kurz TCM")),
                MdBlock.Absatz(listOf("Danach ein Satz.")),
                MdBlock.Ueberschrift(3, "Absatz 2"),
                MdBlock.Absatz(listOf("Text")),
            ),
            L.markdown("# Satzung\n## § 1 Name\nDer Verein heißt:\n- TC Muckensturm\n- kurz TCM\nDanach ein Satz.\n### Absatz 2\nText"),
        )
        // Eine Leerzeile trennt zwei Listen.
        assertEquals(listOf(MdBlock.Liste(listOf("a")), MdBlock.Liste(listOf("b"))), L.markdown("- a\n\n- b"))
    }

    /** Auf der Leseseite steht der Titel schon oben: Die erste #-Ueberschrift faellt weg, wie im Web. */
    @Test
    fun markdownOhneTitel() {
        assertEquals(
            listOf(MdBlock.Ueberschrift(2, "§ 1 Name"), MdBlock.Absatz(listOf("Text"))),
            L.markdown("\n# Satzung\n## § 1 Name\nText", ohneTitel = true),
        )
        // Nur die allererste Zeile und nur eine einfache #-Ueberschrift.
        assertEquals(
            listOf(MdBlock.Absatz(listOf("Vorweg")), MdBlock.Ueberschrift(1, "Satzung")),
            L.markdown("Vorweg\n# Satzung", ohneTitel = true),
        )
        assertEquals(listOf(MdBlock.Ueberschrift(2, "§ 1")), L.markdown("## § 1", ohneTitel = true))
    }

    @Test
    fun fettImFliesstext() {
        assertEquals(listOf("Der " to false, "Verein" to true, " zahlt." to false), L.fett("Der **Verein** zahlt."))
        assertEquals(listOf("ohne" to false), L.fett("ohne"))
        assertEquals(listOf("**offen" to false), L.fett("**offen"))
    }
}
