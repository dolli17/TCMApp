package de.tcmuckensturm.app.push

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.Pushkonto
import java.io.File
import java.io.IOException
import java.nio.file.Files
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** An- und Abmelden, Auffrischen und das offene Ziel - mit Ersatz fuer FCM und Datenbank, ohne Netz. */
@OptIn(ExperimentalCoroutinesApi::class)
class PushZentraleTest {
    private class Quelle(var marke: String?) : Markenquelle {
        var verworfen = 0
        var ohneNetz = false
        override suspend fun marke() = marke
        override suspend fun verwerfen() {
            if (ohneNetz) throw IOException("SERVICE_NOT_AVAILABLE")
            verworfen++
        }
    }

    private class Konto(var ok: Boolean = true) : Pushkonto {
        override val nutzer = "anna"
        val angemeldet = mutableListOf<Pair<String, String?>>()
        val abgemeldet = mutableListOf<String>()
        val aktiv = mutableSetOf<String>()
        override suspend fun anmelden(marke: String, geraet: String?): Ergebnis {
            if (!ok) return Ergebnis.fehler("Keine Verbindung zum Server.")
            angemeldet += marke to geraet
            aktiv += marke
            return Ergebnis.erfolg("Benachrichtigungen sind eingeschaltet.")
        }
        override suspend fun abmelden(marke: String): Ergebnis {
            abgemeldet += marke
            aktiv -= marke
            return Ergebnis.erfolg("Benachrichtigungen sind ausgeschaltet.")
        }
        override suspend fun aktiv(marke: String) = marke in aktiv
    }

    /** Die Marken wie in der Datenbank: Eine gehoert einer Person, eine fremde weist sie ab. */
    private class Marken(private val netz: CoroutineScope) {
        val besitzer = mutableMapOf<String, String>()
        /** Der Server fuehrt das Anmelden aus, die Antwort kommt nicht an. */
        var antwortFehlt = false
        /** So lange ist das Anmelden zum Server unterwegs. Es kommt auch an, wenn die App inzwischen abbricht. */
        var unterwegs = Duration.ZERO
        /** Der Server fuehrt alles aus, antwortet aber nie. */
        var haengt = false
        /** Es kommt gar nichts an. */
        var ohneNetz = false

        fun konto(person: String) = object : Pushkonto {
            override val nutzer = person
            override suspend fun anmelden(marke: String, geraet: String?): Ergebnis {
                val gehoert = netz.async {
                    delay(unterwegs)
                    besitzer.getOrPut(marke) { person }
                }.await()
                if (gehoert != person) return Ergebnis.fehler("Dieses Gerät ist noch für ein anderes Mitglied angemeldet.")
                if (haengt) awaitCancellation()
                return if (antwortFehlt) OHNE_ANTWORT else Ergebnis.erfolg("")
            }
            override suspend fun abmelden(marke: String): Ergebnis {
                if (ohneNetz) return OHNE_ANTWORT
                besitzer.remove(marke, person)
                if (haengt) awaitCancellation()
                return Ergebnis.erfolg("")
            }
            override suspend fun aktiv(marke: String) = besitzer[marke] == person
        }
    }

    private fun speicher(scope: CoroutineScope): DataStore<Preferences> {
        val ordner = Files.createTempDirectory("push").toFile()
        return PreferenceDataStoreFactory.create(scope = scope) { File(ordner, "einstellungen.preferences_pb") }
    }

    private fun zentrale(scope: CoroutineScope, quelle: Markenquelle?, erlaubt: () -> Boolean = { true }) =
        PushZentrale(speicher(scope), quelle, erlaubt, "Pixel von Anna")

