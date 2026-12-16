package de.tcmuckensturm.app.bildschirme.onboarding

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.UriHandler
import androidx.compose.ui.test.assertAll
import androidx.compose.ui.test.assertHasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isOff
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import org.junit.Assert.assertEquals
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.github.takahirom.roborazzi.captureRoboImage
import de.tcmuckensturm.app.bildschirme.konto.KontoGruppe
import de.tcmuckensturm.app.daten.Abschluss
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.Einwilligung
import de.tcmuckensturm.app.daten.MerkmalZeile
import de.tcmuckensturm.app.daten.OnboardingZustand
import de.tcmuckensturm.app.daten.Zustimmung
import de.tcmuckensturm.app.push.PushSchalterAnsicht
import de.tcmuckensturm.app.push.PushZentrale
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.kern.MandatVorschau
import de.tcmuckensturm.kern.MeinOnboarding
import de.tcmuckensturm.kern.MeinProfil
import de.tcmuckensturm.kern.Onboarding
import de.tcmuckensturm.kern.OnboardingSchritt
import de.tcmuckensturm.kern.OnboardingSchrittKey
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Beispieldaten fuer die Bildschirmfotos und die Tests - kein Netz. */
object OnboardingBeispiel {
    /** Die Schritte, wie mein_onboarding sie liefert: Schluessel, Pflicht, erledigt. */
    fun schritte(vararg s: Triple<String, Boolean, Boolean>): List<OnboardingSchritt> = Onboarding.onboardingSchritte(s.toList())

    /** Kian, 12; Passwort gesetzt, sonst alles offen. Notfallkontakt und Mandat sind Pflicht. */
    val kind = OnboardingZustand(
        onboarding = MeinOnboarding(
            personId = "kian",
            minderjaehrig = true,
            schritte = schritte(
                Triple("passwort", true, true),
                Triple("stammdaten", true, false),
                Triple("rechtliches", true, false),
                Triple("notfallkontakt", true, false),
                Triple("mandat", true, false),
                Triple("einwilligungen", false, false),
                Triple("tennis", false, false),
                Triple("einstellungen", false, false),
            ),
            mandatVorschau = MandatVorschau(
                moeglich = true,
                glaeubigerName = "TC Muckensturm e.V.",
                glaeubigerId = "DE98ZZZ09999999999",
                inhaber = "Eva Neumitglied",
                volljaehrig = true,
                mandatstext = "Ich ermächtige den TC Muckensturm e.V., Zahlungen von meinem Konto mittels Lastschrift einzuziehen.",
            ),
        ),
        profil = MeinProfil(
            id = "kian", vorname = "Kian", nachname = "Neumitglied", geburtsdatum = "2014-09-19", geschlecht = "maennlich",
            mobil = "0170 1234567", strasse = "Hauptstr. 1", plz = "70372", ort = "Stuttgart", email = "kind@tcm.local",
            minderjaehrig = true,
        ),
        dokumente = listOf(
            Zustimmung("satzung", "Satzung", 1),
            Zustimmung("beitragsordnung", "Beitragsordnung", 1),
            Zustimmung("datenschutz", "Datenschutzerklärung", 1),
        ),
        merkmale = listOf(
            Einwilligung("foto", "Fotos und Veröffentlichung", "Darf die Person auf Fotos erscheinen?", gesetzt = false, darfIch = true),
        ),
        mailOptionen = listOf("alle", "wichtige", "keine").map { MerkmalZeile.Option(it) },
    )

    /**
     * Kian, wie die Datenbank ihn seit Teil 21 (S8) liefert: als minderjaehrige
     * Person ohne den Schritt `mandat`, fuer ihn zahlt der Elternteil.
     */
    val kindOhneMandat = kind.copy(
        onboarding = kind.onboarding.copy(
            schritte = schritte(
                Triple("passwort", true, true),
                Triple("stammdaten", true, false),
                Triple("rechtliches", true, false),
                Triple("notfallkontakt", true, false),
                Triple("einwilligungen", false, false),
                Triple("tennis", false, false),
                Triple("einstellungen", false, false),
            ),
            mandatVorschau = null,
        ),
    )

