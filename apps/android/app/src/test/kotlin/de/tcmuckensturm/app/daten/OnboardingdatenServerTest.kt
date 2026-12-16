package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.OnboardingSchrittKey
import de.tcmuckensturm.kern.Profil
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Der Onboarding-Assistent gegen nachgebaute Antworten: mein_onboarding lesen, je Schritt speichern, abschliessen. */
class OnboardingdatenServerTest : ServerTest() {
    private val daten by lazy { Onboardingdaten(client) }

    private val stammdaten = mapOf(
        "vorname" to " Max ", "nachname" to "Muster", "geburtsdatum" to "1985-05-03", "geschlecht" to "maennlich",
        "strasse" to "Am Platz 1", "plz" to "69469", "ort" to "Weinheim", "telefon" to "", "mobil" to "0170 1234567",
    )

    private fun onboarding() {
        server.rpc(
            "mein_onboarding",
            """
            {"person_id":"p1","abgeschlossen_am":null,"minderjaehrig":true,
             "schritte":[{"schluessel":"passwort","pflicht":true,"erledigt":true},
                         {"schluessel":"stammdaten","pflicht":true,"erledigt":true},
                         {"schluessel":"rechtliches","pflicht":true,"erledigt":false},
                         {"schluessel":"spaeter_neu","pflicht":true,"erledigt":false},
                         {"schluessel":"einwilligungen","pflicht":false,"erledigt":false}],
             "mandat_vorschau":{"moeglich":true,"glaeubiger_name":"TC Muckensturm","inhaber":"Erika Muster","volljaehrig":true},
             "mailbenachrichtigung":"alle"}
            """,
        )
        server.rpc("mein_profil", """{"id":"p1","vorname":"Max","nachname":"Muster","geburtsdatum":"2012-05-03"}""")
        server.rpc(
            "meine_zustimmungen",
            """[{"code":"satzung","titel":"Satzung","fassung":3,"offen":true},{"code":"datenschutz","titel":"Datenschutz","offen":false}]""",
        )
        server.rpc(
            "meine_merkmale",
            """
            [{"code":"foto","name":"Fotos","wertart":"ja_nein","einwilligung":true,"gesetzt_am":"2026-01-01","darf_ich":true},
             {"code":"trikot","name":"Trikot","wertart":"liste","einwilligung":false},
             {"code":"mailbenachrichtigung","wertart":"liste","optionen":[{"wert":"alle"},{"wert":"wichtige"},{"wert":"keine"}]}]
            """,
        )
    }

    @Test
    fun laden() = runBlocking {
        onboarding()
        val z = daten.laden()!!
        assertTrue(z.minderjaehrig)
        assertEquals("2012-05-03", z.profil.geburtsdatum)
        assertEquals(listOf("satzung", "datenschutz"), z.dokumente.map { it.code })
        assertFalse(z.dokumente[1].offen)
        assertTrue(z.mandat!!.moeglich)
        // Nur Einwilligungen ja/nein; gesetzt heisst: es gibt ein Datum.
        assertEquals(listOf(Einwilligung("foto", "Fotos", null, gesetzt = true, darfIch = true)), z.merkmale)
        assertEquals(listOf("alle", "wichtige", "keine"), z.mailOptionen.map { it.wert })
        assertEquals("alle", z.mail)
        // Unbekannte Schritte fallen weg; der naechste Pflichtschritt kommt aus der Datenbank.
        assertEquals(4, z.schritte.size)
        assertEquals(OnboardingSchrittKey.RECHTLICHES, z.naechsterPflichtschritt)
        assertTrue(z.erledigt(OnboardingSchrittKey.PASSWORT))
    }

    /**
     * TCM-111: Ein minderjaehriges Kind sieht sein eigenes Onboarding (ohne Kopf)
     * und darf es nicht selbst erledigen: der Assistent zeigt den Hinweis.
     * Die Einstellung minderjaehrige.erlaubt lesen die Apps nicht (keine
     * Tabelle direkt); sie gilt als leer, wie in private.darf_selbst ohne Eintrag.
     */
    @Test
    fun kindWartetAufElternteil() = runBlocking {
        onboarding()
        server.rpc("ich", """{"zugang":true,"onboarding_offen":true,"person":{"id":"p1","vorname":"Ida","nachname":"Elternteil"}}""")
        val z = daten.laden()!!
        assertTrue(z.wartetAufElternteil)
        // Keine Tabelle direkt (app-api.json, tabellen leer).
        assertTrue(server.anfragen.none { it.pfad.startsWith("/rest/v1/") && it.rpc == null })
    }

