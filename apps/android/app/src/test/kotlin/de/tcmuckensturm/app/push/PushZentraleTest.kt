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
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** An- und Abmelden, Auffrischen und das offene Ziel - mit Ersatz fuer FCM und Datenbank, ohne Netz. */
@OptIn(ExperimentalCoroutinesApi::class)
class PushZentraleTest {
    private class Quelle(var marke: String?) : Markenquelle {
        /** So lange braucht FCM fuer die Marke. */
        var dauert = Duration.ZERO
        var verworfen = 0
        var ohneNetz = false
        override suspend fun marke() = marke.also { delay(dauert) }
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
        /** So lange braucht die Antwort auf die Frage nach dem Stand; der Server beantwortet sie zuletzt. */
        var frageDauert = Duration.ZERO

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
            override suspend fun aktiv(marke: String): Boolean {
                delay(frageDauert)
                return besitzer[marke] == person
            }
        }
    }

    /** Der Speicher des Handys, wenn er nicht mitspielt. */
    private class Speicher(private val echt: DataStore<Preferences>) : DataStore<Preferences> {
        var voll = false
        var schreibenHaengt = false
        /** Das naechste Lesen kommt erst danach zurueck, auch wenn es laengst abgebrochen ist. */
        var lesenHaengt: CompletableDeferred<Unit>? = null
        override val data = flow {
            lesenHaengt?.let { tor ->
                lesenHaengt = null
                withContext(NonCancellable) { tor.await() }
            }
            emitAll(echt.data)
        }
        override suspend fun updateData(transform: suspend (t: Preferences) -> Preferences): Preferences {
            if (voll) throw IOException("No space left on device")
            if (schreibenHaengt) awaitCancellation()
            return echt.updateData(transform)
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

    /** Auf das Abmelden wartet niemand, der nur fragt oder auf FCM wartet: Legt man die App gleich weg, ginge es sonst nicht mehr hinaus. */
    @Test
    fun abmeldenGehtSofortHinaus() = runTest {
        val vorarbeiten = listOf<suspend PushZentrale.(Pushkonto) -> Unit>(
            { istAngemeldet(it) },
            { anmelden(it) },
            { auffrischen(it) },
            { neueMarke("fcm-2", it) },
        )
        for (vorarbeit in vorarbeiten) {
            val marken = Marken(backgroundScope)
            val quelle = Quelle("fcm-1")
            val speicher = speicher(backgroundScope)
            // Ohne Besitzer, damit auch `neueMarke` erst fragt.
            speicher.edit { it[stringPreferencesKey(PushZentrale.MARKE_SCHLUESSEL)] = "fcm-1" }
            marken.besitzer["fcm-1"] = "anna"
            val z = PushZentrale(speicher, quelle, { true }, "Pixel von Anna")
            quelle.dauert = 10.seconds
            marken.frageDauert = 9.seconds
            backgroundScope.launch { z.vorarbeit(marken.konto("anna")) }
            runCurrent()
            val beginn = currentTime
            z.abmelden(marken.konto("anna")) {}
            assertEquals(beginn, currentTime)
            assertEquals(emptyMap<String, String>(), marken.besitzer)
            delay(30.seconds)
            assertEquals(emptyMap<String, String>(), marken.besitzer)
        }
    }

    /** Der Speicher ist voll oder haengt: Das Geraet meldet sich trotzdem ab, und die Sitzung endet. */
    @Test
    fun abmeldenMitGestoertemSpeicher() = runTest {
        for (stoerung in listOf<Speicher.() -> Unit>({ schreibenHaengt = true }, { voll = true })) {
            val marken = Marken(backgroundScope)
            val speicher = Speicher(speicher(backgroundScope))
            val quelle = Quelle("fcm-1")
            val z = PushZentrale(speicher, quelle, { true }, "Pixel von Anna")
            z.anmelden(marken.konto("anna"))
            speicher.stoerung()
            var beendet = 0
            z.abmelden(marken.konto("anna")) { beendet++ }
            assertEquals(emptyMap<String, String>(), marken.besitzer)
            assertEquals(1, beendet)
        }
    }

    /** Kommt beim Server nichts an, bleibt noch FCM. */
    @Test
    fun abmeldenOhneServerMitVollemSpeicher() = runTest {
        val marken = Marken(backgroundScope)
        val speicher = Speicher(speicher(backgroundScope))
        val quelle = Quelle("fcm-1")
        val z = PushZentrale(speicher, quelle, { true }, "Pixel von Anna")
        z.anmelden(marken.konto("anna"))
        marken.ohneNetz = true
        speicher.voll = true
        assertFalse(z.abmelden(marken.konto("anna")).ok)
        assertEquals(1, quelle.verworfen)
    }

    /** Google bricht das Verwerfen der Marke von sich aus ab. Das ist nicht das Ende des Abmeldens. */
    @Test
    fun abbruchVonFcmBeendetDieSitzungTrotzdem() = runTest {
        val marken = Marken(backgroundScope)
        val quelle = object : Markenquelle {
            override suspend fun marke() = "fcm-1"
            override suspend fun verwerfen() = throw CancellationException("Task abgebrochen")
        }
        val z = zentrale(backgroundScope, quelle)
        z.anmelden(marken.konto("anna"))
        var beendet = 0
        launch { z.abmelden(marken.konto("anna")) { beendet++ } }.join()
        assertEquals(1, beendet)
    }

    /** Ein Schritt davor laesst sich nicht abbrechen. Darauf wartet auch das naechste Konto nicht. */
    @Test
    fun festhaengenderSchrittHaeltDieSitzungNichtFest() = runTest {
        val marken = Marken(backgroundScope)
        val speicher = Speicher(speicher(backgroundScope))
        val z = PushZentrale(speicher, Quelle("fcm-1"), { true }, "Pixel von Anna")
        z.anmelden(marken.konto("anna"))
        val tor = CompletableDeferred<Unit>()
        speicher.lesenHaengt = tor
        backgroundScope.launch { z.neueMarke("fcm-2", marken.konto("anna")) }
        runCurrent()
        val beginn = currentTime
        var beendet = 0
        backgroundScope.launch { z.abmelden(marken.konto("anna")) { beendet++ } }
        delay(16.seconds)
        assertEquals("nach ${currentTime - beginn} ms", 1, beendet)
        assertTrue(z.anmelden(marken.konto("ben")).ok)
        tor.complete(Unit)
        delay(5.seconds)
        assertEquals(1, beendet)
        assertEquals(mapOf("fcm-1" to "ben"), marken.besitzer)
    }

    /** Auch der Schalter wartet nicht darauf, dass FCM beim Start antwortet. */
    @Test
    fun auffrischenHaeltDenSchalterNichtAuf() = runTest {
        val marken = Marken(backgroundScope)
        val quelle = Quelle("fcm-1")
        val z = zentrale(backgroundScope, quelle)
        z.anmelden(marken.konto("anna"))
        quelle.dauert = 14.seconds
        backgroundScope.launch { z.auffrischen(marken.konto("anna")) }
        runCurrent()
        val beginn = currentTime
        assertTrue(z.istAngemeldet(marken.konto("anna")))
        z.abmelden(marken.konto("anna"))
        assertEquals(beginn, currentTime)
        // Wieder an, mit neuer Marke. Die, auf die das Auffrischen noch wartet, ist ueberholt.
        quelle.dauert = Duration.ZERO
        quelle.marke = "fcm-2"
        z.anmelden(marken.konto("anna"))
        delay(20.seconds)
        assertEquals(setOf("fcm-2"), marken.besitzer.keys)
    }

    /** Waehrend der Frage nach der alten Marke loest die neue sie ab: Push ist an, nicht aus. */
    @Test
    fun frageWaehrendDesMarkenwechsels() = runTest {
        val marken = Marken(backgroundScope)
        val z = zentrale(backgroundScope, Quelle("fcm-1"))
        z.anmelden(marken.konto("anna"))
        marken.frageDauert = 2.seconds
        val stand = async { z.istAngemeldet(marken.konto("anna")) }
        runCurrent()
        z.neueMarke("fcm-2", marken.konto("anna"))
        assertEquals(setOf("fcm-2"), marken.besitzer.keys)
        assertTrue(stand.await())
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