    /** Nora, erwachsen: Stammdaten und Satzung erledigt, der Notfallkontakt freiwillig. */
    val erwachsen = kind.copy(
        onboarding = kind.onboarding.copy(
            personId = "nora",
            minderjaehrig = false,
            schritte = schritte(
                Triple("passwort", true, true),
                Triple("stammdaten", true, true),
                Triple("rechtliches", true, true),
                Triple("notfallkontakt", false, false),
                Triple("mandat", true, false),
                Triple("einwilligungen", false, false),
                Triple("tennis", false, false),
                Triple("einstellungen", false, false),
            ),
            mailbenachrichtigung = "alle",
            mandatVorschau = kind.onboarding.mandatVorschau?.copy(inhaber = "Nora Neumitglied"),
        ),
        profil = kind.profil.copy(
            id = "nora", vorname = "Nora", geburtsdatum = "1992-09-19", geschlecht = "weiblich", telefon = "0711 123456",
            minderjaehrig = false,
        ),
        dokumente = kind.dokumente.mapIndexed { i, d -> if (i == 0) d.copy(offen = false, zugestimmtAm = "2026-10-29T10:00:00Z") else d },
    )

    /** Ein Schritt mehr erledigt, wie nach dem Speichern neu gelesen. */
    fun erledigt(z: OnboardingZustand, vararg keys: OnboardingSchrittKey): OnboardingZustand =
        z.copy(onboarding = z.onboarding.copy(schritte = z.onboarding.schritte.map { if (it.key in keys) it.copy(erledigt = true) else it }))

    val aktionen = object : OnboardingAktionen {
        override suspend fun laden(): OnboardingZustand? = kind
        override suspend fun schliesseAb() = Abschluss(Ergebnis.erfolg("Dein Konto ist freigeschaltet."))
        override suspend fun speichereStammdaten(werte: Map<String, String>) = Ergebnis.erfolg("")
        override suspend fun akzeptiereDokumente(codes: List<String>) = Ergebnis.erfolg("")
        override suspend fun speichereNotfallkontakt(name: String, telefon: String, beziehung: String) = Ergebnis.erfolg("")
        override suspend fun erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Boolean) = Ergebnis.erfolg("")
        override suspend fun speichereTennis(lk: String, nuligaId: String) = Ergebnis.erfolg("")
        override suspend fun setzeMerkmal(code: String, option: String) = Ergebnis.erfolg("")
        override suspend fun entferneMerkmal(code: String) = Ergebnis.erfolg("")
        override suspend fun passwortSpeichern(neu: String): String? = null
    }
}

