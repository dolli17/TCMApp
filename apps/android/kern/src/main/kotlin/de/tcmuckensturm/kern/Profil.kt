/*
 * Das eigene Profil: Antwort von mein_profil() und die Eingabe fuer person_aendern
 *
 * Portierung aus packages/core/src/profil.ts (meinProfilLesen), schemas.ts
 * (memberProfileSchema, profilAenderung) und tennisAngaben.ts, wie
 * Kern/Profil.swift der iOS-App. Erst pruefen, dann schicken: eine falsche
 * Eingabe soll nicht als Datenbankfehler zurueckkommen, sondern als Satz am
 * Feld. Grenzen und Saetze wie in der Datenbank (personen_*_laenge,
 * private.person_eingabe). Golden Files gibt es dafuer keine; die Faelle aus
 * schemas.test.ts und profil.test.ts stehen in ProfilTest.
 */

package de.tcmuckensturm.kern

import java.time.LocalDate
import java.time.format.DateTimeParseException
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** Die laufende, sonst die juengste Mitgliedschaft der Person. */
data class MeineMitgliedschaft(
    val nummer: String? = null,
    val beginn: String = "",
    val ende: String? = null,
    val gekuendigtAm: String? = null,
    /** Wann der Vorstand die Kuendigung bestaetigt hat; sonst null. */
    val kuendigungBestaetigtAm: String? = null,
    val spielrecht: String = "",
    val spielrechtSeit: String? = null,
)

/** Antwort von mein_profil(); mit Kopf die vertretene Person. */
data class MeinProfil(
    val id: String = "",
    val vorname: String = "",
    val nachname: String = "",
    val titel: String? = null,
    val geschlecht: String? = null,
    val anrede: String? = null,
    val geburtsdatum: String? = null,
    val email: String? = null,
    val telefon: String? = null,
    val mobil: String? = null,
    val strasse: String? = null,
    val plz: String? = null,
    val ort: String? = null,
    val land: String? = null,
    val staatsangehoerigkeit: String? = null,
    val notfallName: String? = null,
    val notfallTelefon: String? = null,
    val notfallBeziehung: String? = null,
    val lk: String? = null,
    val nuligaId: String? = null,
    val hatZugang: Boolean = false,
    val minderjaehrig: Boolean = false,
    val mitglied: Boolean = false,
    val mitgliedschaft: MeineMitgliedschaft? = null,
    /** Seit wann der Zugang eines Kindes pausiert ist (Teil 21, S2); sonst null. */
    val zugangPausiertAm: String? = null,
) {
    /** Die Werte je Feld von PROFIL_FELDER, wie das Formular sie vorbelegt. */
    val felder: Map<String, String?>
        get() = mapOf(
            "vorname" to vorname, "nachname" to nachname, "titel" to titel, "geschlecht" to geschlecht,
            "anrede" to anrede, "geburtsdatum" to geburtsdatum, "telefon" to telefon, "mobil" to mobil,
            "strasse" to strasse, "plz" to plz, "ort" to ort, "land" to land,
            "staatsangehoerigkeit" to staatsangehoerigkeit, "notfall_name" to notfallName,
            "notfall_telefon" to notfallTelefon, "notfall_beziehung" to notfallBeziehung,
        )
}

object Profil {
    /** Die Felder von person_aendern, in der Reihenfolge von private.person_eingabe (PROFIL_FELDER). */
    val felder = listOf(
        "vorname", "nachname", "titel", "geschlecht", "anrede", "geburtsdatum",
        "telefon", "mobil", "strasse", "plz", "ort", "land", "staatsangehoerigkeit",
        "notfall_name", "notfall_telefon", "notfall_beziehung",
    )

    /** Die Notfallkontakt-Felder. */
    val notfallFelder = listOf("notfall_name", "notfall_telefon", "notfall_beziehung")

    /** Hoechstlaengen aus den Constraints personen_*_laenge (PROFIL_GRENZEN). */
    val grenzen = mapOf(
        "vorname" to 100, "nachname" to 100, "titel" to 100, "telefon" to 50, "mobil" to 50,
        "strasse" to 200, "plz" to 20, "ort" to 200, "land" to 100,
        "notfall_name" to 100, "notfall_telefon" to 50, "notfall_beziehung" to 100,
    )

