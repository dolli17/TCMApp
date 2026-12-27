package de.tcmuckensturm.app.bildschirme.verwaltung

import de.tcmuckensturm.app.daten.Beitragsart
import de.tcmuckensturm.app.daten.Beitragszuordnung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.MitgliedStand
import de.tcmuckensturm.app.daten.MitgliederQuelle
import de.tcmuckensturm.app.daten.PersonZeile
import de.tcmuckensturm.app.daten.PfandHinweis
import de.tcmuckensturm.app.daten.Schreibergebnis
import de.tcmuckensturm.kern.AkteMitgliedschaft
import de.tcmuckensturm.kern.AktePartner
import de.tcmuckensturm.kern.AktePerson
import de.tcmuckensturm.kern.AkteRolle
import de.tcmuckensturm.kern.Bankverbindung
import de.tcmuckensturm.kern.ForderungAkte
import de.tcmuckensturm.kern.ForderungVerlaufEintrag
import de.tcmuckensturm.kern.ForderungZeile
import de.tcmuckensturm.kern.PersonAkte
import de.tcmuckensturm.kern.PersonFinanzen
import de.tcmuckensturm.kern.RechtstextFassung
import de.tcmuckensturm.kern.StaffelZeile
import de.tcmuckensturm.kern.VerwaltetesMandat
import java.time.Instant
import kotlinx.coroutines.CompletableDeferred
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement

/**
 * Beispieldaten der Verwaltung Mitglieder ohne Netz (TCM-134). JETZT ist
 * Dienstag, 22.12.2026, 12:00 Berlin. Clara hat einen Schluessel mit
 * bezahltem Pfand und einen offenen Hinweis, ein gesperrtes Mandat und eine
 * Beitragsgemeinschaft mit Kai; Eva hat nichts davon. Merkt sich jeden
 * Schreibaufruf als Zeile in `aufrufe`.
 */
