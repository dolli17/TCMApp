/*
 * Onboarding nach dem ersten Login
 *
 * Portierung aus packages/core/src/onboarding.ts und iban.ts, wie
 * Kern/Onboarding.swift der iOS-App. Die Datenbank liefert die Schritte, ihre
 * Pflicht und ihren Stand (mein_onboarding, private.onboarding_schritte), dazu
 * was an Stammdaten und Rechtstexten fehlt. Der Kern rechnet nichts davon
 * nach; hier stehen nur die Titel je Schritt, die Bezeichnungen fuer das
 * Formular und der Leser. Gepruefte Faelle:
 * packages/core/golden/onboardingSchritte.json (KontoGoldenTest).
 */

package de.tcmuckensturm.kern

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** Die Schluessel, die private.onboarding_schritte liefert, in ihrer Reihenfolge. */
enum class OnboardingSchrittKey(val wert: String) {
    PASSWORT("passwort"),
    STAMMDATEN("stammdaten"),
    RECHTLICHES("rechtliches"),
    NOTFALLKONTAKT("notfallkontakt"),
    MANDAT("mandat"),
    EINWILLIGUNGEN("einwilligungen"),
    TENNIS("tennis"),
    EINSTELLUNGEN("einstellungen"),
    ;

    companion object {
        fun aus(wert: String?): OnboardingSchrittKey? = entries.firstOrNull { it.wert == wert }
    }
}

/** Ein Schritt, wie die Datenbank ihn liefert, mit Titel. Unbekannte Schluessel bleiben als Text. */
data class OnboardingSchritt(
    val schluessel: String,
    val pflicht: Boolean,
    val erledigt: Boolean,
    val titel: String,
) {
    val key: OnboardingSchrittKey? get() = OnboardingSchrittKey.aus(schluessel)
}

/** Eine Person, fuer die die angemeldete Person handeln darf. */
data class OnboardingPerson(val id: String, val vorname: String, val nachname: String, val onboardingOffen: Boolean)

/** Was der Schritt Mandat zeigt (mandat_vorschau, abrechnung.ts). */
data class MandatVorschau(
    val moeglich: Boolean,
    val glaeubigerName: String?,
    val glaeubigerId: String?,
    val inhaber: String,
    val volljaehrig: Boolean,
    val mandatstext: String?,
)

/** Antwort von mein_onboarding(). */
data class MeinOnboarding(
    val personId: String = "",
    val abgeschlossenAm: String? = null,
    val minderjaehrig: Boolean = false,
    val schritte: List<OnboardingSchritt> = emptyList(),
    /** Woerter aus private.fehlende_stammdaten: "Geburtsdatum", "Telefon" ... */
    val fehlendeStammdaten: List<String> = emptyList(),
    /** Codes der Rechtstexte, denen noch zugestimmt werden muss. */
    val offeneRechtstexte: List<String> = emptyList(),
    val mandatVorschau: MandatVorschau? = null,
    /** Gewaehlte Mail-Vorliebe; null heisst noch nicht gewaehlt, es gilt "wichtige". */
    val mailbenachrichtigung: String? = null,
    val pushGeraet: Boolean = false,
    val personen: List<OnboardingPerson> = emptyList(),
)

/** Ein fehlendes Stammdatum fuers Formular: Bezeichnung und die Felder, die es fuellen. */
data class FehlendesStammdatum(val wort: String, val bezeichnung: String, val felder: List<String>)

object Onboarding {
    val titel: Map<OnboardingSchrittKey, String> = mapOf(
        OnboardingSchrittKey.PASSWORT to "Passwort",
        OnboardingSchrittKey.STAMMDATEN to "Deine Daten",
        OnboardingSchrittKey.RECHTLICHES to "Vereinsregeln und Datenschutz",
        OnboardingSchrittKey.NOTFALLKONTAKT to "Notfallkontakt",
        OnboardingSchrittKey.MANDAT to "SEPA-Lastschriftmandat",
        OnboardingSchrittKey.EINWILLIGUNGEN to "Einwilligungen",
        OnboardingSchrittKey.TENNIS to "Tennis",
        OnboardingSchrittKey.EINSTELLUNGEN to "Benachrichtigungen",
    )

