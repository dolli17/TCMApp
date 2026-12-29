/*
 * Ansichtslogik des Onboardings als reine Funktionen
 *
 * Wie Bildschirme/Onboarding/OnboardingLogik.swift der iOS-App. Welche
 * Schritte es gibt und welche Pflicht sind, sagt mein_onboarding(); hier
 * stehen nur Texte, die Feldpruefung fuer die Anzeige am Feld (die Datenbank
 * prueft selbst) und die Datumswandlung (isoZuDeutsch, deutschZuIso).
 */

package de.tcmuckensturm.app.bildschirme.onboarding

import de.tcmuckensturm.app.daten.OnboardingZustand
import de.tcmuckensturm.app.daten.Zustimmung
import de.tcmuckensturm.kern.MandatVorschau
import de.tcmuckensturm.kern.MeinProfil
import de.tcmuckensturm.kern.OnboardingSchritt
import de.tcmuckensturm.kern.OnboardingSchrittKey
import de.tcmuckensturm.kern.Profil
import de.tcmuckensturm.kern.Zeit
import java.time.DateTimeException
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

object OnboardingLogik {
    const val KICKER = "Konto einrichten"
    const val FREIGESCHALTET_TITEL = "Dein Konto ist freigeschaltet."
    /** Nach "Fertig". Zu sehen nur, wenn der Haken es nicht war. */
    const val EINGERICHTET = "Dein Konto ist eingerichtet."
    const val FREIGESCHALTET_TEXT = "Du kannst direkt zum Start oder jetzt noch Angaben ergänzen."

    /** Ein freiwilliger Schritt als Karte auf der Seite "freigeschaltet". */
    data class Freiwillig(val key: OnboardingSchrittKey, val titel: String, val unterzeile: String)

    /**
     * Der letzte Schritt vor den freiwilligen (Einwilligungen, Tennis,
     * Benachrichtigungen): nach ihm schaltet onboarding_abschliessen frei.
     */
    fun letzterVorAbschluss(schritte: List<OnboardingSchritt>): Int =
        schritte.indexOfLast { it.key !in OnboardingZustand.NACH_ABSCHLUSS }

    /** Die Schritte nach der Freischaltung, mit einer Zeile, worum es geht. */
    fun freiwillige(z: OnboardingZustand): List<Freiwillig> {
        val schritte = z.schritte
        val grenze = letzterVorAbschluss(schritte)
        return schritte.drop(grenze + 1).mapNotNull { s ->
            val key = s.key ?: return@mapNotNull null
            val unterzeile = when (key) {
                OnboardingSchrittKey.EINWILLIGUNGEN -> z.merkmale.map { it.name }.ifEmpty { null }?.joinToString(", ") ?: "Freiwillige Angaben"
                OnboardingSchrittKey.TENNIS -> "LK und nuLiga-ID"
                OnboardingSchrittKey.EINSTELLUNGEN -> "E-Mails und Mitteilungen"
                else -> ""
            }
            Freiwillig(key, s.titel, unterzeile)
        }
    }

    /** Was unter dem Titel steht - je Schritt ein Satz, warum es ihn gibt. */
    fun einleitung(key: OnboardingSchrittKey): String = when (key) {
        OnboardingSchrittKey.PASSWORT -> "Lege ein Passwort für dein Konto fest."
        OnboardingSchrittKey.STAMMDATEN ->
            "Bitte prüfe deine Angaben und korrigiere, was nicht stimmt. Geburtsdatum und Geschlecht kannst du nur jetzt selbst ändern, später über den Vorstand."
        OnboardingSchrittKey.RECHTLICHES ->
            "Satzung und Beitragsordnung gelten für alle Mitglieder. Wir speichern, welcher Fassung du wann zugestimmt hast."
        OnboardingSchrittKey.NOTFALLKONTAKT ->
            "Wen sollen wir anrufen, wenn auf der Anlage etwas passiert? Freiwillig – du kannst den Schritt überspringen."
        OnboardingSchrittKey.MANDAT -> "Der Verein zieht Beiträge per Lastschrift ein. Dafür brauchen wir ein SEPA-Mandat."
        OnboardingSchrittKey.EINWILLIGUNGEN -> "Freiwillig. Nichts ist vorausgewählt, und du kannst alles später im Konto ändern."
        OnboardingSchrittKey.TENNIS -> "Freiwillig. LK und nuLiga-ID helfen bei der Suche nach Mitspielern."
        OnboardingSchrittKey.EINSTELLUNGEN ->
            "Freiwillig. Wie wir dich über deine Buchungen informieren – auch das kannst du später im Konto ändern."
    }

