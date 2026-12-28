package de.tcmuckensturm.app.bildschirme.verein

import androidx.lifecycle.viewModelScope
import de.tcmuckensturm.app.daten.Antwort
import de.tcmuckensturm.app.daten.ServerTest
import de.tcmuckensturm.app.daten.Vereinsdaten
import de.tcmuckensturm.app.daten.warteBis
import java.io.IOException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.job
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class GetraenkeModellTest : ServerTest() {
    private val zustand = VereinZustand(object : Reiterspeicher {
        override fun lesen(): String? = null
        override fun schreiben(wert: String) = Unit
    })

    private fun mitKarte(): GetraenkeModell {
        server.rpc("getraenkekarte", """[{"id":"a","name":"Wasser","preis_cent":150},{"id":"b","name":"Saft","preis_cent":200}]""")
        server.rpc("meine_entnahmen", "[]")
        val modell = GetraenkeModell(Vereinsdaten(client), zustand)
        warteBis("Getränkekarte") { zustand.karte.size == 2 }
        return modell
    }

    @Test
    fun spaeteAntwortZumWasserVerdraengtDenPruefhinweisZumSaftNicht() {
        val modell = mitKarte()
        server.rpc("entnahme_buchen", "\"$WASSER\"")
        val freigabe = CountDownLatch(1)
        server.rpc("meine_entnahmen") {
            check(freigabe.await(10, TimeUnit.SECONDS))
            Antwort(200, """[{"id":"$WASSER","getraenk_name":"Wasser","menge":1,"summe_cent":150}]""")
        }
        val ersteBuchung = try {
            modell.aendern("a", 1)
            modell.eintragen()
            warteBis("verzögertes Nachladen") { server.rpcs("meine_entnahmen").size == 2 }
            assertEquals(mapOf(WASSER to "1× Wasser"), modell.stand.rueckgaengig?.entnahmen)
            val laufend = modell.viewModelScope.coroutineContext.job.children.toList()
            modell.aendern("b", 1)
            server.ohneNetz = true
            modell.eintragen()
            warteBis("fehlende Bestätigung") { modell.stand.fehler != null }
            // Zweiter Tipp auf die gerade ausblendende Leiste.
            val hinweis = modell.grund()
            modell.eintragen()
            warteBis("Ende des Eintragens") { !modell.stand.laeuft }
            assertEquals(hinweis, modell.grund())
            laufend
        } finally {
            freigabe.countDown()
        }
        warteBis("Ende des ersten Nachladens") { ersteBuchung.all { it.isCompleted } }
        assertNull(modell.stand.rueckgaengig)
        assertEquals(VereinLogik.entnahmeOffen("1× Saft", "eingetragen"), modell.grund())
        assertNull(modell.stand.inhalt!!.buchungen)
    }

    @Test
    fun beiVerlorenerAntwortBleibtNurDieNichtGesendeteSorteImKorb() {
        val modell = mitKarte()
        modell.aendern("a", 2)
        modell.aendern("b", 1)
        server.ohneNetz = true
        modell.eintragen()
        warteBis("Verbindungsfehler beim Nachladen") { modell.stand.fehler != null }

        assertEquals(1, server.rpcs("entnahme_buchen").size)
        assertEquals(mapOf("b" to 1), zustand.korb)
        assertEquals(
            "Keine Antwort erhalten. 2× Wasser ist vielleicht schon eingetragen. Prüfe zuerst deine Entnahmen im laufenden Monat. " +
                "Nicht eingetragen: 1× Saft (Nicht gesendet).",
            modell.grund(),
        )
        assertNull("Der alte leere Monat ist nicht mehr verlässlich", modell.stand.inhalt!!.buchungen)
        server.ohneNetz = false
        server.rpc("meine_entnahmen", """[{"id":"neu","getraenk_name":"Wasser","menge":2,"summe_cent":300}]""")
        modell.laden(Ladeart.NACHLADEN)
        warteBis("Entnahmen nach der Rückkehr") { modell.stand.fehler == null }
        assertEquals("neu", modell.stand.inhalt!!.buchungen!!.single().id)
        assertEquals(1, server.rpcs("entnahme_buchen").size)
    }

    // ---- Zuruecknehmen: Was gilt, sagt die Entnahme ----------------------------------

    private var storniert = setOf<String>()

    private fun entnahmen(vararg ids: String) = server.rpc("meine_entnahmen") {
        Antwort(
            200,
            ids.joinToString(",", "[", "]") { id ->
                val zurueck = if (id in storniert) "\"2026-10-20T10:01:00Z\"" else "null"
                """{"id":"$id","getraenk_name":"Wasser","menge":1,"summe_cent":150,"storniert_am":$zurueck,"stornierbar_bis":"2099-01-01T10:00:00Z"}"""
            },
        )
    }

    private fun GetraenkeModell.nimmZurueck(id: String) {
        zuruecknehmen(id)
        warteBis("Ende des Zurücknehmens") { !stand.laeuft }
    }

    @Test
    fun zurueckgenommenAuchWennNurDieAntwortFehlt() {
        val modell = mitKarte()
        entnahmen(WASSER)
        server.rpc("entnahme_stornieren") {
            storniert = setOf(WASSER)
            throw IOException("Verbindung abgerissen")
        }
        modell.nimmZurueck(WASSER)
        assertEquals("Zurückgenommen.", modell.stand.meldung?.text)
        assertEquals(1, server.rpcs("entnahme_stornieren").size)
    }

    /** Der erste Versuch hat gewirkt, das Fenster ist abgelaufen: Die Datenbank prueft es vor "schon storniert". */
    @Test
    fun neinNachAblaufDesFenstersIstKeinFehlschlag() {
        val modell = mitKarte()
        entnahmen(WASSER)
        storniert = setOf(WASSER)
        server.rpc("entnahme_stornieren", Antwort.dbFehler("Die Entnahme lässt sich nicht mehr zurücknehmen."))
        modell.nimmZurueck(WASSER)
        assertEquals("Zurückgenommen.", modell.stand.meldung?.text)
    }

    @Test
    fun rueckgaengigSagtWasSchonZurueckgenommenIst() {
        val modell = mitKarte()
        entnahmen(WASSER, SAFT)
        server.rpc("entnahme_buchen") { Antwort(200, if ("\"a\"" in it.text) "\"$WASSER\"" else "\"$SAFT\"") }
        modell.aendern("a", 2)
        modell.aendern("b", 1)
        modell.eintragen()
        warteBis("Rückgängig") { modell.stand.rueckgaengig != null }
        server.rpc("entnahme_stornieren") {
            if (SAFT in it.text) Antwort.dbFehler("Das geht nicht.") else Antwort.LEER.also { storniert = setOf(WASSER) }
        }
        modell.rueckgaengig()
        warteBis("Ende von Rückgängig") { !modell.stand.laeuft }
        assertEquals("Nicht zurückgenommen: 1× Saft (Das geht nicht). Zurückgenommen: 2× Wasser.", modell.grund())
    }

    // ---- Betraege --------------------------------------------------------------------

    /** Gebucht, aber nicht neu geladen: Die alte Summe waere zu niedrig. */
    @Test
    fun alteSummeGehtWennDasNachladenScheitert() {
        val modell = mitKarte()
        server.rpc("entnahme_buchen", "\"$WASSER\"")
        server.rpc("meine_entnahmen", Antwort(503, "<html>Gateway</html>", "text/html"))
        modell.aendern("a", 1)
        modell.eintragen()
        warteBis("Nachladen gescheitert") { modell.stand.fehler != null }
        assertNull(modell.stand.inhalt!!.buchungen)
    }

    /** Was gerade an einem Knopf steht. */
    private fun GetraenkeModell.grund(): String? = vorgaenge.alle.firstNotNullOfOrNull { it.grund }?.text

    private companion object {
        const val WASSER = "6e0f8f3a-0000-4000-a000-00000000000a"
        const val SAFT = "6e0f8f3a-0000-4000-a000-00000000000b"
    }
}