    @Test
    fun anmeldenUndAbmelden() = runTest {
        val quelle = Quelle("fcm-1")
        val konto = Konto()
        val z = zentrale(backgroundScope, quelle)
        assertFalse(z.istAngemeldet(konto))

        val an = z.anmelden(konto)
        assertTrue(an.ok)
        assertEquals(listOf("fcm-1" to "Pixel von Anna"), konto.angemeldet)
        assertTrue(z.istAngemeldet(konto))

        val aus = z.abmelden(konto)
        assertEquals("Benachrichtigungen sind ausgeschaltet.", aus.meldung)
        assertEquals(listOf("fcm-1"), konto.abgemeldet)
        assertEquals(1, quelle.verworfen)
        assertFalse(z.istAngemeldet(konto))
        // Nichts angemeldet: Abmelden (etwa beim Abmelden der Sitzung) tut nichts.
        assertEquals(Ergebnis.erfolg(""), z.abmelden(konto))
        assertEquals(1, konto.abgemeldet.size)
    }

    @Test
    fun ohneErlaubnisOderMarke() = runTest {
        val konto = Konto()
        assertEquals(Ergebnis.fehler(PushZentrale.OHNE_ERLAUBNIS), zentrale(backgroundScope, Quelle("x")) { false }.anmelden(konto))
        assertEquals(
            Ergebnis.fehler("Das Gerät hat keine Kennung geliefert."),
            zentrale(backgroundScope, Quelle(null)).anmelden(konto),
        )
        val ohneFirebase = zentrale(backgroundScope, null)
        assertFalse(ohneFirebase.verfuegbar)
        assertEquals(Ergebnis.fehler(PushZentrale.NICHT_EINGERICHTET), ohneFirebase.anmelden(konto))
        assertTrue(konto.angemeldet.isEmpty())
    }

    @Test
    fun fehlschlagMerktKeineMarke() = runTest {
        val konto = Konto(ok = false)
        val z = zentrale(backgroundScope, Quelle("fcm-1"))
        assertFalse(z.anmelden(konto).ok)
        konto.ok = true
        assertFalse(z.istAngemeldet(konto))
    }

    /** Sonst bekaeme das Geraet nach dem Abmelden weiter Annas Nachrichten, und Ben koennte Push nicht einschalten. */
    @Test
    fun fehlendeAntwortBeimEinschalten() = runTest {
        val marken = Marken(backgroundScope)
        val z = zentrale(backgroundScope, Quelle("fcm-1"))
        marken.antwortFehlt = true
        assertFalse(z.anmelden(marken.konto("anna")).ok)
        assertTrue(z.istAngemeldet(marken.konto("anna")))

        marken.antwortFehlt = false
        z.abmelden(marken.konto("anna"))
        assertTrue(marken.besitzer.isEmpty())
        assertTrue(z.anmelden(marken.konto("ben")).ok)
    }

    /** Hier bleibt die alte Marke gemerkt, sonst hielte der naechste Start die neue fuer angemeldet. */
    @Test
    fun fehlendeAntwortBeiNeuerMarke() = runTest {
        val marken = Marken(backgroundScope)
        val quelle = Quelle("fcm-1")
        val z = zentrale(backgroundScope, quelle)
        z.anmelden(marken.konto("anna"))
        quelle.marke = "fcm-2"
        marken.antwortFehlt = true
        z.auffrischen(marken.konto("anna"))
        // Auch wenn der Server die alte inzwischen stillgelegt hat, kommen Nachrichten an; eine verspaetete Meldung aendert das nicht.
        marken.besitzer -= "fcm-1"
        z.neueMarke("fcm-1", marken.konto("anna"))
        assertTrue(z.istAngemeldet(marken.konto("anna")))

        marken.antwortFehlt = false
        z.auffrischen(marken.konto("anna"))
        assertEquals(setOf("fcm-2"), marken.besitzer.keys)
    }

    /** Eine Absage aendert nichts: Was vorher angemeldet war, bleibt es. */
    @Test
    fun absageLaesstDieAlteMarkeStehen() = runTest {
        val marken = Marken(backgroundScope)
        val quelle = Quelle("fcm-1")
        val z = zentrale(backgroundScope, quelle)
        z.anmelden(marken.konto("anna"))
        quelle.marke = "fcm-2"
        marken.besitzer["fcm-2"] = "ben"
        assertFalse(z.anmelden(marken.konto("anna")).ok)
        assertTrue(z.istAngemeldet(marken.konto("anna")))
    }