    val geschlechter = listOf("weiblich", "maennlich", "divers")
    val anreden = listOf("frau", "herr", "keine")

    /** Satz der Datenbank, wenn nur eins der beiden Notfallfelder gesetzt ist. */
    const val NOTFALL_PAAR_TEXT = "Zum Notfallkontakt gehören Name und Telefonnummer, beides oder keins."

    data class Fehler(val feld: String, val meldung: String)

    /** Wie String.prototype.trim. */
    fun trim(s: String): String = s.trim()

    private fun mitgliedschaftLesen(o: JsonObject) = MeineMitgliedschaft(
        nummer = Leser.textOderNull(o["nummer"]),
        beginn = Leser.text(o["beginn"]),
        ende = Leser.textOderNull(o["ende"]),
        gekuendigtAm = Leser.textOderNull(o["gekuendigt_am"]),
        kuendigungBestaetigtAm = Leser.textOderNull(o["kuendigung_bestaetigt_am"]),
        spielrecht = Leser.text(o["spielrecht"]),
        spielrechtSeit = Leser.textOderNull(o["spielrecht_seit"]),
    )

    /** Antwort von mein_profil() (meinProfilLesen). Wirft nie. */
    fun meinProfilLesen(json: JsonElement?): MeinProfil {
        val o = Leser.objekt(json)
        fun t(n: String) = Leser.textOderNull(o[n])
        return MeinProfil(
            id = Leser.text(o["id"]), vorname = Leser.text(o["vorname"]), nachname = Leser.text(o["nachname"]),
            titel = t("titel"), geschlecht = t("geschlecht"), anrede = t("anrede"), geburtsdatum = t("geburtsdatum"),
            email = t("email"), telefon = t("telefon"), mobil = t("mobil"), strasse = t("strasse"), plz = t("plz"),
            ort = t("ort"), land = t("land"), staatsangehoerigkeit = t("staatsangehoerigkeit"),
            notfallName = t("notfall_name"), notfallTelefon = t("notfall_telefon"),
            notfallBeziehung = t("notfall_beziehung"), lk = t("lk"), nuligaId = t("nuliga_id"),
            hatZugang = Leser.wahr(o["hat_zugang"]), minderjaehrig = Leser.wahr(o["minderjaehrig"]),
            mitglied = Leser.wahr(o["mitglied"]),
            mitgliedschaft = Leser.objektOderNull(o["mitgliedschaft"])?.let(::mitgliedschaftLesen),
            zugangPausiertAm = t("zugang_pausiert_am"),
        )
    }

    private fun istDatum(wert: String): Boolean {
        if (!Regex("^\\d{4}-\\d{2}-\\d{2}$").matches(wert)) return false
        return try {
            LocalDate.parse(wert)
            true
        } catch (_: DateTimeParseException) {
            false
        }
    }

    /**
     * Der erste Fehler wie issues[0] bei zod: Felder in Schema-Reihenfolge, die
     * Paarregel des Notfallkontakts danach. Felder, die fehlen, gelten als leer.
     * null, wenn alles passt.
     */
    fun pruefen(werte: Map<String, String?>, heute: LocalDate = LocalDate.now(Zeit.berlinZone)): Fehler? {
        for (feld in felder) {
            val roh = werte[feld] ?: continue
            val wert = trim(roh)
            when (feld) {
                "vorname" -> if (wert.isEmpty() || wert.length > 100) return Fehler(feld, "Der Vorname fehlt oder ist zu lang.")
                "nachname" -> if (wert.isEmpty() || wert.length > 100) return Fehler(feld, "Der Nachname fehlt oder ist zu lang.")
                "geschlecht" -> if (roh != "" && roh !in geschlechter) return Fehler(feld, "Bitte ein Geschlecht wählen.")
                "anrede" -> if (roh != "" && roh !in anreden) return Fehler(feld, "Bitte eine Anrede wählen.")
                "geburtsdatum" -> {
                    if (wert != "" && !istDatum(wert)) return Fehler(feld, "Bitte ein Datum angeben.")
                    if (wert != "" && LocalDate.parse(wert).isAfter(heute)) return Fehler(feld, "Das Geburtsdatum liegt in der Zukunft.")
                }
                "staatsangehoerigkeit" -> if (wert != "" && !Regex("^[A-Za-z]{2}$").matches(wert)) {
                    return Fehler(feld, "Die Staatsangehörigkeit braucht zwei Buchstaben, etwa DE.")
                }
                else -> {
                    val max = grenzen[feld]
                    if (max != null && wert.length > max) return Fehler(feld, "Höchstens $max Zeichen.")
                }
            }
        }
        val name = !werte["notfall_name"]?.let(::trim).isNullOrEmpty()
        val telefon = !werte["notfall_telefon"]?.let(::trim).isNullOrEmpty()
        if (name != telefon) return Fehler(if (name) "notfall_telefon" else "notfall_name", NOTFALL_PAAR_TEXT)
        return null
    }

