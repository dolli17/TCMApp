package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.KontoLoeschen
import de.tcmuckensturm.kern.Kuendigung
import de.tcmuckensturm.kern.Profil
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Der Konto-Tab gegen nachgebaute Antworten: Lesen, Speichern und was vor dem Absenden abgefangen wird. */
class KontodatenServerTest : ServerTest() {
    private val daten by lazy { Kontodaten(client) }

    private val alt = mapOf(
        "vorname" to "Max", "nachname" to "Muster", "titel" to "", "telefon" to "06201 1234",
        "mobil" to "", "strasse" to "Am Platz 1", "plz" to "69469", "ort" to "Weinheim",
    )

    @Test
    fun profilMandatForderungen() = runBlocking {
        server.rpc(
            "mein_profil",
            """{"id":"p1","vorname":"Max","nachname":"Muster","titel":null,"telefon":"06201 1234","plz":"69469",
                "notfall_name":"Erika","mitglied":true,"spaeter_dazu":"x"}""",
        )
        server.rpc(
            "meine_forderungen",
            """[{"id":"f1","person_id":"p1","person":"Max","art":"beitrag","bezeichnung":"Jahresbeitrag","zeitraum":"2026",
                 "betrag_cent":18000,"faellig_ab":"2026-03-01","stand":"offen"},{"id":"f2"}]""",
        )
        server.rpc(
            "mein_mandat",
            """{"mandat":{"id":"md1","referenz":"TCM-0017","erteilt_am":"2024-01-15","stand":"aktiv"},"braucht_mandat":true}""",
        )

        val profil = daten.profil()
        assertEquals("Max", profil.vorname)
        assertEquals("Erika", profil.notfallName)
        assertNull(profil.titel)
        assertEquals(true, profil.mitglied)

        val forderungen = daten.forderungen()
        assertEquals(18000, forderungen[0].betragCent)
        assertEquals("offen", forderungen[0].stand)
        // Eine kaputte Zeile wird gelesen, ohne zu werfen.
        assertEquals(0, forderungen[1].betragCent)
        assertEquals("TCM-0017", daten.mandat().mandat?.referenz)

        // Ohne Antwort stehen leere Werte da; nichts wirft.
        server.rpc("mein_profil", "null")
        server.rpc("meine_forderungen", "{}")
        assertEquals("", daten.profil().vorname)
        assertEquals(emptyList<Any>(), daten.forderungen())
    }

    /** "Kein Mandat" erlaubt, noch eins zu erteilen: Das sagt nur die Datenbank, keine Seite von davor. */
    @Test
    fun keinMandatSagtNurDieDatenbank() = runBlocking {
        server.rpc("mein_mandat", """{"mandat":null,"braucht_mandat":true,"laufende_lastschriften":[]}""")
        assertNull(daten.mandat().mandat)
        server.rpc("mandat_vorschau", """{"moeglich":false,"glaeubiger_name":null,"glaeubiger_id":null,"mandatstext":null}""")
        assertNull(daten.mandatVorschau().mandatstext)
        for (keine in Antwort.KEINE_KENNUNG + Antwort(200, """{"mandat":[]}""")) {
            server.rpc("mein_mandat", keine)
            assertEquals(keine.text, ALLGEMEIN, meldung { daten.mandat() })
            server.rpc("mandat_vorschau", keine)
            assertEquals(keine.text, ALLGEMEIN, meldung { daten.mandatVorschau() })
        }
    }

    @Test
    fun merkmale() = runBlocking {
        server.rpc(
            "meine_merkmale",
            """
            [{"code":"trikot","name":"Trikotgröße","wertart":"liste","mehrfach":false,
              "optionen":[{"wert":"m","bezeichnung":"M"},{"wert":"l"}],"option_wert":"m","option_bezeichnung":"M",
              "selbst_aenderbar":true,"darf_ich":true},
             {"code":"foto","name":"Fotos","wertart":"ja_nein","textwert":null}]
            """,
        )
        val merkmale = daten.merkmale()
        assertEquals(listOf("trikot", "foto"), merkmale.map { it.code })
        assertEquals(listOf("m", "l"), merkmale[0].optionen?.map { it.wert })
        assertNull(merkmale[0].optionen?.get(1)?.bezeichnung)
        // Die Person bestimmt der Kopf, nicht ein Parameter.
        assertEquals("{}", server.rpcAnfrage("meine_merkmale").parameter)
    }