    /** Titel eines Schluessels; unbekannt bleibt der Schluessel selbst. */
    fun titel(schluessel: String): String = OnboardingSchrittKey.aus(schluessel)?.let { titel[it] } ?: schluessel

    /** Die Schritte der Datenbank in ihrer Reihenfolge, mit Titel (onboardingSchritte). */
    fun onboardingSchritte(stand: List<Triple<String, Boolean, Boolean>>): List<OnboardingSchritt> =
        stand.map { (schluessel, pflicht, erledigt) -> OnboardingSchritt(schluessel, pflicht, erledigt, titel(schluessel)) }

    /** Der erste Schritt mit Pflicht, der nicht erledigt ist, oder null. */
    // ---- Kind wartet auf sein Elternteil (TCM-111) --------------------------

    /**
     * Die Funktionen aus der Einstellung minderjaehrige.erlaubt, die ein Kind
     * braucht, um sein Onboarding selbst zu erledigen (private.darf_selbst):
     * daten_aendern fuer Stammdaten, Notfallkontakt und Abschliessen,
     * einwilligungen fuer die Rechtstexte.
     */
    const val FUNKTION_DATEN = "daten_aendern"
    const val FUNKTION_RECHTSTEXTE = "einwilligungen"

    /**
     * Wartet die angemeldete Person im Onboarding auf ihr Elternteil?
     * Portierung von wartetAufElternteil (packages/core/src/onboarding.ts,
     * TCM-111): ja, wenn sie ihr eigenes Onboarding sieht (personId ist die
     * angemeldete Person, kein vertretenes Kind), minderjaehrig ist, das
     * Onboarding offen ist und minderjaehrige.erlaubt daten_aendern nicht
     * enthaelt, oder Rechtstexte offen sind und einwilligungen fehlt. Dann
     * zeigt der Assistent statt der Schritte ELTERNTEIL_TITEL mit
     * ELTERNTEIL_PRUEFEN und "Abmelden".
     *
     * `erlaubt` ist der Wert der Einstellung; nicht lesbar heisst leer, so
     * wie die Datenbank ohne Eintrag entscheidet.
     */
    fun wartetAufElternteil(o: MeinOnboarding, angemeldetePersonId: String?, erlaubt: List<String>): Boolean {
        if (angemeldetePersonId == null || o.personId != angemeldetePersonId) return false
        if (!o.minderjaehrig || o.abgeschlossenAm != null) return false
        if (FUNKTION_DATEN !in erlaubt) return true
        return o.offeneRechtstexte.isNotEmpty() && FUNKTION_RECHTSTEXTE !in erlaubt
    }

    const val ELTERNTEIL_TITEL = "Dein Elternteil richtet dein Konto ein"
    const val ELTERNTEIL_TEXT =
        "Deine Daten und die Zustimmung zu den Vereinsregeln gibt dein Elternteil in seinem Konto unter Familie an. " +
            "Sobald das erledigt ist, kannst du loslegen."
    const val ELTERNTEIL_PRUEFEN = "Noch einmal prüfen"
    const val ELTERNTEIL_NOCH_OFFEN = "Dein Konto ist noch nicht eingerichtet."

    fun naechsterPflichtschritt(o: MeinOnboarding): OnboardingSchritt? = o.schritte.firstOrNull { it.pflicht && !it.erledigt }

    /** Je Wort aus private.fehlende_stammdaten (FEHLENDE_STAMMDATEN). */
    val fehlendeStammdatenTexte: Map<String, Pair<String, List<String>>> = mapOf(
        "Geburtsdatum" to ("Geburtsdatum" to listOf("geburtsdatum")),
        "Geschlecht" to ("Geschlecht" to listOf("geschlecht")),
        "Straße" to ("Straße und Hausnummer" to listOf("strasse")),
        "PLZ" to ("Postleitzahl" to listOf("plz")),
        "Ort" to ("Ort" to listOf("ort")),
        "Telefon" to ("Telefon oder Mobilnummer" to listOf("telefon", "mobil")),
    )

