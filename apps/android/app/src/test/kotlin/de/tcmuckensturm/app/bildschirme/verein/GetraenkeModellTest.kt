package de.tcmuckensturm.app.bildschirme.verein

import de.tcmuckensturm.app.daten.ServerTest
import de.tcmuckensturm.app.daten.Vereinsdaten
import de.tcmuckensturm.app.daten.warteBis
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class GetraenkeModellTest : ServerTest() {
    @Test
    fun beiVerlorenerAntwortBleibtNurDieNichtGesendeteSorteImKorb() {
        server.rpc("getraenkekarte", """[{"id":"a","name":"Wasser","preis_cent":150},{"id":"b","name":"Saft","preis_cent":200}]""")
        server.rpc("meine_entnahmen", "[]")
        val zustand = VereinZustand(object : Reiterspeicher {
            override fun lesen(): String? = null
            override fun schreiben(wert: String) = Unit
        })
        val modell = GetraenkeModell(Vereinsdaten(client), zustand)
        warteBis("Getränkekarte") { zustand.karte.size == 2 }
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