    /** Nur was sich geaendert hat, geht hinaus - getrimmt; ein leerer Text wird null. */
    @Test
    fun speichereProfilSchicktNurGeaendertes() = runBlocking {
        server.rpc("person_aendern", Antwort.LEER)
        val neu = alt + mapOf("mobil" to " 0170 1234567 ", "telefon" to "")
        assertEquals(Ergebnis.erfolg("Gespeichert."), daten.speichereProfil(neu, alt))
        assertEquals(
            """{"p_aenderung":{"telefon":null,"mobil":"0170 1234567"}}""",
            server.rpcAnfrage("person_aendern").parameter,
        )
    }

    @Test
    fun speichereProfilPrueftVorDemAbsenden() = runBlocking {
        assertEquals(Ergebnis.fehler("Nichts geändert."), daten.speichereProfil(alt, alt))
        assertEquals(
            Ergebnis.fehler("Der Vorname fehlt oder ist zu lang.", "vorname"),
            daten.speichereProfil(alt + ("vorname" to " "), alt),
        )
        assertEquals(
            Ergebnis.fehler(Profil.NOTFALL_PAAR_TEXT, "notfall_telefon"),
            daten.speichereProfil(alt + ("notfall_name" to "Erika"), alt),
        )
        assertTrue(server.anfragen.isEmpty())
    }

    @Test
    fun speichereProfilMeldetDenFehlerDerDatenbank() = runBlocking {
        val neu = alt + ("ort" to "Hemsbach")
        server.rpc("person_aendern", Antwort.dbFehler("Du bist nicht angemeldet."))
        assertEquals(Ergebnis.fehler("Du bist nicht angemeldet."), daten.speichereProfil(neu, alt))
        server.rpc("person_aendern", Antwort.SITZUNG_ABGELAUFEN)
        assertEquals(Ergebnis.fehler(ALLGEMEIN), daten.speichereProfil(neu, alt))
        server.ohneNetz = true
        assertEquals(Ergebnis.fehler(KEINE_VERBINDUNG, ohneAntwort = true), daten.speichereProfil(neu, alt))
    }

    /** LK und nuLiga-ID gehen immer beide mit; leer wird null. */
    @Test
    fun tennis() = runBlocking {
        server.rpc("person_aendern", Antwort.LEER)
        assertEquals(Ergebnis.erfolg("Gespeichert."), daten.speichereTennis(" 11,5 ", ""))
        assertEquals(
            """{"p_aenderung":{"lk":"LK11,5","nuliga_id":null}}""",
            server.rpcAnfrage("person_aendern").parameter,
        )
        assertEquals(Ergebnis.fehler(Profil.NULIGA_ID_FEHLER, "lk"), daten.speichereTennis("", "x".repeat(41)))
        assertEquals(1, server.anfragen.size)
    }

    @Test
    fun merkmalSetzenUndEntfernen() = runBlocking {
        server.rpc("merkmal_setzen", Antwort.LEER)
        server.rpc("merkmal_entfernen", Antwort.LEER)

        assertEquals(Ergebnis.erfolg("Gespeichert."), daten.setzeMerkmal("trikot", option = "l"))
        assertEquals(Ergebnis.erfolg("Gespeichert."), daten.setzeMerkmal("hinweis", text = "Linkshänder"))
        assertEquals(Ergebnis.erfolg("Entfernt."), daten.entferneMerkmal("trikot", option = "l"))
        assertEquals(Ergebnis.erfolg("Entfernt."), daten.entferneMerkmal("foto"))
        // Optionale Parameter fehlen, statt null zu sein.
        assertEquals(
            listOf("""{"p_code":"trikot","p_option":"l"}""", """{"p_code":"hinweis","p_textwert":"Linkshänder"}"""),
            server.rpcs("merkmal_setzen").map { it.parameter },
        )
        assertEquals(
            listOf("""{"p_code":"trikot","p_option":"l"}""", """{"p_code":"foto"}"""),
            server.rpcs("merkmal_entfernen").map { it.parameter },
        )

        server.rpc("merkmal_setzen", VERBOTEN)
        assertEquals(Ergebnis.fehler(KEIN_RECHT), daten.setzeMerkmal("trikot", option = "l"))
    }

