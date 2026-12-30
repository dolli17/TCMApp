package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchKurz
import de.tcmuckensturm.kern.MitgliedEvent
import java.io.File
import java.time.Duration
import java.time.Instant
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import androidx.test.ext.junit.runners.AndroidJUnit4

/** Die Datei mit dem letzten Stand: was hineinkommt, wann sie nicht gilt und dass Geloeschtes geloescht bleibt. */
@RunWith(AndroidJUnit4::class)
class StandAblageTest {
    @get:Rule val ordner = TemporaryFolder()

    private val jetzt = Instant.parse("2026-09-28T12:00:00Z")
    private val datei by lazy { File(ordner.root, StandAblage.DATEINAME) }
    private lateinit var schluessel: SecretKey
    private val ablage by lazy { StandAblage(datei, AesGcm { schluessel }) }

    @Before
    fun neuerSchluessel() {
        schluessel = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
    }

    private val ich = Ich(
        zugang = true, mitglied = true, person = IchKurz("m1", "Max", "Muster"), rollen = listOf("vorstand"), volleRechte = true,
    )
    private val stand = LetzterStand.aus(
        "nutzer-a", ich,
        termine = listOf(MeineBuchung("b1", "2026-09-28T15:00:00Z", "2026-09-28T16:00:00Z", platzName = "Platz 3", spieler = listOf("Erika Muster"))),
        offen = listOf(OffenesSpiel("o1", "2026-09-28T16:00:00Z", "2026-09-28T17:00:00Z", bucherId = "p9", bucherName = "Jonas Weber", spieler = listOf("Lena Fischer"), lkVon = 10.0)),
        events = listOf(MitgliedEvent("e1", titel = "Saisonabschluss", beginn = "2026-10-03T16:00:00Z")),
        geladen = jetzt,
    )!!

    private fun lies(wann: Instant = jetzt) = runBlocking { ablage.lesen(wann) }
    private fun schreib(was: LetzterStand = stand) = runBlocking { ablage.schreiben(was) { true } }

    @Test
    fun kommtZurueckWieAbgelegtUndStehtNichtImKlartextDa() {
        schreib()
        assertEquals(stand, lies())
        assertEquals(listOf(StandAblage.DATEINAME), ordner.root.list()!!.toList())
        val roh = datei.readBytes().toString(Charsets.ISO_8859_1)
        for (name in listOf("Max", "Muster", "Weber", "nutzer-a")) assertFalse(name, name in roh)
    }

    /** Rechte koennen inzwischen entzogen sein; wer bei fremden Spielen mitspielt, zeigt der Start nicht. */
    @Test
    fun ohneRechteUndOhneFremdeMitspieler() {
        assertFalse(stand.ich.platzRechte)
        assertEquals(emptyList<String>(), stand.ich.rollen)
        assertEquals(true, stand.ich.mitglied)
        assertNull(stand.offen.single().spieler)
        assertNull(stand.offen.single().bucherId)
    }

    @Test
    fun werNichtInDieTabsKaemeWirdNichtGemerkt() {
        for (anders in listOf(ich.copy(zugang = false), ich.copy(onboardingOffen = true), ich.copy(theke = true), ich.copy(person = null))) {
            assertNull("$anders", LetzterStand.aus("a", anders, emptyList(), emptyList(), emptyList(), jetzt))
        }
    }

    private fun verworfen(warum: String, wann: Instant = jetzt) {
        assertNull(warum, lies(wann))
        assertFalse("$warum: geloescht", datei.exists())
    }

    @Test
    fun wasNichtPasstGiltAlsNichtDaUndGehtWeg() {
        verworfen("keine Datei")
        for (rest in listOf(0, 5, 12, 40)) {
            schreib()
            datei.writeBytes(datei.readBytes().copyOf(rest))
            verworfen("abgeschnitten auf $rest")
        }
        schreib()
        datei.writeBytes(datei.readBytes().also { it[it.size / 2] = (it[it.size / 2] + 1).toByte() })
        verworfen("veraendert")
        datei.writeText("""{"version":1}""")
        verworfen("Klartext")
        datei.writeBytes(AesGcm { schluessel }.verschluesseln("""{"version":1,"nutzer":"a"}""".toByteArray()))
        verworfen("andere Felder")
        schreib(stand.copy(version = LetzterStand.VERSION + 1))
        verworfen("andere Fassung")
        schreib()
        verworfen("zu alt", jetzt.plus(LetzterStand.HOECHSTALTER))
        schreib()
        verworfen("aus der Zukunft", jetzt.minus(Duration.ofHours(1)))
        schreib()
        neuerSchluessel()
        verworfen("Schluessel weg")
    }

    /** Auch ein Schluesselspeicher, der gerade streikt, bringt nichts zum Absturz. */
    @Test
    fun ohneSchluesselGehtNichtsKaputt() = runBlocking {
        val kaputt = StandAblage(datei, AesGcm { error("Keystore antwortet nicht") })
        kaputt.schreiben(stand) { true }
        assertNull(kaputt.lesen(jetzt))
        assertFalse(datei.exists())
    }

    /** Das Loeschen kommt, waehrend das Schreiben noch verschluesselt: Danach ist trotzdem nichts da. */
    @Test
    fun geloeschtBleibtGeloescht() = runBlocking {
        val schreibt = CompletableDeferred<Unit>()
        val weiter = java.util.concurrent.CountDownLatch(1)
        val langsam = StandAblage(datei, object : Verschluesselung by AesGcm({ schluessel }) {
            override fun verschluesseln(klartext: ByteArray): ByteArray {
                schreibt.complete(Unit)
                weiter.await()
                return AesGcm { schluessel }.verschluesseln(klartext)
            }
        })
        var gilt = true
        val schreiben = async(Dispatchers.IO) { langsam.schreiben(stand) { gilt } }
        schreibt.await()
        gilt = false
        // Laeuft sofort los und wartet dann auf das Schreiben.
        val loeschen = async(start = CoroutineStart.UNDISPATCHED) { langsam.loeschen() }
        weiter.countDown()
        schreiben.await()
        loeschen.await()
        assertFalse(datei.exists())
        langsam.schreiben(stand) { gilt }
        assertFalse("spaetes Schreiben", datei.exists())
        assertTrue(ordner.root.list()!!.isEmpty())
    }
}
