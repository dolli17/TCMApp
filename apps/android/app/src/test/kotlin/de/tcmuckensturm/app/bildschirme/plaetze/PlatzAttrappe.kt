package de.tcmuckensturm.app.bildschirme.plaetze

import de.tcmuckensturm.app.daten.AktiverPlatz
import de.tcmuckensturm.app.daten.Buchungsart
import de.tcmuckensturm.app.daten.Buchungsregeln
import de.tcmuckensturm.app.daten.testIch
import de.tcmuckensturm.app.daten.Kontingent
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Mitglied
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.app.daten.PlatzQuelle
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.kern.IchPerson
import de.tcmuckensturm.kern.Suchfilter
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow

/**
 * Beispieldaten fuer Bildschirmfotos und Modelltests - ohne Netz.
 *
 * Donnerstag, 29.10.2026, 15:00 Berlin: vier Plaetze, 08:00-21:00, Raster
 * 30 Minuten, Vorlauf 7 Tage, Gast 5 Euro. Auf dem Plan liegen die eigene
 * Buchung, ein Training, eine fremde Buchung, ein Spiel, das Mitspieler
 * sucht, und eine Sperrung.
 */
class PlatzAttrappe(
    var platzrechte: Boolean = false,
    var fehler: String? = null,
    /** Mit Kind: Lucas vertritt Kai (Mitglied, "kai"), Buchen fuer ihn ohne Umschalter. */
    var familie: Boolean = false,
    /** Ohne: Lucas ist selbst kein Mitglied, Kai ist vorbelegt. */
    var ichMitglied: Boolean = true,
) : PlatzQuelle {
    companion object {
        const val TAG = "2026-10-29"
        val JETZT: Instant = Zeit.datum("2026-10-29T14:00:00Z")!!

        fun zeit(minuten: Int): String = Zeit.iso(Zeit.berlinTime(TAG, minuten))

        val EIGENE = TagesBelegung(
            belegungId = "eigen", platzId = "p1", beginn = zeit(16 * 60), ende = zeit(17 * 60), sorte = "buchung",
            artSchluessel = "einzel", artName = "Einzel", bucherId = "ich", bucherName = "Lucas Beispiel", istEigene = true,
            spieler = listOf("Eva Muster"), spielerIds = listOf("m1"), gaeste = emptyList(), frei = 0,
        )
        val TRAINING = TagesBelegung(
            belegungId = "training", platzId = "p2", beginn = zeit(15 * 60), ende = zeit(17 * 60), sorte = "sperrung",
            serieId = "s1", artSchluessel = "training", artName = "Training", titel = "Jugendtraining",
        )
        val FREMD = TagesBelegung(
            belegungId = "fremd", platzId = "p3", beginn = zeit(17 * 60), ende = zeit(18 * 60), sorte = "buchung",
            artSchluessel = "doppel", artName = "Doppel", bucherId = "m2", bucherName = "Max Mustermann",
            spieler = listOf("Jonas Berg", "Anna Schmidt", "Gast"), spielerIds = listOf("m3", "m4"),
            gaeste = listOf("Gast"), frei = 0,
        )
        val SUCHT = TagesBelegung(
            belegungId = "sucht", platzId = "p4", beginn = zeit(18 * 60), ende = zeit(19 * 60), sorte = "buchung",
            artSchluessel = "doppel", artName = "Doppel", bucherId = "m3", bucherName = "Jonas Berg", suchtMitspieler = true,
            frei = 2, spieler = listOf("Anna Schmidt"), spielerIds = listOf("m4"), gaeste = emptyList(),
            sucheLkVon = 10.0, sucheLkBis = 16.0, sucheFuer = "maennlich",
        )
        val SPERRE = TagesBelegung(
            belegungId = "sperre", platzId = "p3", beginn = zeit(19 * 60), ende = zeit(21 * 60), sorte = "sperrung",
            artSchluessel = "platzpflege", artName = "Platzpflege", titel = "nach Regen",
        )
        val BELEGT = TagesBelegung(
            belegungId = "belegt", platzId = "p1", beginn = zeit(19 * 60), ende = zeit(20 * 60), sorte = "buchung",
            artSchluessel = "einzel", artName = "Einzel", bucherId = "m5", bucherName = "Robin Heinzler", frei = 0,
        )

        /**
         * Eine fremde Buchung, deren Namen tagesplan verbirgt (TCM-120,
         * "Namen in der Belegung" aus): kein Bucher, leere Spielerlisten.
         */
        val OHNE_NAMEN = TagesBelegung(
            belegungId = "ohne-namen", platzId = "p4", beginn = zeit(20 * 60), ende = zeit(21 * 60), sorte = "buchung",
            artSchluessel = "einzel", artName = "Einzel", bucherId = null, bucherName = null, istEigene = false,
            binDabei = false, suchtMitspieler = false, frei = 0, spieler = emptyList(), spielerIds = emptyList(), gaeste = emptyList(),
        )

        val PLAETZE = (1..4).map { AktiverPlatz("p$it", "Platz $it", "P$it", it) }
        val EINSTELLUNGEN = Buchungsregeln(
            oeffnung = "08:00", schluss = "21:00", rasterMinuten = 30, vorlaufTage = 7, maxOffen = 3,
            anzeigeMinuten = 60, gastgebuehrCent = 500,
        )
        val ARTEN = listOf(
            Buchungsart("einzel", "Einzel", 60, mitspielerPflicht = true, minSpieler = 2, maxSpieler = 2, position = 1),
            Buchungsart("doppel", "Doppel", 60, mitspielerPflicht = true, minSpieler = 4, maxSpieler = 4, position = 2),
        )
        val BLOCKUNGSARTEN = listOf(
            Buchungsart("platzpflege", "Platzpflege"),
            Buchungsart("verbandsspiel", "Verbandsspiel"),
            Buchungsart("turnier", "Turnier"),
        )
        val VERZEICHNIS = listOf(
            Mitglied("ich", "Lucas", "Beispiel"),
            Mitglied("m1", "Eva", "Muster"),
            Mitglied("m2", "Max", "Mustermann"),
            Mitglied("m3", "Jonas", "Berg"),
            Mitglied("m4", "Anna", "Schmidt"),
            Mitglied("m5", "Robin", "Heinzler"),
        )

        /** Kai, vertreten von Lucas (Familie). */
        val KAI = IchPerson("kai", "Kai", "Beispiel", minderjaehrig = true, mitglied = true, art = "vertretung")

        /** Kais Buchung (er bucht, Eva spielt mit) und ein Spiel, bei dem Kai nur mitspielt. */
        val KAI_BUCHT = TagesBelegung(
            belegungId = "kai-bucht", platzId = "p2", beginn = zeit(19 * 60), ende = zeit(20 * 60), sorte = "buchung",
            artSchluessel = "einzel", artName = "Einzel", bucherId = "kai", bucherName = "Kai Beispiel",
            spieler = listOf("Eva Muster"), spielerIds = listOf("m1"), gaeste = emptyList(), frei = 0,
        )
        val KAI_SPIELT = TagesBelegung(
            belegungId = "kai-spielt", platzId = "p3", beginn = zeit(11 * 60), ende = zeit(12 * 60), sorte = "buchung",
            artSchluessel = "einzel", artName = "Einzel", bucherId = "m2", bucherName = "Max Mustermann",
            spieler = listOf("Kai Beispiel"), spielerIds = listOf("kai"), gaeste = emptyList(), frei = 0,
        )
    }

    var belegung = listOf(EIGENE, TRAINING, FREMD, SUCHT, SPERRE, BELEGT)
    var kontingent = Kontingent(belegt = 1, erlaubt = 3)

    /** Der Filter des letzten create_booking bzw. set_partner_wanted. */
    var letzterFilter: Suchfilter? = null

    /** Gesetzt, lehnt join_booking mit diesem Satz ab. */
    var beitretenFehler: String? = null

    /** Wie oft der Tagesplan gelesen wurde. */
    var tagesplanAufrufe = 0

    /** Fuer wen der Tagesplan und die Kontingente zuletzt gelesen wurden (null: man selbst). */
    val tagesplanFuer = mutableListOf<String?>()
    val kontingentFuer = mutableListOf<String?>()

    /** Kontingent je Person; ohne Eintrag gilt `kontingent`. */
    val kontingente = mutableMapOf<String?, Kontingent>()

    /** Was zuletzt geschrieben wurde: RPC-Name und Kennung. */
    val geschrieben = mutableListOf<String>()

    /** Antwort der naechsten Sperrung; null heisst ok. */
    var sperrAntwort: PlatzErgebnis? = null

    val aenderungen = MutableSharedFlow<Unit>(extraBufferCapacity = 100)

    private fun pruefe() {
        fehler?.let { throw Meldung(it) }
    }

    /** Fuer wen Plaetze, Regeln, Arten und Verzeichnis geladen wurden ("plaetze:<fuer>"). */
    val stammFuer: MutableList<String> = java.util.Collections.synchronizedList(mutableListOf())

    /** Die Plaetze; mehr als vier, um das Wischen im Raster zu zeigen. */
    var plaetze = PLAETZE

    override suspend fun plaetze(fuer: String?) = plaetze.also { pruefe(); stammFuer += "plaetze:$fuer" }

    override suspend fun tagesplan(tag: String, fuer: String?): List<TagesBelegung> {
        pruefe()
        tagesplanAufrufe++
        tagesplanFuer += fuer
        return if (tag == TAG) belegung else emptyList()
    }

    override suspend fun kontingent(fuer: String?): Kontingent {
        kontingentFuer += fuer
        return kontingente[fuer] ?: kontingent
    }

    override suspend fun buchungsregeln(fuer: String?) = EINSTELLUNGEN.also { stammFuer += "buchungsregeln:$fuer" }

    override suspend fun buchungsarten(fuer: String?) = ARTEN.also { stammFuer += "buchungsarten:$fuer" }

    override suspend fun blockungsarten(fuer: String?) = BLOCKUNGSARTEN.also { stammFuer += "blockungsarten:$fuer" }

    override suspend fun verzeichnis(fuer: String?) = VERZEICHNIS.also { stammFuer += "verzeichnis:$fuer" }

    override suspend fun ich() = testIch(platzRechte = platzrechte, mitglied = ichMitglied, weitere = if (familie) listOf(KAI) else emptyList())

    override fun aenderungen(tag: String): Flow<Unit> = aenderungen

    private fun ok(rpc: String, id: String, meldung: String, fuer: String? = null): PlatzErgebnis {
        geschrieben += "$rpc:$id" + (fuer?.let { " für $it" } ?: "")
        return PlatzErgebnis(ok = true, meldung = meldung)
    }

    override suspend fun bucheplatz(
        courtId: String,
        beginn: Instant,
        typ: String,
        mitspieler: List<String>,
        gaeste: List<String>,
        sucheMitspieler: Boolean,
        filter: Suchfilter,
        fuer: String?,
    ): PlatzErgebnis {
        letzterFilter = filter
        return ok("create_booking", "$courtId@${Zeit.iso(beginn)}", "Platz gebucht.", fuer)
    }

    override suspend fun aendereMitspieler(belegungId: String, mitglieder: List<String>, gaeste: List<String>, fuer: String?) =
        ok("update_booking_players", belegungId, "Mitspieler aktualisiert.", fuer)

    /** Gesetzt, gelingt das Stornieren (sonst hat die Spielzeit begonnen). */
    var stornoOk = false

    override suspend fun storniereBuchung(belegungId: String, grund: String?, fuer: String?) =
        if (stornoOk) ok("cancel_booking", belegungId, "Buchung storniert.", fuer)
        else PlatzErgebnis(ok = false, meldung = "Die Spielzeit hat schon begonnen.")

    override suspend fun sageSerienterminAb(belegungId: String, grund: String?) =
        ok("cancel_series_occurrence", belegungId, "Der Termin ist abgesagt.")

    override suspend fun hebeSperreAuf(belegungId: String) = ok("cancel_booking", belegungId, "Die Sperrung ist aufgehoben.")

    override suspend fun spieleMit(belegungId: String, fuer: String?) = beitretenFehler?.let { PlatzErgebnis(ok = false, meldung = it) }
        ?: ok("join_booking", belegungId, "Du bist eingetragen. Viel Spaß!", fuer)

    override suspend fun sucheMitspieler(belegungId: String, gesucht: Boolean, filter: Suchfilter, nurFilter: Boolean, fuer: String?): PlatzErgebnis {
        letzterFilter = filter
        return ok("set_partner_wanted", belegungId, PlaetzeLogik.ausschreibText(gesucht, nurFilter), fuer)
    }

    override suspend fun setzeUm(belegungId: String, platzId: String, tag: String, minute: Int, grund: String?) =
        ok("move_booking", belegungId, "Die Buchung ist umgesetzt.")

    override suspend fun sperre(
        platzId: String,
        von: Instant,
        bis: Instant,
        typCode: String,
        grund: String,
        verdraengen: Boolean,
    ): PlatzErgebnis {
        val antwort = sperrAntwort
        if (antwort != null && !verdraengen) return antwort
        return ok("create_blocking", platzId, "Gesperrt.")
    }

    override suspend fun aendereSperre(
        belegungId: String,
        platzIds: List<String>,
        von: Instant,
        bis: Instant,
        typCode: String,
        grund: String,
        verdraengen: Boolean,
    ) = ok("update_blocking", belegungId, "Sperrung geändert.")
}