    /** Nur die Datenbank bestaetigt: mandat_erteilen gibt immer eine Kennung zurueck, eine leere Antwort ist keine. */
    @Test
    fun mandatBrauchtDieKennung() = runBlocking {
        suspend fun erteile(d: Kontodaten) = d.erteileMandat("DE89370400440532013000", "Max Muster", bestaetigt = true)
        val onboarding = Kontodaten(client, geprueft = false)
        val erteilt = Ergebnis.erfolg("Das Mandat ist erteilt.")
        server.rpc("mandat_erteilen", "\"$KENNUNG\"")
        assertEquals(erteilt, erteile(daten))
        for (keine in Antwort.KEINE_KENNUNG) {
            server.rpc("mandat_erteilen", keine)
            assertTrue(keine.text, erteile(daten).let { !it.ok && it.ohneAntwort })
            assertEquals("das Onboarding bleibt, wie es war", erteilt, erteile(onboarding))
        }
        // Wo die RPC nichts zurueckgibt, ist nichts die richtige Antwort, und nur das.
        for (nichts in listOf(Antwort.LEER, Antwort(200, ""), Antwort(200, "null"))) {
            server.rpc("person_aendern", nichts)
            assertEquals(Ergebnis.erfolg("Gespeichert."), daten.speichereTennis("", ""))
        }
        for (etwas in Antwort.KEINE_KENNUNG.filter { it.text !in listOf("", "null") }) {
            server.rpc("person_aendern", etwas)
            assertTrue(etwas.text, daten.speichereTennis("", "").let { !it.ok && it.ohneAntwort })
        }
    }

    @Test
    fun kuendigen() = runBlocking {
        server.rpc("kuendigen", Antwort.LEER)
        server.rpc("kuendigung_zuruecknehmen", Antwort.LEER)
        assertEquals(Ergebnis.erfolg(Kuendigung.EINGEREICHT), daten.kuendigen("  Ich ziehe um.  "))
        assertEquals(Ergebnis.erfolg(Kuendigung.EINGEREICHT), daten.kuendigen(" "))
        // Ohne Grund fehlt der Parameter.
        assertEquals(
            listOf("""{"p_grund":"Ich ziehe um."}""", "{}"),
            server.rpcs("kuendigen").map { it.parameter },
        )
        assertEquals(Ergebnis.fehler(Kuendigung.GRUND_ZU_LANG, "grund"), daten.kuendigen("x".repeat(501)))
        assertEquals(2, server.rpcs("kuendigen").size)

        assertEquals(Ergebnis.erfolg(Kuendigung.ZURUECKGENOMMEN), daten.kuendigungZuruecknehmen())
        server.rpc("kuendigen", Antwort.dbFehler("Die Kündigung liegt schon vor."))
        assertEquals(Ergebnis.fehler("Die Kündigung liegt schon vor."), daten.kuendigen(null))
    }

    @Test
    fun kontoLoeschen() = runBlocking {
        server.rpc("konto_loeschen_pruefen", """["Deine Mitgliedschaft läuft noch."]""")
        assertEquals(listOf("Deine Mitgliedschaft läuft noch."), daten.loeschHindernisse())

        server.rpc("konto_loeschen", Antwort.LEER)
        assertEquals(Ergebnis.erfolg(KontoLoeschen.GELOESCHT), daten.kontoLoeschen(" Muster ", "Muster"))
        assertEquals("""{"p_bestaetigung":"Muster"}""", server.rpcAnfrage("konto_loeschen").parameter)
        // Falscher Nachname: gar nicht erst abschicken.
        assertEquals(false, daten.kontoLoeschen("Mustermann", "Muster").ok)
        assertEquals(1, server.rpcs("konto_loeschen").size)
    }

    @Test
    fun lesefehlerWerdenUebersetzt() = runBlocking {
        val aufrufe: Map<String, suspend () -> Any?> = mapOf(
            "mein_profil" to { daten.profil() },
            "meine_forderungen" to { daten.forderungen() },
            "mein_mandat" to { daten.mandat() },
            "meine_merkmale" to { daten.merkmale() },
        )
        for ((rpc, aufruf) in aufrufe) {
            server.rpc(rpc, VERBOTEN)
            assertEquals(rpc, KEIN_RECHT, meldung(aufruf))
            server.rpc(rpc, Antwort.SITZUNG_ABGELAUFEN)
            assertEquals(rpc, ALLGEMEIN, meldung(aufruf))
        }
        server.ohneNetz = true
        for ((rpc, aufruf) in aufrufe) assertEquals(rpc, KEINE_VERBINDUNG, meldung(aufruf))
    }
}
