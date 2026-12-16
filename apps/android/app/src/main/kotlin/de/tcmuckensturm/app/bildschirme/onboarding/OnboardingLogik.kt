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
    const val FREIGESCHALTET_TEXT = "Die nächsten Schritte sind freiwillig."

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

    /** "Noch drei kurze Schritte", "Noch ein kurzer Schritt" */
    fun nochSchritte(n: Int): String {
        val worte = mapOf(2 to "zwei", 3 to "drei", 4 to "vier", 5 to "fünf")
        return if (n == 1) "Noch ein kurzer Schritt" else "Noch ${worte[n] ?: n.toString()} kurze Schritte"
    }

    /** Was unter dem Titel steht - je Schritt ein Satz, warum es ihn gibt. */
    fun einleitung(key: OnboardingSchrittKey, minderjaehrig: Boolean): String = when (key) {
        OnboardingSchrittKey.PASSWORT -> "Lege ein Passwort für dein Konto fest."
        OnboardingSchrittKey.STAMMDATEN ->
            "Bitte prüfe deine Angaben und korrigiere, was nicht stimmt. Geburtsdatum und Geschlecht kannst du nur jetzt selbst ändern, später über den Vorstand."
        OnboardingSchrittKey.RECHTLICHES ->
            "Satzung und Beitragsordnung gelten für alle Mitglieder. Wir speichern, welcher Fassung du wann zugestimmt hast."
        OnboardingSchrittKey.NOTFALLKONTAKT ->
            if (minderjaehrig) {
                "Wen sollen wir anrufen, wenn auf der Anlage etwas passiert? Bei Minderjährigen ist das Pflicht."
            } else {
                "Wen sollen wir anrufen, wenn auf der Anlage etwas passiert? Freiwillig – du kannst den Schritt überspringen."
            }
        OnboardingSchrittKey.MANDAT -> "Der Verein zieht Beiträge per Lastschrift ein. Dafür brauchen wir ein SEPA-Mandat."
        OnboardingSchrittKey.EINWILLIGUNGEN -> "Freiwillig. Nichts ist vorausgewählt, und du kannst alles später im Konto ändern."
        OnboardingSchrittKey.TENNIS -> "Freiwillig. LK und nuLiga-ID helfen bei der Suche nach Mitspielern."
        OnboardingSchrittKey.EINSTELLUNGEN ->
            "Freiwillig. Wie wir dich über deine Buchungen informieren – auch das kannst du später im Konto ändern."
    }

    fun kopfKicker(index: Int, anzahl: Int): String = "$KICKER · Schritt ${index + 1} von $anzahl"

    enum class Fortschritt { ERLEDIGT, JETZT, OFFEN }

    fun fortschritt(schritte: List<OnboardingSchritt>, index: Int): List<Fortschritt> =
        schritte.mapIndexed { i, s ->
            when {
                i == index -> Fortschritt.JETZT
                s.erledigt -> Fortschritt.ERLEDIGT
                else -> Fortschritt.OFFEN
            }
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

    /**
     * Zeigt der Assistent den Hinweis "Dein Elternteil richtet dein Konto ein"
     * statt eines Schritts (TCM-111)? Wenn das Kind wartet - ausser beim
     * Passwort: das setzt es selbst, das verlangt kein Recht (wie im Web).
     */
    fun zeigtWarten(zustand: OnboardingZustand, gewaehlt: OnboardingSchrittKey?): Boolean =
        zustand.wartetAufElternteil && aktuell(gewaehlt, zustand).key != OnboardingSchrittKey.PASSWORT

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
        if (leer("telefon") && leer("mobil")) return fehlt("telefon", "Bitte Telefon oder Mobil angeben.")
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

    /** Der Text aus mandat_vorschau; leer, wenn er fehlt (dann ist mandatEinrichtbar falsch). */
    fun mandatstext(m: MandatVorschau?): String = m?.mandatstext?.takeIf { it.isNotBlank() } ?: ""

    // ---- Einstellungen ----------------------------------------------------------

    /** Die Vorgabe von private.mail_vorliebe, wenn nichts gesetzt ist. */
    const val MAIL_VORGABE = "wichtige"

    fun mailWert(gespeichert: String?, optionen: List<String>): String =
        gespeichert?.takeIf { it in optionen } ?: MAIL_VORGABE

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