    /** Erlaubnis spaeter in den Einstellungen entzogen: der Schalter steht aus. */
    @Test
    fun entzogeneErlaubnis() = runTest {
        var erlaubt = true
        val konto = Konto()
        val z = zentrale(backgroundScope, Quelle("fcm-1")) { erlaubt }
        z.anmelden(konto)
        erlaubt = false
        assertFalse(z.istAngemeldet(konto))
    }

    @Test
    fun neueMarkeNurWennPushAnWar() = runTest {
        val quelle = Quelle("fcm-1")
        val konto = Konto()
        val z = zentrale(backgroundScope, quelle)
        z.neueMarke("fcm-0", konto)
        assertTrue(konto.angemeldet.isEmpty())

        z.anmelden(konto)
        z.neueMarke("fcm-2", konto)
        assertEquals(listOf("fcm-1", "fcm-2"), konto.angemeldet.map { it.first })
        assertEquals(listOf("fcm-1"), konto.abgemeldet)

        // Auffrischen holt die Marke von FCM; ist sie dieselbe, passiert nichts.
        quelle.marke = "fcm-2"
        z.auffrischen(konto)
        assertEquals(2, konto.angemeldet.size)
        quelle.marke = "fcm-3"
        z.auffrischen(konto)
        assertEquals("fcm-3", konto.angemeldet.last().first)
        assertTrue(z.istAngemeldet(konto))
    }

    /** Kaeme das Ausschalten vor der neuen Marke an, bliebe die beim Server, und die App hielte Push wieder fuer an. */
    @Test
    fun ausschaltenWaehrendDesAuffrischens() = runTest {
        val marken = Marken(backgroundScope)
        val quelle = Quelle("fcm-1")
        val z = zentrale(backgroundScope, quelle)
        z.anmelden(marken.konto("anna"))
        quelle.marke = "fcm-2"
        marken.unterwegs = 1.seconds
        launch { z.auffrischen(marken.konto("anna")) }
        runCurrent()
        z.abmelden(marken.konto("anna"))
        delay(5.seconds)
        assertEquals(emptyMap<String, String>(), marken.besitzer)
        assertFalse(z.istAngemeldet(marken.konto("anna")))
    }

    @Test
    fun abmeldenWaehrendDesEinschaltens() = runTest {
        val marken = Marken(backgroundScope)
        val z = zentrale(backgroundScope, Quelle("fcm-1"))
        marken.unterwegs = 1.seconds
        launch { z.anmelden(marken.konto("anna")) }
        runCurrent()
        z.abmelden(marken.konto("anna")) {}
        delay(5.seconds)
        assertEquals(emptyMap<String, String>(), marken.besitzer)
        // Das naechste Konto kann einschalten.
        assertTrue(z.anmelden(marken.konto("ben")).ok)
    }

    /** Haengt ein frueherer Schritt am Netz, kommt das Abmelden der Person trotzdem dran - und nimmt auch dessen Marke mit. */
    @Test
    fun haengenderSchrittHaeltDasAbmeldenNichtAuf() = runTest {
        val marken = Marken(backgroundScope)
        val quelle = Quelle("fcm-1")
        val z = zentrale(backgroundScope, quelle)
        z.anmelden(marken.konto("anna"))
        quelle.marke = "fcm-2"
        marken.haengt = true
        launch { z.auffrischen(marken.konto("anna")) }
        runCurrent()
        val beginn = currentTime
        var beendet = Long.MAX_VALUE
        z.abmelden(marken.konto("anna")) { beendet = currentTime }
        assertTrue("nach ${beendet - beginn} ms", beendet - beginn <= 15_000)
        assertEquals(emptyMap<String, String>(), marken.besitzer)
    }

    /** Annas Sitzung endete ohne Abmelden (etwa auf einem anderen Geraet beendet), die Marke blieb gemerkt. Ben hat nichts eingeschaltet. */
    @Test
    fun neueMarkeNichtFuerDasNaechsteKonto() = runTest {
        val marken = Marken(backgroundScope)
        val quelle = Quelle("fcm-1")
        val z = zentrale(backgroundScope, quelle)
        z.anmelden(marken.konto("anna"))
        quelle.marke = "fcm-2"
        z.auffrischen(marken.konto("ben"))
        z.neueMarke("fcm-2", marken.konto("ben"))
        assertEquals(mapOf("fcm-1" to "anna"), marken.besitzer)
        // Fuer Anna holt es der naechste Start nach.
        z.auffrischen(marken.konto("anna"))
        assertEquals(mapOf("fcm-2" to "anna"), marken.besitzer)
    }