    data class Fortschritt(val freiwillig: Boolean, val position: Int, val anzahl: Int) {
        val titel: String get() = "${if (freiwillig) "Freiwillige Angaben" else KICKER} · Schritt $position von $anzahl"
        val anteil: Float? get() = if (anzahl > 1) position.toFloat() / anzahl else null
    }

    /** Die Freischaltung schließt den ersten Abschnitt ab. Die folgenden Fragen sind freiwillig. */
    fun fortschritt(schritte: List<OnboardingSchritt>, index: Int): Fortschritt {
        val grenze = letzterVorAbschluss(schritte) + 1
        return if (index < grenze) Fortschritt(false, index + 1, grenze)
        else Fortschritt(true, index - grenze + 1, schritte.size - grenze)
    }

    data class Stelle(val key: OnboardingSchrittKey, val index: Int)

    /**
     * Wo der Assistent steht: der gewaehlte Schritt, sonst der erste offene
     * Pflichtschritt, sonst der letzte vor der Freischaltung. Faellt der
     * gewaehlte weg (etwa der Notfallkontakt nach einem neuen Geburtsdatum),
     * der erste. Ohne Schritte die Stammdaten.
     */
    fun aktuell(gewaehlt: OnboardingSchrittKey?, zustand: OnboardingZustand): Stelle {
        val schritte = zustand.schritte
        val key = gewaehlt ?: zustand.naechsterPflichtschritt
            ?: schritte.getOrNull(letzterVorAbschluss(schritte))?.key
        val index = schritte.indexOfFirst { it.key == key }.coerceAtLeast(0)
        return Stelle(schritte.getOrNull(index)?.key ?: OnboardingSchrittKey.STAMMDATEN, index)
    }

    /** Nach der Freischaltung fuehrt kein Weg zurueck in die Pflicht: die RPCs dort lehnen dann ab. */
    fun ersterErreichbarer(schritte: List<OnboardingSchritt>, freigeschaltet: Boolean): Int {
        if (!freigeschaltet) return 0
        return (letzterVorAbschluss(schritte) + 1).coerceAtLeast(0)
    }

    // ---- Rechtliches ------------------------------------------------------------

    /** Satzung und Beitragsordnung werden akzeptiert, die Datenschutzerklaerung zur Kenntnis genommen. */
    fun zustimmungstext(code: String, titel: String): String =
        if (code == "datenschutz") "Ich habe die $titel zur Kenntnis genommen." else "Ich akzeptiere die $titel."

    /**
     * Wo das Web einen Rechtstext zeigt; null fuer einen Code, den es nicht
     * kennt (dort gaebe es nur eine 404-Seite). Wie RECHTSTEXT_PFAD in
     * apps/web/src/components/OnboardingAssistent.tsx.
     */
    fun rechtstextPfad(code: String): String? = RECHTSTEXT_PFAD[code]

    private val RECHTSTEXT_PFAD = mapOf(
        "satzung" to "/satzung",
        "beitragsordnung" to "/beitragsordnung",
        "datenschutz" to "/datenschutz",
    )

    /** Der Knopf unter jedem Rechtstext (TCM-112): "Satzung lesen". */
    fun lesenText(titel: String): String = "$titel lesen"

    fun fassung(d: Zustimmung): String {
        val fassung = d.fassung?.toString() ?: "–"
        return "Fassung $fassung" + if (!d.offen) " · bereits zugestimmt" else ""
    }

    const val ALLE_ZUSTIMMEN = "Bitte stimme allen Texten zu."

    // ---- Stammdaten -------------------------------------------------------------

    /** Die Werte des Enums geschlecht mit ihrer Bezeichnung. */
    val geschlechter: List<Pair<String, String>> = listOf("weiblich" to "weiblich", "maennlich" to "männlich", "divers" to "divers")

    private val kontaktFehlt = Profil.Fehler("telefon", "Bitte Telefon oder Mobil angeben.")