    private fun eva() = testIch(
        id = "eva", vorname = "Eva", nachname = "Elternteil", mitglied = false,
        weitere = listOf(de.tcmuckensturm.kern.IchPerson("p1", "Ida", "Elternteil", minderjaehrig = true, art = "vertretung")),
    )

    /**
     * Das Elternteil richtet das Konto des Kindes ein: Ida ist gewaehlt, mein_onboarding
     * geht mit ihrem Kopf und meldet ihr Onboarding. Angemeldet ist aber Eva - dann
     * der Assistent wie immer. Verglichen wird mit der angemeldeten Person aus ich(),
     * nicht mit der gewaehlten (die waere Ida, und Eva saehe faelschlich den Hinweis).
     */
    @Test
    fun elternteilFuerKindWartetNicht() = runBlocking {
        onboarding()
        val handeln = Handeln()
        handeln.ichSetzen(eva())
        handeln.waehlen("p1")
        assertEquals("p1", handeln.handelndePerson?.id)
        val z = Onboardingdaten(client, handeln).laden()!!
        assertEquals("p1", server.rpcAnfrage("mein_onboarding").kopf[de.tcmuckensturm.kern.IchLogik.HANDELN_KOPF])
        assertFalse(z.wartetAufElternteil)
    }

    /** Dasselbe mit fester Person (Handeln.fest), wie es ein Bildschirm je Kind nutzt. */
    @Test
    fun elternteilMitFesterPersonWartetNicht() = runBlocking {
        onboarding()
        val handeln = Handeln.fest(eva(), "p1")
        val z = Onboardingdaten(client, handeln).laden()!!
        assertEquals("p1", server.rpcAnfrage("mein_onboarding").kopf[de.tcmuckensturm.kern.IchLogik.HANDELN_KOPF])
        assertFalse(z.wartetAufElternteil)
    }

    /** Ohne Person (Thekengeraet) gibt es keinen Assistenten. */
    @Test
    fun ladenOhnePerson() = runBlocking {
        onboarding()
        server.rpc("mein_onboarding", "null")
        assertNull(daten.laden())
        server.rpc("mein_onboarding", "{}")
        assertNull(daten.laden())
    }

    @Test
    fun ladenFehler() = runBlocking {
        onboarding()
        server.rpc("mein_onboarding", Antwort.SITZUNG_ABGELAUFEN)
        assertEquals(ALLGEMEIN, meldung { daten.laden() })
        onboarding()
        server.rpc("meine_zustimmungen", VERBOTEN)
        assertEquals(KEIN_RECHT, meldung { daten.laden() })
        server.ohneNetz = true
        assertEquals(KEINE_VERBINDUNG, meldung { daten.laden() })
    }

    @Test
    fun stammdaten() = runBlocking {
        server.rpc("onboarding_stammdaten_speichern", Antwort.LEER)
        assertEquals(Ergebnis.erfolg("Deine Daten sind gespeichert."), daten.speichereStammdaten(stammdaten))
        // Getrimmt; leer wird null.
        assertEquals(
            """{"p_daten":{"vorname":"Max","nachname":"Muster","geburtsdatum":"1985-05-03","geschlecht":"maennlich",""" +
                """"strasse":"Am Platz 1","plz":"69469","ort":"Weinheim","telefon":null,"mobil":"0170 1234567"}}""",
            server.rpcAnfrage("onboarding_stammdaten_speichern").parameter,
        )
    }

    @Test
    fun stammdatenPrueftVorDemAbsenden() = runBlocking {
        assertEquals(
            Ergebnis.fehler("Bitte ein Datum angeben.", "geburtsdatum"),
            daten.speichereStammdaten(stammdaten + ("geburtsdatum" to "1985")),
        )
        assertEquals(
            Ergebnis.fehler("Bitte ein Geschlecht wählen.", "geschlecht"),
            daten.speichereStammdaten(stammdaten + ("geschlecht" to "male")),
        )
        assertTrue(server.anfragen.isEmpty())

        server.rpc("onboarding_stammdaten_speichern", Antwort.dbFehler("Pflichtangaben fehlen: Geschlecht."))
        assertEquals(Ergebnis.fehler("Pflichtangaben fehlen: Geschlecht."), daten.speichereStammdaten(stammdaten))
    }

