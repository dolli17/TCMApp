package de.tcmuckensturm.app.bildschirme.verein

import androidx.lifecycle.viewModelScope
import de.tcmuckensturm.app.daten.Antwort
import de.tcmuckensturm.app.daten.ServerTest
import de.tcmuckensturm.app.daten.Vereinsdaten
import de.tcmuckensturm.app.daten.warteBis
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.job
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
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
        server.rpc("entnahme_buchen", """"wasser1"""")
        val freigabe = CountDownLatch(1)
        server.rpc("meine_entnahmen") {
            check(freigabe.await(10, TimeUnit.SECONDS))
            Antwort(200, """[{"id":"wasser1","getraenk_name":"Wasser","menge":1,"summe_cent":150}]""")
        }
        val ersteBuchung = try {
            modell.aendern("a", 1)
            modell.eintragen()
            warteBis("verzögertes Nachladen") { server.rpcs("meine_entnahmen").size == 2 }
            assertEquals(listOf("wasser1"), modell.stand.rueckgaengig?.ids)
            val laufend = modell.viewModelScope.coroutineContext.job.children.toList()
            modell.aendern("b", 1)
            server.ohneNetz = true
            modell.eintragen()
            warteBis("fehlende Bestätigung") { modell.stand.fehler != null }
            // Zweiter Tipp auf die gerade ausblendende Leiste.
            val hinweis = modell.stand.meldung
            modell.eintragen()
            warteBis("Ende des Eintragens") { !modell.stand.laeuft }
            assertEquals(hinweis, modell.stand.meldung)
            laufend
        } finally {
            freigabe.countDown()
        }
        warteBis("Ende des ersten Nachladens") { ersteBuchung.all { it.isCompleted } }
        assertNull(modell.stand.rueckgaengig)
        assertTrue(modell.stand.meldung!!.text.contains("1× Saft nicht bestätigt"))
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
        val text = modell.stand.meldung!!.text
        assertTrue(text.contains("2× Wasser nicht bestätigt"))
        assertTrue(text.contains("1× Saft (Nicht gesendet)"))
        assertNull("Der alte leere Monat ist nicht mehr verlässlich", modell.stand.inhalt!!.buchungen)
        server.ohneNetz = false
        server.rpc("meine_entnahmen", """[{"id":"neu","getraenk_name":"Wasser","menge":2,"summe_cent":300}]""")
        modell.laden(Ladeart.NACHLADEN)
        warteBis("Entnahmen nach der Rückkehr") { modell.stand.fehler == null }
        assertEquals("neu", modell.stand.inhalt!!.buchungen!!.single().id)
        assertEquals(1, server.rpcs("entnahme_buchen").size)
    }
}