    /** Nach dem Update steht nur die Marke im Speicher. Fuer wen, weiss der Server. */
    @Test
    fun markeEinerFrueherenVersion() = runTest {
        val marken = Marken(backgroundScope)
        val speicher = speicher(backgroundScope)
        speicher.edit { it[stringPreferencesKey(PushZentrale.MARKE_SCHLUESSEL)] = "fcm-1" }
        marken.besitzer["fcm-1"] = "anna"
        val z = PushZentrale(speicher, Quelle("fcm-2"), { true }, "Pixel von Anna")
        z.auffrischen(marken.konto("ben"))
        assertEquals(mapOf("fcm-1" to "anna"), marken.besitzer)
        z.auffrischen(marken.konto("anna"))
        assertEquals(mapOf("fcm-2" to "anna"), marken.besitzer)
    }

    /** Annas Sitzung endet waehrend dieser Frage, und Ben meldet sich an: Die Antwort kann beiden gelten und sagt deshalb nichts. */
    @Test
    fun kontowechselWaehrendDerFrage() = runTest {
        for ((gehoert, anderes) in listOf("anna" to "ben", "ben" to "anna")) {
            val marken = Marken(backgroundScope)
            val speicher = speicher(backgroundScope)
            speicher.edit { it[stringPreferencesKey(PushZentrale.MARKE_SCHLUESSEL)] = "fcm-1" }
            marken.besitzer["fcm-1"] = gehoert
            val z = PushZentrale(speicher, Quelle("fcm-2"), { true }, "Pixel von Anna")
            var person = "anna"
            z.auffrischen(object : Pushkonto by marken.konto("anna") {
                override val nutzer get() = person
                override suspend fun anmelden(marke: String, geraet: String?) = marken.konto(person).anmelden(marke, geraet)
                override suspend fun aktiv(marke: String) = true.also { person = "ben" }
            })
            z.auffrischen(marken.konto(anderes))
            assertEquals(mapOf("fcm-1" to gehoert), marken.besitzer)
        }
    }

    /** Sonst kaemen weiter Nachrichten, der Schalter stuende auf "aus", und noch einmal ausschalten taete nichts. */
    @Test
    fun ausschaltenOhneNetz() = runTest {
        val marken = Marken(backgroundScope)
        val quelle = Quelle("fcm-1")
        val z = zentrale(backgroundScope, quelle)
        z.anmelden(marken.konto("anna"))
        marken.ohneNetz = true
        quelle.ohneNetz = true
        assertFalse(z.abmelden(marken.konto("anna")).ok)

        marken.ohneNetz = false
        assertTrue(z.istAngemeldet(marken.konto("anna")))
        // Gewollt war "aus": Eine neue Marke schaltet nicht wieder ein.
        quelle.marke = "fcm-2"
        z.auffrischen(marken.konto("anna"))
        assertEquals(setOf("fcm-1"), marken.besitzer.keys)
        assertTrue(z.abmelden(marken.konto("anna")).ok)
        assertEquals(emptyMap<String, String>(), marken.besitzer)
    }

    @Test
    fun offenesZielNurEinmal() = runTest {
        val z = zentrale(backgroundScope, null)
        z.geoeffnet(mapOf("ziel" to "/gibtsnicht"))
        assertNull(z.offenesZiel.value)
        z.geoeffnet(mapOf("ziel" to "/nachrichten"))
        assertEquals(PushZiel.Nachrichten, z.offenesZiel.value)
        z.zielGeoeffnet(PushZiel.Nachrichten)
        assertNull(z.offenesZiel.value)
    }

    private companion object {
        val OHNE_ANTWORT = Ergebnis.fehler("Keine Verbindung zum Server.", ohneAntwort = true)
    }
}