    private fun wert(feld: String, roh: String?): String? {
        val t = roh?.trim().orEmpty()
        if (t.isEmpty()) return null
        return if (feld == "staatsangehoerigkeit") t.uppercase() else t
    }

    /**
     * Das Objekt fuer person_aendern(p_aenderung): nur die Felder, die sich
     * gegenueber bisher geaendert haben; leer wird null. Aendert sich eines der
     * beiden Notfallfelder, gehen beide mit. Fehlt ein Feld in der Eingabe,
     * bleibt es unberuehrt (profilAenderung).
     */
    fun profilAenderung(eingabe: Map<String, String?>, bisher: Map<String, String?>): Map<String, String?> {
        val aenderung = linkedMapOf<String, String?>()
        for (feld in felder) {
            if (!eingabe.containsKey(feld)) continue
            val neu = wert(feld, eingabe[feld])
            if (neu != wert(feld, bisher[feld])) aenderung[feld] = neu
        }
        if ("notfall_name" in aenderung || "notfall_telefon" in aenderung) {
            for (feld in listOf("notfall_name", "notfall_telefon")) {
                if (feld !in aenderung) aenderung[feld] = wert(feld, eingabe[feld] ?: bisher[feld])
            }
        }
        return aenderung
    }

    sealed interface Speichern {
        data object NichtsGeaendert : Speichern

        data class Fehlerhaft(val fehler: Fehler) : Speichern

        /** Feld -> neuer Wert; null leert das Feld. */
        data class Senden(val aenderung: Map<String, String?>) : Speichern
    }

    /** Pruefen, dann nur die geaenderten Felder (wie die Formulare im Web). */
    fun speichern(eingabe: Map<String, String?>, bisher: Map<String, String?>): Speichern {
        val aenderung = profilAenderung(eingabe, bisher)
        if (aenderung.isEmpty()) return Speichern.NichtsGeaendert
        pruefen(bisher + eingabe)?.let { return Speichern.Fehlerhaft(it) }
        return Speichern.Senden(aenderung)
    }

    // ---- Tennis (tennisAngaben.ts) ----------------------------------------------

    const val NULIGA_ID_MAX = 40
    const val NULIGA_ID_FEHLER = "Die nuLiga-ID darf höchstens $NULIGA_ID_MAX Zeichen haben."
    const val LK_WICHTIG_TEXT = "Die LK bestimmt, welche Mitspielersuchen du siehst."

    sealed interface Tennis {
        data class Ok(val lk: String?, val nuligaId: String?) : Tennis

        data class Fehler(val meldung: String) : Tennis
    }

    /** LK und nuLiga-ID pruefen; es gehen immer beide an person_aendern, null loescht. */
    fun tennisEingabePruefen(lk: String?, nuligaId: String?): Tennis {
        val l = Lk.normalisieren(lk)
        if (l is Lk.Ergebnis.Fehler) return Tennis.Fehler(l.meldung)
        val nuliga = (nuligaId ?: "").trim()
        if (nuliga.length > NULIGA_ID_MAX) return Tennis.Fehler(NULIGA_ID_FEHLER)
        return Tennis.Ok((l as Lk.Ergebnis.Ok).wert, nuliga.ifEmpty { null })
    }

    /** "LK14,5 · nuLiga 12345678" oder "Noch keine Angaben". */
    fun tennisKurzfassung(lk: String?, nuligaId: String?): String {
        val teile = listOfNotNull(lk?.trim()?.ifEmpty { null }, nuligaId?.trim()?.ifEmpty { null }?.let { "nuLiga $it" })
        return if (teile.isEmpty()) "Noch keine Angaben" else teile.joinToString(" · ")
    }
}