class MitgliederAttrappe(
    /** Der Satz, mit dem jedes Schreiben scheitert; null heisst: klappt. */
    var schreibfehler: String? = null,
    /** Der Satz, mit dem das Laden scheitert. */
    var ladefehler: String? = null,
    /** Clara ohne Gemeinschaft, ohne Schluessel und ohne Hinweis. */
    private val schlicht: Boolean = false,
    /** Clara hat dazu eine fruehere Mitgliedschaft mit offenem Hinweis zum Pfand. */
    private val frueher: Boolean = false,
) : MitgliederQuelle {
    val aufrufe = mutableListOf<String>()

    /** Haengt an die ruecknehmbare Zahlung an: so sieht ein Neuladen eine andere Buchung. */
    var zahlungsNachtrag = ""

    /** Nach dem naechsten Laden: andere Mitgliedschaft und Gemeinschaft (jemand hat inzwischen etwas geaendert). */
    var neuerStand = false

    var pfandCent = 5000

    /** Der Code zu `ladefehler`, etwa 42501. */
    var ladefehlerCode: String? = null

    /** Gesetzt: Das Laden einer anderen Akte als Claras (der Partner) scheitert mit diesem Fehler. */
    var partnerfehler: Meldung? = null
    var ladeZaehler = 0
        private set

    /** Suchen, deren Antwort der Test von Hand freigibt (Text -> Antwort). */
    val offeneSuchen = mutableMapOf<String, CompletableDeferred<List<PersonZeile>>>()
    var suchenHalten = false
    val suchen = mutableListOf<String>()

    companion object {
        val JETZT: Instant = Instant.parse("2026-12-22T11:00:00Z")

        val HINWEISE = listOf(
            PfandHinweis("ms-clara", "clara", "Clara Beispiel", "1042", "zurueckzahlen", 5000, "2026-12-20"),
            PfandHinweis("ms-kai", "kai", "Kai Beispiel", "1043", "zurueckfordern", null, "2026-12-18", schluessel = true),
        )

        val PERSONEN = listOf(
            PersonZeile("clara", "Clara", "Beispiel", "1042", "mitglied"),
            PersonZeile("kai", "Kai", "Beispiel", "1043", "mitglied"),
            PersonZeile("eva", "Eva", "Eltern", "1050", "mitglied"),
            PersonZeile("ida", "Ida", "Neu", null, "kuenftig"),
            PersonZeile("otto", "Otto", "Alt", "0899", "ausgetreten"),
        )

        val ARTEN = listOf(
            Beitragsart("a-einzel", "Erwachsene", "erwachsene", "einzeln", true, 12000, staffel(50)),
            Beitragsart("a-paar", "Paare", "paare", "paar", true, 20000, null),
            Beitragsart("a-alt", "Paare (alt)", "paare_alt", "paar", false, 18000, null),
        )

        fun staffel(prozent: Int): JsonElement = Json.parseToJsonElement("""[{"monat_von":7,"monat_bis":12,"anteil_prozent":$prozent}]""")

        val FASSUNGEN = listOf(
            RechtstextFassung(
                "r-satzung-2", "satzung", 2, "Satzung des TC Muckensturm", "mitglieder", true,
                "# Satzung des TC Muckensturm\n\n## § 1 Name\n\nDer Verein heißt **TC Muckensturm**.\n\n- Sitz ist Muckensturm\n- Geschäftsjahr ist das Kalenderjahr",
                "2026-10-01", "2026-09-20T10:00:00Z", 12, false,
            ),
            RechtstextFassung("r-satzung-1", "satzung", 1, "Satzung", "mitglieder", false, "Alte Satzung.", "2025-01-01", "2024-12-01T10:00:00Z", 30, false),
            RechtstextFassung(
                "r-datenschutz-1", "datenschutz", 1, "Datenschutzerklärung", "alle", true,
                "Wir speichern nur, was der Verein braucht.", "2026-12-01", "2026-12-01T10:00:00Z", 0, true,
            ),
        )
    }

    private fun clara(): PersonAkte = PersonAkte(
        AktePerson("clara", "Clara", "Beispiel", "clara@tcm.local", "1990-04-01", null, null),
        mitglied = true,
        pfandCent = pfandCent,
        mitgliedschaften = listOfNotNull(
            if (schlicht) {
                AkteMitgliedschaft(id = if (neuerStand) "ms-clara-2" else "ms-clara", nummer = "1042", beginn = "2020-01-01", spielrecht = "aktiv")
            } else {
                AkteMitgliedschaft(
                    id = if (neuerStand) "ms-clara-2" else "ms-clara", nummer = "1042", beginn = "2020-01-01", spielrecht = "aktiv",
                    schluessel = true, pfandRueckgabeAm = "2026-12-20", pfandStand = "bezahlt",
                    beitragsgemeinschaftId = if (neuerStand) "bg-2" else "bg-1", partner = AktePartner("kai", "ms-kai", "Kai Beispiel"),
                )
            },
            if (frueher) {
                AkteMitgliedschaft(
                    id = "ms-clara-alt", nummer = "0815", beginn = "2010-01-01", ende = "2018-12-31", spielrecht = "aktiv",
                    pfandVorApp = true, pfandRueckgabeAm = "2019-01-01",
                )
            } else {
                null
            },
        ),
        rollen = listOf(AkteRolle("mitglied", "2020-01-01")),
    )

    private fun finanzen(): PersonFinanzen = PersonFinanzen(
        bankverbindungen = listOf(Bankverbindung("bv-1", "4321", "Clara Beispiel", "Sparkasse Rastatt", true)),
        mandate = listOf(
            VerwaltetesMandat("md-1", "TCM-1042-1", if (schlicht) "aktiv" else "gesperrt", "2024-02-01", true, null, if (schlicht) null else "Zwei Rückläufer in Folge", "bv-1"),
        ),
        brauchtMandat = true,
    )

    private val forderungen = listOf(
        ForderungZeile("f-1", "beitrag", "2026", "Mitgliedsbeitrag 2026", 10000, "2026-03-01", "bezahlt", null),
        ForderungZeile("f-2", "pfand", null, "Schlüsselpfand", 5000, "2025-05-01", "erlassen", null),
        ForderungZeile("f-3", "beitrag", "2027", "Mitgliedsbeitrag 2027", 10000, "2027-03-01", "offen", null),
    )

    private fun zuordnungen() = listOf(
        Beitragszuordnung("z-1", "a-einzel", "Erwachsene", "einzeln", "2026-01-01", "2026-12-31", 2026, 12000, 12000, 100),
        Beitragszuordnung("z-2", "a-paar", "Paare", "paar", "2027-01-01", null, 2027, 20000, 10000, 100),
    )

    private fun pruefeLaden() {
        ladeZaehler++
        ladefehler?.let { throw Meldung(it, ladefehlerCode) }
    }

    override suspend fun hinweise(): List<PfandHinweis> {
        pruefeLaden()
        return HINWEISE
    }

    override suspend fun personen(suche: String, auchAusgetretene: Boolean): List<PersonZeile> {
        suchen += "$suche|$auchAusgetretene"
        if (suchenHalten) return CompletableDeferred<List<PersonZeile>>().also { offeneSuchen[suche] = it }.await()
        pruefeLaden()
        // "viele": mehr Treffer, als die Partnerwahl zeigt.
        if (suche == "viele") return (1..10).map { PersonZeile("p$it", "Person", "Nr. $it", "20$it", "mitglied") }
        val text = suche.trim().lowercase()
        return PERSONEN.filter { p ->
            (text.isEmpty() || p.name.lowercase().contains(text)) &&
                (if (text.isEmpty() || !auchAusgetretene) p.stand == "mitglied" else true)
        }
    }

    override suspend fun mitglied(personId: String): MitgliedStand {
        pruefeLaden()
        return MitgliedStand(akte(personId), finanzen(), zuordnungen(), forderungen)
    }

    override suspend fun akte(personId: String): PersonAkte = when (personId) {
        "clara" -> clara()
        else -> partnerfehler?.let { throw it } ?: andereAkte(personId)
    }

    private fun andereAkte(personId: String): PersonAkte = when (personId) {
        "kai" -> PersonAkte(
            AktePerson("kai", "Kai", "Beispiel", "kai@tcm.local", null, null, null), true, 5000,
            listOf(AkteMitgliedschaft(id = "ms-kai", nummer = "1043", beginn = "2021-01-01", spielrecht = "aktiv")), emptyList(),
        )
        "ohne" -> PersonAkte(AktePerson("ohne", "Olga", "Ohne", null, null, null, null), false, 5000, emptyList(), emptyList())
        else -> PersonAkte(
            AktePerson(personId, "Eva", "Eltern", "eltern@tcm.local", null, null, null), true, 5000,
            listOf(AkteMitgliedschaft(id = "ms-$personId", nummer = "1050", beginn = "2022-01-01", spielrecht = "aktiv")), emptyList(),
        )
    }

    override suspend fun forderung(id: String): ForderungAkte {
        pruefeLaden()
        val zeile = forderungen.first { it.id == id }
        return ForderungAkte(
            zeile = zeile,
            person = "Clara Beispiel",
            stornoGrund = null,
            mitgliedschaftId = "ms-clara",
            zahlungZuruecknehmbar = zeile.stand == "bezahlt" || zeile.stand == "erlassen",
            ruecknehmbareZahlungId = if (zeile.stand == "bezahlt" || zeile.stand == "erlassen") "z-${zeile.id}$zahlungsNachtrag" else null,
            storniertAm = null,
            verlauf = listOf(
                ForderungVerlaufEintrag("angelegt", "2026-02-01T09:00:00Z"),
                ForderungVerlaufEintrag("lastschrift", "2026-02-10T09:00:00Z", stand = "zurueckgegeben", einzugstag = "2026-03-02", gilt = false),
                ForderungVerlaufEintrag("rueckgabe", "2026-03-06T09:00:00Z", datum = "2026-03-06", grund = "Konto erloschen", folge = "melden", bankgebuehrCent = 300),
                if (zeile.stand == "erlassen") {
                    ForderungVerlaufEintrag("zahlung", "2026-03-10T09:00:00Z", betragCent = zeile.betragCent, datum = "2026-03-10", weg = "erlass", notiz = "Härtefall")
                } else {
                    ForderungVerlaufEintrag("zahlung", "2026-03-10T09:00:00Z", betragCent = zeile.betragCent, datum = "2026-03-10", weg = "ueberweisung", gebuchtVon = "Vera Vorstand")
                },
            ),
        )
    }

    override suspend fun beitragsarten(jahr: Int): List<Beitragsart> {
        pruefeLaden()
        aufrufe += "beitragsarten $jahr"
        ladenHalten?.await()
        return arten
    }

    /** Was die Uebersicht liefert. */
    var arten = ARTEN

    /** Gesetzt: Die Arten kommen erst, wenn der Test es freigibt. */
    var ladenHalten: CompletableDeferred<Unit>? = null

    override suspend fun rechtstexte(): List<RechtstextFassung> {
        pruefeLaden()
        return fassungen
    }

    /** Der Fehler ist keine Ablehnung, sondern eine fehlende Antwort. */
    var ohneAntwort = false

    /** Was die Uebersicht liefert. Ein Test stellt hier nach, dass ein Schreiben trotz fehlender Antwort ankam. */
    var fassungen = FASSUNGEN

    /** Gesetzt: jedes Schreiben wartet, bis der Test es freigibt (etwa um "laeuft" zu sehen). */
    var schreibenHalten: CompletableDeferred<Unit>? = null

    private suspend fun schreib(zeile: String): Schreibergebnis<Unit> {
        aufrufe += zeile
        schreibenHalten?.await()
        return schreibfehler?.let { Schreibergebnis.Fehler(it, ohneAntwort) } ?: Schreibergebnis.Ok(Unit)
    }

    override suspend fun schluesselSetzen(mitgliedschaftId: String, schluessel: Boolean, ohneForderung: Boolean) =
        schreib("schluessel $mitgliedschaftId $schluessel ohneForderung=$ohneForderung")

    override suspend fun pfandErledigen(mitgliedschaftId: String, art: String?) = schreib("pfand_erledigen $mitgliedschaftId $art")

    override suspend fun gemeinschaftBilden(a: String, b: String, beitragsartId: String, korrektur: Boolean) =
        schreib("bilden $a $b $beitragsartId korrektur=$korrektur")

    override suspend fun gemeinschaftAufloesen(id: String) = schreib("aufloesen $id")

    override suspend fun mandatEntsperren(id: String) = schreib("entsperren $id")

    override suspend fun zahlungZuruecknehmen(forderungId: String, zahlungId: String?, grund: String) =
        schreib("zuruecknehmen $forderungId $zahlungId $grund")

    override suspend fun staffelSetzen(beitragsartId: String, staffel: List<StaffelZeile>) =
        schreib("staffel $beitragsartId " + staffel.joinToString(",") { "${it.monatVon}-${it.monatBis}:${it.anteilProzent}" })

    override suspend fun rechtstextAnlegen(code: String, titel: String, text: String, giltFuer: String) =
        schreib("anlegen $code $titel $giltFuer")

    override suspend fun rechtstextAendern(id: String, fassung: Int?, titel: String, text: String) = schreib("aendern $id $fassung $titel")
}