    @Test
    fun dokumente() = runBlocking {
        server.rpc("rechtstexte_zustimmen", Antwort.LEER)
        assertEquals(Ergebnis.erfolg("Zustimmung gespeichert."), daten.akzeptiereDokumente(listOf("satzung", "datenschutz")))
        assertEquals("""{"p_codes":["satzung","datenschutz"]}""", server.rpcAnfrage("rechtstexte_zustimmen").parameter)
        // Nichts anzukreuzen: kein Aufruf, kein Satz.
        assertEquals(Ergebnis.erfolg(""), daten.akzeptiereDokumente(emptyList()))
        assertEquals(1, server.anfragen.size)
    }

    @Test
    fun notfallkontakt() = runBlocking {
        server.rpc("person_aendern", Antwort.LEER)
        assertEquals(Ergebnis.erfolg("Notfallkontakt gespeichert."), daten.speichereNotfallkontakt("Erika", "0170 1", " Mutter "))
        // Ohne Angaben geht der Aufruf trotzdem hinaus: nur die Datenbank weiss, ob er Pflicht ist.
        daten.speichereNotfallkontakt("", "", "")
        assertEquals(
            listOf(
                """{"p_aenderung":{"notfall_name":"Erika","notfall_telefon":"0170 1","notfall_beziehung":"Mutter"}}""",
                """{"p_aenderung":{"notfall_name":null,"notfall_telefon":null,"notfall_beziehung":null}}""",
            ),
            server.rpcs("person_aendern").map { it.parameter },
        )
        assertEquals(
            Ergebnis.fehler(Profil.NOTFALL_PAAR_TEXT, "notfall_name"),
            daten.speichereNotfallkontakt(" ", "0170 1", ""),
        )
        assertEquals(2, server.anfragen.size)

        server.rpc("person_aendern", Antwort.dbFehler("Bei Minderjährigen ist der Notfallkontakt Pflicht."))
        assertEquals(
            Ergebnis.fehler("Bei Minderjährigen ist der Notfallkontakt Pflicht."),
            daten.speichereNotfallkontakt("", "", ""),
        )
    }

    @Test
    fun mandat() = runBlocking {
        server.rpc("mandat_erteilen", Antwort.LEER)
        assertEquals(
            Ergebnis.erfolg("Das Mandat ist erteilt."),
            daten.erteileMandat("DE89 3704 0044 0532 0130 00", " Erika Muster ", bestaetigt = true),
        )
        assertEquals(
            """{"p_iban":"DE89370400440532013000","p_inhaber":"Erika Muster","p_zustimmung":true}""",
            server.rpcAnfrage("mandat_erteilen").parameter,
        )

        // Ohne ausdrueckliche Bestaetigung oder mit falscher IBAN geht nichts hinaus.
        assertEquals(
            Ergebnis.fehler("Bitte bestätige das Mandat ausdrücklich."),
            daten.erteileMandat("DE89370400440532013000", "", bestaetigt = false),
        )
        assertEquals(
            Ergebnis.fehler("Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen."),
            daten.erteileMandat("DE89370400440532013001", "", bestaetigt = true),
        )
        assertEquals(1, server.anfragen.size)
    }

    @Test
    fun abschliessen() = runBlocking {
        server.rpc("onboarding_abschliessen", Antwort.LEER)
        assertEquals(Abschluss(Ergebnis.erfolg("Dein Konto ist freigeschaltet.")), daten.schliesseAb())
        server.rpc("onboarding_abschliessen", Antwort.dbFehler("Es fehlen noch Angaben."))
        assertEquals(Abschluss(Ergebnis.fehler("Es fehlen noch Angaben.")), daten.schliesseAb())
        server.ohneNetz = true
        assertEquals(Abschluss(Ergebnis.fehler(KEINE_VERBINDUNG)), daten.schliesseAb())
    }

    @Test
    fun schreibfehlerOhneNetz() = runBlocking {
        server.ohneNetz = true
        assertEquals(Ergebnis.fehler(KEINE_VERBINDUNG), daten.speichereStammdaten(stammdaten))
        assertEquals(Ergebnis.fehler(KEINE_VERBINDUNG), daten.akzeptiereDokumente(listOf("satzung")))
        assertEquals(Ergebnis.fehler(KEINE_VERBINDUNG), daten.erteileMandat("DE89370400440532013000", "", true))
        assertEquals(Ergebnis.fehler(KEINE_VERBINDUNG), daten.speichereTennis("", ""))
    }
}