    /** Was an Stammdaten fehlt, mit Bezeichnung. Ein unbekanntes Wort bleibt, ohne Feld. */
    fun fehlendeStammdaten(o: MeinOnboarding): List<FehlendesStammdatum> = o.fehlendeStammdaten.map { wort ->
        val bekannt = fehlendeStammdatenTexte[wort]
        FehlendesStammdatum(wort, bekannt?.first ?: wort, bekannt?.second ?: emptyList())
    }

    private fun schrittLesen(o: JsonObject): OnboardingSchritt {
        val schluessel = Leser.text(o["schluessel"])
        return OnboardingSchritt(schluessel, Leser.wahr(o["pflicht"]), Leser.wahr(o["erledigt"]), titel(schluessel))
    }

    /** Antwort von mandat_vorschau() (mandatVorschauLesen). Wirft nie. */
    fun mandatVorschauLesen(json: JsonElement?): MandatVorschau {
        val o = Leser.objekt(json)
        return MandatVorschau(
            moeglich = Leser.wahr(o["moeglich"]),
            glaeubigerName = Leser.textOderNull(o["glaeubiger_name"]),
            glaeubigerId = Leser.textOderNull(o["glaeubiger_id"]),
            inhaber = Leser.text(o["inhaber"]),
            volljaehrig = Leser.wahr(o["volljaehrig"]),
            mandatstext = Leser.textOderNull(o["mandatstext"]),
        )
    }

    /** Antwort von mein_onboarding() (meinOnboardingLesen). Wirft nie. */
    fun meinOnboardingLesen(json: JsonElement?): MeinOnboarding {
        val o = Leser.objekt(json)
        return MeinOnboarding(
            personId = Leser.text(o["person_id"]),
            abgeschlossenAm = Leser.textOderNull(o["abgeschlossen_am"]),
            minderjaehrig = Leser.wahr(o["minderjaehrig"]),
            schritte = Leser.objektListe(o["schritte"], ::schrittLesen),
            fehlendeStammdaten = Leser.textListe(o["fehlende_stammdaten"]),
            offeneRechtstexte = Leser.textListe(o["offene_rechtstexte"]),
            mandatVorschau = Leser.objektOderNull(o["mandat_vorschau"])?.let(::mandatVorschauLesen),
            mailbenachrichtigung = Leser.textOderNull(o["mailbenachrichtigung"]),
            pushGeraet = Leser.wahr(o["push_geraet"]),
            personen = Leser.objektListe(o["personen"]) {
                OnboardingPerson(
                    Leser.text(it["id"]), Leser.text(it["vorname"]), Leser.text(it["nachname"]),
                    Leser.wahr(it["onboarding_offen"]),
                )
            },
        )
    }
}

/**
 * IBAN nach ISO 13616 (iban.ts). Dieselbe Pruefung gibt es als
 * Datenbankfunktion; hier nur, damit die Maske sofort reagiert.
 */
object Iban {
    /** Laenge je Land. Unvollstaendig, deckt aber ab, was im Verein vorkommt. */
    val laengen: Map<String, Int> = mapOf(
        "DE" to 22, "AT" to 20, "CH" to 21, "FR" to 27, "IT" to 27, "NL" to 18, "BE" to 16,
        "ES" to 24, "LU" to 20, "DK" to 18, "PL" to 28, "CZ" to 24, "GB" to 22, "SE" to 24,
    )

    private val form = Regex("^[A-Z]{2}[0-9]{2}[A-Z0-9]{10,30}$")

    fun normalisiert(eingabe: String): String = eingabe.filter { !it.isWhitespace() && it != '-' }.uppercase()

    fun istGueltig(eingabe: String?): Boolean {
        if (eingabe.isNullOrEmpty()) return false
        val iban = normalisiert(eingabe)
        if (!form.matches(iban)) return false
        val laenge = laengen[iban.take(2)]
        if (laenge != null && iban.length != laenge) return false

        // Modulo 97 stueckweise, Buchstaben zu Zahlen (A = 10 … Z = 35).
        var rest = 0
        for (zeichen in iban.drop(4) + iban.take(4)) {
            val wert = when (zeichen) {
                in '0'..'9' -> zeichen - '0'
                in 'A'..'Z' -> zeichen - 'A' + 10
                else -> return false
            }
            for (ziffer in wert.toString()) rest = (rest * 10 + (ziffer - '0')) % 97
        }
        return rest == 1
    }
}