    fun restfehler(fehler: Profil.Fehler?, geaendert: String, wert: String): Profil.Fehler? {
        if (fehler == kontaktFehlt && (geaendert == "telefon" || geaendert == "mobil")) {
            return fehler.takeIf { wert.isBlank() }
        }
        return fehler?.takeUnless { it.feld == geaendert }
    }

    /** Die Felder von onboarding_stammdaten_speichern. */
    val stammdatenFelder = listOf("vorname", "nachname", "titel", "geburtsdatum", "geschlecht", "strasse", "plz", "ort", "telefon", "mobil")

    /** Die Werte fuer das Formular, Schluessel = Feld von person_aendern; das Geburtsdatum als TT.MM.JJJJ. */
    fun stammdatenWerte(p: MeinProfil): Map<String, String> =
        stammdatenFelder.associateWith { feld ->
            val wert = p.felder[feld] ?: ""
            if (feld == "geburtsdatum") isoZuDeutsch(wert) else wert
        }

    sealed interface Pruefung {
        /** Mit dem Geburtsdatum als JJJJ-MM-TT */
        data class Ok(val geburtstag: String) : Pruefung
        data class Fehler(val fehler: Profil.Fehler) : Pruefung
    }

    /**
     * Dieselben Pflichten wie private.fehlende_stammdaten, aber mit dem Feld,
     * das fehlt. Die Datenbank meldet nur, was fehlt.
     */
    fun pruefeStammdaten(w: Map<String, String>, heute: String = Zeit.berlinDay(Instant.now())): Pruefung {
        val leer = { feld: String -> Profil.trim(w[feld] ?: "").isEmpty() }
        val fehlt = { feld: String, meldung: String -> Pruefung.Fehler(Profil.Fehler(feld, meldung)) }
        if (leer("vorname")) return fehlt("vorname", "Vorname fehlt.")
        if (leer("nachname")) return fehlt("nachname", "Nachname fehlt.")

        val geburtstag = deutschZuIso(w["geburtsdatum"] ?: "")
            ?: return fehlt("geburtsdatum", "Bitte das Geburtsdatum als TT.MM.JJJJ angeben.")
        // deutschZuIso liest "85" als 2085 - bei einem Geburtsdatum nie gemeint.
        if (geburtstag > heute) {
            return fehlt("geburtsdatum", "Das Geburtsdatum liegt in der Zukunft. Bitte das Jahr vierstellig angeben.")
        }
        if (geburtstag < "1900-01-01") return fehlt("geburtsdatum", "Bitte ein gültiges Geburtsdatum angeben.")
        if (leer("geschlecht")) return fehlt("geschlecht", "Bitte das Geschlecht wählen.")

        if (leer("strasse")) return fehlt("strasse", "Straße fehlt.")
        if (leer("plz")) return fehlt("plz", "Postleitzahl fehlt.")
        if (leer("ort")) return fehlt("ort", "Ort fehlt.")
        if (leer("telefon") && leer("mobil")) return Pruefung.Fehler(kontaktFehlt)
        return Pruefung.Ok(geburtstag)
    }

    // ---- Notfallkontakt ---------------------------------------------------------

    data class Notfall(val name: String, val telefon: String, val beziehung: String)

    fun notfall(p: MeinProfil): Notfall = Notfall(p.notfallName ?: "", p.notfallTelefon ?: "", p.notfallBeziehung ?: "")

    // ---- Mandat -----------------------------------------------------------------

    /** Ohne einrichtbare Lastschrift, wie OnboardingAssistent.tsx im Web (Teil 21, S12). */
    const val LASTSCHRIFT_FEHLT = "Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand."

    /**
     * Laesst sich das Mandat erteilen? Nur mit Vorschau, `moeglich` und einem
     * Mandatstext der Datenbank; sonst steht LASTSCHRIFT_FEHLT da und der
     * Knopf ist gesperrt. Einen Text erfindet die App nicht.
     */
    fun mandatEinrichtbar(m: MandatVorschau?): Boolean = m != null && m.moeglich && !m.mandatstext.isNullOrBlank()

    /** Ohne Antwort. Von selbst sieht die App vor dem naechsten Senden nach ([OnboardingModell.nachsehen]). */
    const val MANDAT_OFFEN = "Keine Antwort erhalten. Dein Mandat ist vielleicht schon erteilt. Beim nächsten Versuch sieht die App zuerst nach."

