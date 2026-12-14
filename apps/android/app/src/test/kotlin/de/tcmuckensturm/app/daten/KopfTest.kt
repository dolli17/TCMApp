package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.IchLogik
import de.tcmuckensturm.kern.IchPerson
import java.io.File
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Welche RPC den Kopf x-tcm-person bekommt, steht im Vertrag
 * (docs/native/app-api.json, Abschnitt kopf). Handeln muss genau diese
 * Liste kennen: fehlt eine, handelt die App dort ungewollt fuer sich selbst;
 * ist eine zu viel, schickt sie einen Kopf, den die Datenbank nicht liest.
 */
class KopfTest {
    private val vertrag by lazy {
        val pfad = System.getProperty("tcm.appApi") ?: "../../../docs/native/app-api.json"
        Json.parseToJsonElement(File(pfad).readText()).jsonObject
    }
    private val kopf by lazy { vertrag.getValue("kopf").jsonObject }
    private val wirkt by lazy { kopf.getValue("wirkt").jsonArray.map { it.jsonPrimitive.content }.toSet() }

    @Test
    fun kopfNameWieImVertrag() {
        assertEquals(kopf.getValue("name").jsonPrimitive.content, de.tcmuckensturm.kern.IchLogik.HANDELN_KOPF)
    }

    @Test
    fun jedeRpcMitKopfAusDemVertrag() {
        val app = Handeln.KOPF_RPCS + Handeln.ABRECHNUNG_RPCS - Handeln.NICHT_IM_VERTRAG
        assertEquals((wirkt - app).sorted().toString(), emptySet<String>(), wirkt - app)
        assertEquals((app - wirkt).sorted().toString(), emptySet<String>(), app - wirkt)
    }

    /** mein_beitrag und meine_forderungen nehmen abrechnungKopf (auch fuer Personen, fuer die man zahlt). */
    @Test
    fun abrechnungNimmtAbrechnungKopf() {
        assertEquals(setOf("mein_beitrag", "meine_forderungen"), Handeln.ABRECHNUNG_RPCS)
        val satz = kopf.getValue("abrechnung").jsonPrimitive.content
        for (rpc in Handeln.ABRECHNUNG_RPCS) assertTrue(rpc, satz.contains(rpc))
        assertTrue((Handeln.KOPF_RPCS intersect Handeln.ABRECHNUNG_RPCS).isEmpty())
    }

    /** Was die App ohne Vertrag mit Kopf ruft, fehlt wirklich im Vertrag (PR: "Fehlt"). */
    @Test
    fun nichtImVertragFehltWirklich() {
        val rpcs = vertrag.getValue("rpcs").jsonObject.keys
        for (rpc in Handeln.NICHT_IM_VERTRAG) assertTrue("$rpc steht inzwischen im Vertrag", rpc !in rpcs)
    }

    /** mandat_erteilen lehnt den Kopf ab: Fuer Kinder zahlt der Elternteil ueber sein eigenes Mandat. */
    @Test
    fun mandatOhneKopf() {
        assertTrue("mandat_erteilen" !in Handeln.KOPF_RPCS + Handeln.ABRECHNUNG_RPCS)
        assertTrue("mein_mandat" !in Handeln.KOPF_RPCS + Handeln.ABRECHNUNG_RPCS)
    }

    /**
     * kinderzugang_pausieren (Teil 22, N-a) laeuft ohne Kopf und steht seit
     * Teil 23 (Z-e) im Vertrag, ohne Kopf. Die Ausnahmeliste
     * OHNE_KOPF_NICHT_IM_VERTRAG ist damit leer; kommt dort wieder etwas
     * hinein, darf es weder im Vertrag stehen noch einen Kopf bekommen.
     */
    @Test
    fun kinderzugangOhneKopfImVertrag() {
        val rpcs = vertrag.getValue("rpcs").jsonObject.keys + vertrag.getValue("nativ").jsonObject.keys
        assertEquals(emptySet<String>(), Handeln.OHNE_KOPF_NICHT_IM_VERTRAG)
        assertTrue("kinderzugang_pausieren steht im Vertrag", "kinderzugang_pausieren" in rpcs)
        assertTrue("kinderzugang_pausieren darf keinen Kopf bekommen", "kinderzugang_pausieren" !in wirkt)
        assertTrue("kinderzugang_pausieren" !in Handeln.KOPF_RPCS + Handeln.ABRECHNUNG_RPCS)
        for (rpc in Handeln.OHNE_KOPF_NICHT_IM_VERTRAG) {
            assertTrue("$rpc steht inzwischen im Vertrag", rpc !in rpcs)
            assertTrue("$rpc darf keinen Kopf bekommen", rpc !in wirkt)
            assertTrue(rpc !in Handeln.KOPF_RPCS + Handeln.ABRECHNUNG_RPCS)
        }
    }

    /**
     * Bei fester Person (Buchen fuer) geht der Kopf wie im Web an jeden Aufruf,
     * auch an plaetze_aktiv und verzeichnis, die die Mitgliedschaft pruefen;
     * nie an ich() und an die, die ihn ablehnen.
     */
    @Test
    fun festeSchicktDenKopfUeberall() = runTest {
        val kai = IchPerson("kai", "Kai", "Beispiel", minderjaehrig = true, mitglied = true, art = "vertretung")
        val h = Handeln.fest(testIch(mitglied = false, weitere = listOf(kai)), "kai")
        for (rpc in listOf("plaetze_aktiv", "buchungsregeln", "belegungsarten_aktiv", "verzeichnis", "tagesplan")) {
            assertEquals(rpc, "kai", h.kopf(rpc)[IchLogik.HANDELN_KOPF])
        }
        for (rpc in Handeln.NIE_KOPF) assertEquals(rpc, emptyMap<String, String>(), h.kopf(rpc))
        // Ohne feste Person bleibt es beim Vertrag.
        assertEquals(emptyMap<String, String>(), Handeln.OHNE.kopf("plaetze_aktiv"))
    }

    /** „Für“ im Verein: getraenkekarte prueft die Mitgliedschaft, der Kopf des Kindes geht mit. */
    @Test
    fun vereinSchicktDenKopfUeberall() = runTest {
        val kai = IchPerson("kai", "Kai", "Beispiel", minderjaehrig = true, mitglied = true, art = "vertretung")
        val h = Handeln(ueberall = true)
        h.ichSetzen(testIch(mitglied = false, weitere = listOf(kai)))
        assertEquals("Ohne Wahl: man selbst, ohne Kopf", emptyMap<String, String>(), h.kopf("getraenkekarte"))
        h.waehlen("kai")
        assertEquals("kai", h.kopf("getraenkekarte")[IchLogik.HANDELN_KOPF])
        assertEquals(emptyMap<String, String>(), h.kopf("ich"))
    }
}
