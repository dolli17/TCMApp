package de.tcmuckensturm.app.daten

import de.tcmuckensturm.app.bildschirme.konto.KontoLogik
import de.tcmuckensturm.app.bildschirme.konto.KontoModell
import de.tcmuckensturm.app.bildschirme.konto.KontoZustand
import de.tcmuckensturm.kern.IchLogik
import de.tcmuckensturm.kern.IchPerson
import android.os.Looper
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.status.SessionStatus
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.robolectric.Shadows.shadowOf

/**
 * N-a (Teil 22): "Zugang pausieren" fuer ein vertretenes Kind. Auf dem Draht
 * kinderzugang_pausieren(p_person_id, p_pausiert) ohne Kopf; im Konto nur,
 * wenn ein vertretenes, minderjaehriges Kind gewaehlt ist, nie fuer die eigene
 * Person. Dazu, ob das Konto die Abrechnung einer anderen Person zeigt (N-c).
 */
@OptIn(ExperimentalCoroutinesApi::class)
class KinderzugangServerTest : ServerTest() {
    private val kopf = IchLogik.HANDELN_KOPF

    /** Anna vertritt Ben (12) und zahlt fuer Lena. */
    private val ich = testIch(
        id = "anna", vorname = "Anna", nachname = "Meier",
        weitere = listOf(
            IchPerson("ben", "Ben", "Meier", minderjaehrig = true, mitglied = true, art = "vertretung"),
            IchPerson("lena", "Lena", "Meier", art = "zahler"),
        ),
    )

    private suspend fun handeln(fuer: String?): Handeln = Handeln().also {
        it.ichSetzen(ich)
        if (fuer != null) it.waehlen(fuer)
    }

    @Before
    fun vorher() {
        // Der Client meldet sich beim Anlegen ueber Dispatchers.Main am Lebenszyklus an.
        // Erst warten, bis das durch ist (auf dem echten Main-Thread von Robolectric),
        // dann Main fuer das Modell ersetzen - sonst laeuft die Anmeldung auf einem
        // fremden Thread und scheitert spaeter in einem anderen Test.
        val ende = System.currentTimeMillis() + 10_000
        do {
            shadowOf(Looper.getMainLooper()).idle()
            if (client.auth.sessionStatus.value !is SessionStatus.Initializing) break
            Thread.sleep(10)
        } while (System.currentTimeMillis() < ende)
        shadowOf(Looper.getMainLooper()).idle()
        Dispatchers.setMain(UnconfinedTestDispatcher())
    }

    @After
    fun nachher() {
        Dispatchers.resetMain()
    }

    @Test
    fun aufDemDrahtOhneKopf() = runBlocking {
        server.rpc("kinderzugang_pausieren", Antwort.LEER)
        val daten = Kontodaten(client, handeln("ben"))
        assertEquals(Ergebnis.erfolg("gut"), daten.zugangPausieren("ben", true, "gut"))
        val a = server.rpcAnfrage("kinderzugang_pausieren")
        assertEquals("""{"p_pausiert":true,"p_person_id":"ben"}""", a.parameter)
        // Ohne Kopf, obwohl Ben gewaehlt ist: Ben steht im Parameter, der Kopf wirkt hier nicht.
        assertNull(a.kopf[kopf])
        assertNull(Handeln().also { it.ichSetzen(ich); it.waehlen("ben") }.kopf("kinderzugang_pausieren")[kopf])
    }

    @Test
    fun fehlerDerDatenbankKommtAlsMeldung() = runBlocking {
        server.rpc(
            "kinderzugang_pausieren",
            Antwort.dbFehler("Für diese Person darfst du nicht handeln.", code = "42501", status = 403),
        )
        val e = Kontodaten(client, handeln("ben")).zugangPausieren("ben", false, "gut")
        assertEquals(Ergebnis.fehler("Für diese Person darfst du nicht handeln."), e)
    }

    private fun profil(pausiert: String?) = server.rpc(
        "mein_profil",
        """{"id":"ben","vorname":"Ben","nachname":"Meier","hat_zugang":true,"minderjaehrig":true,
            "zugang_pausiert_am":${pausiert?.let { "\"$it\"" } ?: "null"}}""",
    )

    private fun modell(h: Handeln) = KontoModell(Kontodaten(client, h), Startdaten(client, h), h)

    private suspend fun geladen(m: KontoModell): KontoZustand = withTimeout(10_000) { m.zustand.first { !it.laedt && it.inhalt != null } }

    @Test
    fun imKontoFuerBen() = runBlocking {
        profil(null)
        server.rpc("kinderzugang_pausieren", Antwort.LEER)
        val m = modell(handeln("ben"))
        m.laden(KontoModell.Art.ERSTES)
        val z = geladen(m)
        assertEquals("ben", z.inhalt?.kind?.id)
        assertNull(z.inhalt?.profil?.wert?.zugangPausiertAm)
        assertTrue(z.inhalt!!.abrechnungAndere)

        // Nach dem Umschalten liest das Konto den neuen Stand aus mein_profil.
        profil("2026-12-10T09:00:00+00:00")
        m.zugangPausieren(true)
        val meldung = withTimeout(10_000) { m.meldung.first { it != null } }
        assertEquals("Der Zugang von Ben ist pausiert.", meldung)
        val danach = withTimeout(10_000) { m.zustand.first { it.pausierenZiel == null && it.inhalt?.profil?.wert?.zugangPausiertAm != null } }
        assertEquals("2026-12-10T09:00:00+00:00", danach.inhalt?.profil?.wert?.zugangPausiertAm)
        assertEquals("""{"p_pausiert":true,"p_person_id":"ben"}""", server.rpcAnfrage("kinderzugang_pausieren").parameter)
    }

    @Test
    fun nieFuerDieEigenePerson() = runBlocking {
        val m = modell(handeln(null))
        m.laden(KontoModell.Art.ERSTES)
        val z = geladen(m)
        assertNull(z.inhalt?.kind)
        assertFalse(z.inhalt!!.abrechnungAndere)
        m.zugangPausieren(true)
        assertEquals(KontoLogik.NUR_VERTRETENES_KIND, m.meldung.value)
        assertTrue(server.rpcs("kinderzugang_pausieren").isEmpty())
    }

    /** Fuer Lena zahlt Anna nur: ihre Abrechnung ist eine andere, aber kein Schalter. */
    @Test
    fun fuerLenaKeinSchalter() = runBlocking {
        val m = modell(handeln("lena"))
        m.laden(KontoModell.Art.ERSTES)
        val z = geladen(m)
        assertNull(z.inhalt?.kind)
        assertTrue(z.inhalt!!.abrechnungAndere)
    }
}