/**
 * Bildschirmfotos des Onboardings ohne Geraet (Robolectric + Roborazzi), je
 * Schritt, hell und dunkel. `./gradlew :app:recordRoborazziLokalDebug`
 * schreibt die PNGs nach apps/android/docs.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-xxhdpi")
class OnboardingBildfotoTest {
    @get:Rule val compose = createComposeRule()

    private fun foto(name: String, dunkel: Boolean, inhalt: @Composable () -> Unit) {
        compose.setContent { TcmTheme(dunkel = dunkel) { inhalt() } }
        compose.onRoot().captureRoboImage("../docs/$name.png")
    }

    @Composable
    private fun Assistent(
        zustand: OnboardingZustand,
        schritt: OnboardingSchrittKey?,
        freigeschaltet: Boolean = false,
        hinweis: Ergebnis? = null,
        laden: OnboardingLaden = OnboardingLaden.Da(zustand),
        feiern: Boolean = false,
    ) = OnboardingAnsicht(
        stand = OnboardingStand(laden, schritt, freigeschaltet, hinweis, feiern),
        aktionen = OnboardingBeispiel.aktionen,
        weiter = { Ergebnis.erfolg("") },
        zurueck = {},
        erneut = {},
        webLink = { "https://dev.tennisclub-muckensturm.de$it" },
        abmelden = {},
        pushSchalter = { PushSchalterAnsicht(an = false, symbol = true, beschreibung = it) },
    )

    @Test
    fun passwort() = foto("onboarding-passwort-hell", dunkel = false) {
        val z = OnboardingBeispiel.kind
        val offen = z.copy(onboarding = z.onboarding.copy(schritte = z.onboarding.schritte.map { it.copy(erledigt = false) }))
        Assistent(offen, OnboardingSchrittKey.PASSWORT)
    }

    @Test
    @Config(qualifiers = "w412dp-h2000dp-xxhdpi")
    fun stammdatenHell() = foto("onboarding-stammdaten-hell", dunkel = false) { Assistent(OnboardingBeispiel.kind, null) }

    @Test
    fun stammdatenDunkel() = foto("onboarding-stammdaten-dunkel", dunkel = true) { Assistent(OnboardingBeispiel.kind, null) }

    @Test
    @Config(qualifiers = "w412dp-h1200dp-xxhdpi")
    fun rechtlichesHell() = foto("onboarding-rechtliches-hell", dunkel = false) {
        Assistent(OnboardingBeispiel.erwachsen, OnboardingSchrittKey.RECHTLICHES)
    }

    @Test
    @Config(qualifiers = "w412dp-h1200dp-xxhdpi")
    fun rechtlichesDunkel() = foto("onboarding-rechtliches-dunkel", dunkel = true) {
        Assistent(OnboardingBeispiel.erwachsen, OnboardingSchrittKey.RECHTLICHES)
    }

    @Test
    fun notfallkontakt() = foto("onboarding-notfall-dunkel", dunkel = true) {
        Assistent(OnboardingBeispiel.erwachsen, OnboardingSchrittKey.NOTFALLKONTAKT)
    }

    @Test
    @Config(qualifiers = "w412dp-h1400dp-xxhdpi")
    fun mandatHell() = foto("onboarding-mandat-hell", dunkel = false) { Assistent(OnboardingBeispiel.erwachsen, OnboardingSchrittKey.MANDAT) }

    @Test
    @Config(qualifiers = "w412dp-h1400dp-xxhdpi")
    fun mandatDunkel() = foto("onboarding-mandat-dunkel", dunkel = true) { Assistent(OnboardingBeispiel.erwachsen, OnboardingSchrittKey.MANDAT) }

    @Test
    fun mandatOhneGlaeubiger() = foto("onboarding-mandat-gesperrt-hell", dunkel = false) {
        val z = OnboardingBeispiel.erwachsen
        val ohne = z.copy(onboarding = z.onboarding.copy(mandatVorschau = z.mandat?.copy(moeglich = false, mandatstext = null)))
        Assistent(ohne, OnboardingSchrittKey.MANDAT)
    }

    /** Ohne Vorschau (mandat_vorschau fehlt ganz): derselbe Satz, Knopf gesperrt (Teil 22, N-d). */
    @Test
    fun mandatOhneVorschauDunkel() = foto("onboarding-mandat-gesperrt-dunkel", dunkel = true) {
        val z = OnboardingBeispiel.erwachsen
        Assistent(z.copy(onboarding = z.onboarding.copy(mandatVorschau = null)), OnboardingSchrittKey.MANDAT)
    }

    @Test
    fun einwilligungenFreigeschaltet() = foto("onboarding-einwilligungen-hell", dunkel = false) {
        Assistent(OnboardingBeispiel.erwachsen, OnboardingSchrittKey.EINWILLIGUNGEN, freigeschaltet = true)
    }

    /** Nach dem Mandat: die Seite "freigeschaltet" mit den freiwilligen Schritten. */
    @Test
    fun freigeschaltet() = foto("onboarding-freigeschaltet-hell", dunkel = false) {
        Assistent(OnboardingBeispiel.erwachsen, OnboardingSchrittKey.EINWILLIGUNGEN, freigeschaltet = true, feiern = true)
    }

    @Test
    fun tennis() = foto("onboarding-tennis-dunkel", dunkel = true) {
        Assistent(OnboardingBeispiel.erwachsen, OnboardingSchrittKey.TENNIS, freigeschaltet = true)
    }

    @Test
    fun einstellungenHell() = foto("onboarding-einstellungen-hell", dunkel = false) {
        Assistent(OnboardingBeispiel.erwachsen, OnboardingSchrittKey.EINSTELLUNGEN, freigeschaltet = true)
    }

    @Test
    fun einstellungenDunkel() = foto("onboarding-einstellungen-dunkel", dunkel = true) {
        Assistent(OnboardingBeispiel.erwachsen, OnboardingSchrittKey.EINSTELLUNGEN, freigeschaltet = true)
    }

    /**
     * TCM-112: Jeder Rechtstext laesst sich vor dem Zustimmen oeffnen, ueber
     * einen eigenen Knopf je Text. Er schaltet den Haken nicht.
     */
    @Test
    @Config(qualifiers = "w412dp-h1200dp-xxhdpi")
    fun rechtstexteLassenSichOeffnen() {
        val geoeffnet = mutableListOf<String>()
        val links = object : UriHandler {
            override fun openUri(uri: String) {
                geoeffnet += uri
            }
        }
        compose.setContent {
            TcmTheme(dunkel = false) {
                CompositionLocalProvider(LocalUriHandler provides links) {
                    Assistent(OnboardingBeispiel.erwachsen, OnboardingSchrittKey.RECHTLICHES)
                }
            }
        }
        for (titel in listOf("Satzung", "Beitragsordnung", "Datenschutzerklärung")) {
            compose.onNodeWithContentDescription("$titel lesen").assertHasClickAction().performClick()
        }
        assertEquals(
            listOf("satzung", "beitragsordnung", "datenschutz").map { "https://dev.tennisclub-muckensturm.de/$it" },
            geoeffnet,
        )
        // Lesen setzt keinen Haken (die Satzung ist im Beispiel schon zugestimmt und gesperrt).
        compose.onAllNodes(isToggleable() and isEnabled()).assertAll(isOff())
    }

    /** Einen Text, den das Web nicht kennt, gibt es dort nicht zu lesen: kein Knopf, sonst eine 404-Seite (wie RECHTSTEXT_PFAD im Web). */
    @Test
    fun unbekannterRechtstextOhneLesen() {
        val zustand = OnboardingBeispiel.erwachsen.copy(
            dokumente = OnboardingBeispiel.erwachsen.dokumente + Zustimmung("hausordnung", "Hausordnung", 1),
        )
        compose.setContent {
            TcmTheme(dunkel = false) { Assistent(zustand, OnboardingSchrittKey.RECHTLICHES) }
        }
        compose.onNodeWithText("Ich akzeptiere die Hausordnung.").assertExists()
        compose.onNodeWithContentDescription("Hausordnung lesen").assertDoesNotExist()
        compose.onNodeWithContentDescription("Satzung lesen").assertExists()
    }

    /** TCM-111: Ein Kind, das auf sein Elternteil wartet, sieht den Hinweis statt des Formulars. */
    @Test
    fun kindWartetAufElternteil() {
        foto("onboarding-elternteil-richtet-ein-hell", dunkel = false) {
            Assistent(OnboardingBeispiel.kind.copy(wartetAufElternteil = true), null)
        }
        compose.onNodeWithText("${Onboarding.ELTERNTEIL_TITEL}.").assertExists()
        compose.onNodeWithText(Onboarding.ELTERNTEIL_PRUEFEN).assertHasClickAction()
        compose.onNodeWithText("Abmelden").assertHasClickAction()
        compose.onNodeWithText("Vorname").assertDoesNotExist()
        compose.onNodeWithText("Weiter").assertDoesNotExist()
    }

    @Test
    fun kindWartetAufElternteilNochOffenDunkel() = foto("onboarding-elternteil-richtet-ein-dunkel", dunkel = true) {
        OnboardingAnsicht(
            stand = OnboardingStand(OnboardingLaden.Da(OnboardingBeispiel.kind.copy(wartetAufElternteil = true)), nochOffen = true),
            aktionen = OnboardingBeispiel.aktionen,
            weiter = { Ergebnis.erfolg("") },
            zurueck = {},
            erneut = {},
            webLink = { "https://dev.tennisclub-muckensturm.de$it" },
            abmelden = {},
            pushSchalter = {},
        )
    }

    /** Das Passwort setzt das Kind selbst; erst danach der Hinweis (wie im Web). */
    @Test
    fun kindWartetSetztZuerstSeinPasswort() {
        val z = OnboardingBeispiel.kind.copy(wartetAufElternteil = true)
        val offen = z.copy(onboarding = z.onboarding.copy(schritte = z.onboarding.schritte.map { it.copy(erledigt = false) }))
        compose.setContent { TcmTheme(dunkel = false) { Assistent(offen, null) } }
        compose.onNodeWithText("${Onboarding.ELTERNTEIL_TITEL}.").assertDoesNotExist()
        compose.onNode(hasText("Passwort") and isHeading()).assertExists()
    }

    @Test
    fun ladefehler() = foto("onboarding-fehler-hell", dunkel = false) {
        Assistent(OnboardingBeispiel.kind, null, laden = OnboardingLaden.Fehler("Keine Verbindung zum Server."))
    }

    /** Der Schalter im Konto: an, aus mit Fehler, ohne Firebase. */
    @Test
    @Config(qualifiers = "w412dp-h400dp-xxhdpi")
    fun pushSchalter() = foto("push-schalter-hell", dunkel = false) {
        Column(Modifier.fillMaxSize().background(TcmTheme.farben.bg).padding(Abstand.rand)) {
            KontoGruppe {
                PushSchalterAnsicht(an = true, symbol = true)
                PushSchalterAnsicht(an = false, symbol = true, meldung = PushZentrale.OHNE_ERLAUBNIS)
                PushSchalterAnsicht(an = false, symbol = true, gesperrt = true, meldung = PushZentrale.NICHT_EINGERICHTET)
            }
        }
    }
}