    /** Wie [MANDAT_OFFEN]. Der Passwortlink kann nicht nachsehen und schickt deshalb zur Anmeldung. */
    const val PASSWORT_OFFEN = "Keine Antwort erhalten. Dein Passwort gilt vielleicht schon. Beim nächsten Versuch sieht die App zuerst nach."

    /** Beim Nachsehen steht schon ein Mandat da. Ob mit den Angaben von eben, weiss die App nicht. */
    const val MANDAT_INZWISCHEN = "Es liegt schon ein Mandat vor, vielleicht mit anderen Angaben. Prüfe sie später im Konto."

    /** Ein Versuch ohne Antwort kam doch an. Ob mit dem zuletzt eingegebenen Passwort, weiss die App nicht. */
    const val PASSWORT_INZWISCHEN = "Es ist schon ein Passwort gesetzt, vielleicht das davor eingegebene. Ändern kannst du es später im Konto."

    /** Der Text aus mandat_vorschau; leer, wenn er fehlt (dann ist mandatEinrichtbar falsch). */
    fun mandatstext(m: MandatVorschau?): String = m?.mandatstext?.takeIf { it.isNotBlank() } ?: ""

    // ---- Einwilligungen und Einstellungen ---------------------------------------

    /** Beim Nachsehen stand anderes zur Wahl als auf dem Bildschirm. Gesendet ist nichts. */
    const val AUSWAHL_INZWISCHEN = "Die Auswahl hat sich inzwischen geändert. Bitte sieh sie dir noch einmal an."

    /** Was zu einer Einwilligung zu lesen ist; null, wenn der Verein sie nicht abfragt. */
    fun gefragt(code: String, z: OnboardingZustand): Pair<String, String?>? =
        z.merkmale.firstOrNull { it.code == code }?.let { it.name to it.beschreibung }

    /** Die Vorgabe von private.mail_vorliebe, wenn nichts gesetzt ist. */
    const val MAIL_VORGABE = "wichtige"

    /** Auch eine Wahl, die nicht mehr angeboten wird: Fuer den Versand gilt sie weiter. */
    fun mailWert(gespeichert: String?): String = gespeichert ?: MAIL_VORGABE

    /** Gespeichert wird, wenn sich etwas geaendert hat oder noch gar nichts gesetzt ist. */
    fun mailSpeichern(gewaehlt: String, gespeichert: String?): Boolean = gespeichert == null || gewaehlt != gespeichert

    // ---- Datum ------------------------------------------------------------------

    /** 2026-09-29 -> 29.09.2026; ohne Wert leer. */
    fun isoZuDeutsch(iso: String?): String {
        if (iso.isNullOrEmpty()) return ""
        val teile = iso.take(10).split("-")
        if (teile.size != 3 || teile.any { it.isEmpty() }) return iso
        return "${teile[2]}.${teile[1]}.${teile[0]}"
    }

    private val isoForm = Regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}$")
    private val deutschForm = Regex("^([0-9]{1,2})\\.([0-9]{1,2})\\.([0-9]{2}|[0-9]{4})$")

    /** 29.09.2026 (auch 29.9.26) -> 2026-09-29. Ungueltiges gibt null. */
    fun deutschZuIso(text: String): String? {
        val t = text.trim()
        if (isoForm.matches(t)) return t
        val m = deutschForm.matchEntire(t) ?: return null
        val (tag, monat, jahrText) = m.destructured
        val jahr = if (jahrText.length == 2) 2000 + jahrText.toInt() else jahrText.toInt()
        return try {
            LocalDate.of(jahr, monat.toInt(), tag.toInt()).toString()
        } catch (e: DateTimeException) {
            null
        }
    }

    /** Fuer den Datumswaehler (Millisekunden um Mitternacht UTC): TT.MM.JJJJ <-> Tag. */
    fun millis(ausDeutsch: String): Long? =
        deutschZuIso(ausDeutsch)?.let { LocalDate.parse(it).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli() }

    fun deutsch(millis: Long): String =
        isoZuDeutsch(Instant.ofEpochMilli(millis).atZone(ZoneOffset.UTC).toLocalDate().toString())
}
