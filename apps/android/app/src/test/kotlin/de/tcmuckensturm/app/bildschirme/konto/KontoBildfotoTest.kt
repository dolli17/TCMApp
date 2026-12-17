package de.tcmuckensturm.app.bildschirme.konto

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.compose.ui.Modifier
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.background
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextReplacement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import androidx.compose.ui.test.onRoot
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.github.takahirom.roborazzi.captureRoboImage
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.bildschirme.nachrichten.GlockeKnopf
import de.tcmuckensturm.app.bildschirme.NurFuerMitgliederAnsicht
import de.tcmuckensturm.app.bildschirme.NurMitglieder
import de.tcmuckensturm.app.daten.ArbeitsdienstZeile
import de.tcmuckensturm.app.daten.EigenesGetraenk
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.MerkmalZeile
import de.tcmuckensturm.app.push.PushSchalterAnsicht
import de.tcmuckensturm.app.theme.Erscheinungsbild
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.BeitragsZahler
import de.tcmuckensturm.kern.ForderungZeile
import de.tcmuckensturm.kern.IchPerson
import de.tcmuckensturm.kern.MeinBeitrag
import de.tcmuckensturm.kern.KontoLoeschen
import de.tcmuckensturm.kern.Kuendigung
import de.tcmuckensturm.kern.LaufendeLastschrift
import de.tcmuckensturm.kern.Mandat
import de.tcmuckensturm.kern.MandatVorschau
import de.tcmuckensturm.kern.Mandatregeln
import de.tcmuckensturm.kern.MeinMandat
import de.tcmuckensturm.kern.MeineMitgliedschaft
import de.tcmuckensturm.kern.MeinProfil
import de.tcmuckensturm.kern.ZahltFuer
import java.time.Instant
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Beispieldaten fuer die Bildschirmfotos - kein Netz. */
object KontoBeispiel {
    val profil = MeinProfil(
        id = "anna", vorname = "Anna", nachname = "Meier", telefon = "0711 123456", mobil = "0170 1234567",
        strasse = "Bahnhofstr. 20", plz = "71711", ort = "Murr", email = "anna.meier@example.com",
        notfallName = "Jonas Meier", notfallTelefon = "0170 7654321", notfallBeziehung = "Bruder",
        lk = "LK14,5", nuligaId = "12345678", hatZugang = true, mitglied = true,
        mitgliedschaft = MeineMitgliedschaft(nummer = "0042", beginn = "2019-04-01"),
    )

    private fun forderung(id: String, art: String, bezeichnung: String, zeitraum: String?, betrag: Int, stand: String, einzug: String? = null) =
        ForderungZeile(id, "anna", "Anna", art, zeitraum, bezeichnung, betrag, "2026-11-02", stand, null, einzug, null)

    val inhalt = KontoInhalt(
        profil = Abschnitt.Wert(profil),
        forderungen = Abschnitt.Wert(
            listOf(
                forderung("1", "beitrag", "Jahresbeitrag Erwachsene", "2026", 18000, "angekuendigt", einzug = "2026-11-02"),
                forderung("2", "getraenke", "Getränke", "September 2026", 1350, "ruecklaeufer"),
                forderung("3", "gast", "Gastgebühr", null, 500, "bezahlt"),
            ),
        ),
        getraenke = Abschnitt.Wert(
            listOf(
                EigenesGetraenk("g1", getraenkName = "Apfelschorle", menge = 2, summeCent = 500),
                EigenesGetraenk("g2", getraenkName = "Wasser", menge = 1, summeCent = 150),
                EigenesGetraenk("g3", getraenkName = "Bier", menge = 1, summeCent = 300, storniertAm = "2026-10-12T18:00:00Z"),
            ),
        ),
        dienst = Abschnitt.Wert(ArbeitsdienstZeile(jahr = 2026, soll = 10.0, ist = 6.0, fehlend = 4.0, betragCent = 4000)),
        mandat = Abschnitt.Wert(
            MeinMandat(
                mandat = Mandat("m1", "TCM-0042", "2024-03-01", "aktiv", null, "Anna Meier", "Volksbank Backnang", "4321"),
                zahltFuer = listOf(ZahltFuer("lena", "Lena", "Meier")),
            ),
        ),
        ichId = "anna",
        vorschau = Abschnitt.Wert(
            MandatVorschau(
                true, "TC Muckensturm e. V.", "DE98ZZZ09999999999", "Anna Meier", true,
                "SEPA-Lastschriftmandat\n\nIch ermächtige den TC Muckensturm e. V., Zahlungen von meinem Konto mittels Lastschrift einzuziehen.",
            ),
        ),
        merkmale = Abschnitt.Wert(
            listOf(
                MerkmalZeile(
                    code = "foto", name = "Fotos",
                    beschreibung = "Darf die Person auf Fotos der Website, in Aushängen und in der Presse erscheinen?",
                    wertart = "ja_nein", optionWert = "ja", gesetztAm = "2026-05-01T10:00:00+00:00", selbstAenderbar = true, darfIch = true,
                    einwilligung = true,
                ),
                MerkmalZeile(
                    code = "helfen", name = "Mithelfen bei", wertart = "liste", mehrfach = true,
                    optionen = listOf(MerkmalZeile.Option("fest", "Vereinsfest"), MerkmalZeile.Option("platz", "Platzpflege"), MerkmalZeile.Option("jugend", "Jugend")),
                    optionWert = "fest", optionBezeichnung = "Vereinsfest", gesetztAm = "2026-05-01", selbstAenderbar = true, darfIch = true,
                ),
                MerkmalZeile(
                    code = "ehrung", name = "Ehrung", wertart = "text", textwert = "25 Jahre", gesetztAm = "2020-01-01",
                    selbstAenderbar = true, darfIch = false,
                ),
            ),
        ),
    )

    /** Ein Fehler je Abschnitt: was geladen wurde, bleibt stehen. */
    val mitFehlern = inhalt.copy(
        forderungen = Abschnitt.Fehler("Keine Verbindung zum Server."),
        dienst = Abschnitt.Fehler("Keine Verbindung zum Server."),
    )

    val aktionen = object : KontoAktionen {
        override suspend fun speichereProfil(neu: Map<String, String>, alt: Map<String, String>) = Ergebnis.erfolg("Gespeichert.")
        override suspend fun speichereTennis(lk: String, nuligaId: String) = Ergebnis.erfolg("Gespeichert.")
        override suspend fun setzeMerkmal(code: String, option: String?, text: String?) = Ergebnis.erfolg("Gespeichert.")
        override suspend fun entferneMerkmal(code: String, option: String?) = Ergebnis.erfolg("Entfernt.")
        override suspend fun erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Boolean) = Ergebnis.erfolg("Das Mandat ist erteilt.")
        override suspend fun passwortSpeichern(neu: String): String? = null
        override suspend fun kuendigen(grund: String?) = Ergebnis.erfolg(Kuendigung.EINGEREICHT)
        override suspend fun kuendigungZuruecknehmen() = Ergebnis.erfolg(Kuendigung.ZURUECKGENOMMEN)
        override suspend fun loeschHindernisse(): List<String> = emptyList()
        override suspend fun kontoLoeschen(bestaetigung: String, nachname: String) = Ergebnis.erfolg(KontoLoeschen.GELOESCHT)
    }

    /** Gewaehlt ist Ben: das Konto zeigt seine Daten, ohne Posten und ohne Mitgliedschaft. */
    val fuerBen = inhalt.copy(
        profil = Abschnitt.Wert(
            profil.copy(
                id = "ben", vorname = "Ben", email = null, mobil = null, lk = null, nuligaId = null,
                hatZugang = false, minderjaehrig = true, mitglied = false, mitgliedschaft = null,
            ),
        ),
        forderungen = Abschnitt.Wert(emptyList()),
        getraenke = Abschnitt.Wert(emptyList()),
        dienst = Abschnitt.Wert(null),
    )

    /** Ben hat einen eigenen Zugang: Anna kann ihn pausieren (Teil 22, N-a). */
    val benMitZugang = fuerBen.copy(
        profil = Abschnitt.Wert((fuerBen.profil as Abschnitt.Wert).wert!!.copy(hatZugang = true)),
        kind = IchPerson("ben", "Ben", "Meier", minderjaehrig = true, mitglied = false, art = "vertretung"),
        abrechnungAndere = true,
    )

    /** Die Abrechnung von Ben: Anna zahlt, mit Mandat (Teil 22, N-c). */
    val benAbrechnung = fuerBen.copy(
        abrechnungAndere = true,
        beitrag = Abschnitt.Wert(MeinBeitrag("ben", zahler = BeitragsZahler("anna", "Anna", "Meier", selbst = false, hatMandat = true))),
    )

    /** Ohne Mandat: die Karte "Offen" ist rot und fuehrt zum Mandat (TCM-123). */
    val ohneMandat = inhalt.copy(mandat = Abschnitt.Wert(MeinMandat(mandat = null, brauchtMandat = true)))

    /** Das Mandat ist gewechselt, ein Einzug laeuft noch ueber das alte. */
    val mandatGewechselt = inhalt.copy(
        mandat = Abschnitt.Wert(
            MeinMandat(
                mandat = Mandat("m2", "TCM-0077", "2026-10-29", "aktiv", null, "Anna Meier", "Volksbank Backnang", "8888"),
                laufendeLastschriften = listOf(LaufendeLastschrift("2026-11-02", 18000, "m1", "4321")),
            ),
        ),
    )

    /** Vor dem Wechsel: ein Einzug laeuft ueber das bisherige Mandat. */
    val vorWechsel = inhalt.copy(
        mandat = Abschnitt.Wert(
            inhalt.mandat.wert!!.copy(laufendeLastschriften = listOf(LaufendeLastschrift("2026-11-02", 18000, "m1", "4321"))),
        ),
    )

    /** Z-n (Teil 23): Bens Abrechnung mit Posten; Anna zahlt, der Satz zum Einzug ueber "dein" Mandat entfaellt. */
    val benMitPosten = benAbrechnung.copy(forderungen = inhalt.forderungen, getraenke = inhalt.getraenke)

    /** Z-m (Teil 23): das eigene Mandat ist widerrufen - es steht mit seiner Marke da. */
    val mandatWiderrufen = inhalt.copy(
        mandat = Abschnitt.Wert(
            MeinMandat(mandat = Mandat("m1", "TCM-0042", "2024-03-01", "widerrufen", "2026-11-15", "Anna Meier", "Volksbank Backnang", "4321"), brauchtMandat = true),
        ),
    )

    /** Anna zahlt fuer Lena und handelt fuer Ben; Ben ist kein Mitglied. */
    val familie = listOf(
        FamilienEintrag("ben", "Ben Meier", nurAbrechnung = false),
        FamilienEintrag("lena", "Lena Meier", nurAbrechnung = true),
    )

    val jetzt: Instant = Instant.parse("2026-10-30T10:00:00Z")
}

/**
 * Bildschirmfotos des Kontos ohne Geraet (Robolectric + Roborazzi), hell und
 * dunkel. Die Blaetter zeichnet der Test ohne das Bottom Sheet drumherum
 * (es oeffnet ein eigenes Fenster, das onRoot nicht sieht).
 * `./gradlew :app:recordRoborazziLokalDebug` schreibt die PNGs nach apps/android/docs.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-xxhdpi")
class KontoBildfotoTest {
    @get:Rule val compose = createComposeRule()

    private fun foto(name: String, dunkel: Boolean, inhalt: @Composable () -> Unit) {
        compose.setContent { TcmTheme(dunkel = dunkel) { inhalt() } }
        compose.onRoot().captureRoboImage("../docs/$name.png")
    }

    @Composable
    private fun Seite(
        inhalt: KontoInhalt = KontoBeispiel.inhalt,
        erscheinungsbild: Erscheinungsbild = Erscheinungsbild.SYSTEM,
        seite: KontoSeite = KontoSeite.START,
        wege: KontoWege = KontoWege(),
        oeffnen: (KontoBlatt) -> Unit = {},
        abmelden: () -> Unit = {},
        waehlen: (Erscheinungsbild) -> Unit = {},
        kopf: @Composable () -> Unit = {},
        familie: List<FamilienEintrag> = emptyList(),
        eigenes: Boolean = true,
        abrechnungTitel: String = "Abrechnung",
    ) =
        KontoAnsicht(
            zustand = KontoZustand(inhalt = inhalt, laedt = false),
            erscheinungsbild = erscheinungsbild,
            datenschutz = "https://dev.tennisclub-muckensturm.de/datenschutz",
            impressum = "https://dev.tennisclub-muckensturm.de/impressum",
            oeffnen = oeffnen,
            erneut = {},
            erscheinungsbildWaehlen = waehlen,
            link = {},
            abmelden = abmelden,
            glocke = { GlockeKnopf(2) {} },
            push = { PushSchalterAnsicht(an = true, beschreibung = PUSH_BESCHREIBUNG) },
            jetzt = KontoBeispiel.jetzt,
            seite = seite,
            wege = wege,
            kopf = kopf,
            familie = familie,
            eigenes = eigenes,
            abrechnungTitel = abrechnungTitel,
        )

    @Composable
    private fun Blatt(art: KontoBlatt, inhalt: KontoInhalt = KontoBeispiel.inhalt, zu: () -> Unit = {}, zuMandat: (() -> Unit)? = {}) =
        KontoBlattInhalt(art, inhalt, "anna.meier@example.com", KontoBeispiel.aktionen, zu, {}, {}, {}, zuMandat)

    @Test
    fun kontoHell() = foto("konto-hell", dunkel = false) { Seite() }

    @Test
    fun kontoDunkel() = foto("konto-dunkel", dunkel = true) { Seite(erscheinungsbild = Erscheinungsbild.DUNKEL) }

    /** Schrift 200 %: Profilkopf, Abrechnung und Einstellungen ohne abgeschnittene Texte. */
    @Test
    @Config(qualifiers = "w412dp-h3600dp-xxhdpi", fontScale = 2f)
    fun kontoSchrift200() = foto("konto-schrift-200", dunkel = false) { Seite() }

    @Test
    @Config(qualifiers = "w412dp-h2200dp-xxhdpi")
    fun kontoGanzHell() = foto("konto-ganz-hell", dunkel = false) { Seite() }

    @Test
    @Config(qualifiers = "w412dp-h2200dp-xxhdpi")
    fun kontoGanzDunkel() = foto("konto-ganz-dunkel", dunkel = true) { Seite(erscheinungsbild = Erscheinungsbild.DUNKEL) }

    @Test
    fun kontoMitFehlern() = foto("konto-fehler", dunkel = false) { Seite(KontoBeispiel.mitFehlern) }

    // ---- iOS-Stil (TCM-43): Unterseiten ----

    @Test
    fun einstellungenHell() = foto("konto-einstellungen-hell", dunkel = false) { Seite(seite = KontoSeite.EINSTELLUNGEN) }

    @Test
    fun einstellungenDunkel() = foto("konto-einstellungen-dunkel", dunkel = true) {
        Seite(seite = KontoSeite.EINSTELLUNGEN, erscheinungsbild = Erscheinungsbild.DUNKEL)
    }

    @Test
    fun abrechnungHell() = foto("konto-abrechnung-hell", dunkel = false) { Seite(seite = KontoSeite.ABRECHNUNG) }

    @Test
    fun abrechnungDunkel() = foto("konto-abrechnung-dunkel", dunkel = true) { Seite(seite = KontoSeite.ABRECHNUNG) }

    // ---- Teil 22: Zugang pausieren, Zahler, ohne Mandat ----

    @Test
    @Config(qualifiers = "w412dp-h1600dp-xxhdpi")
    fun zugangPausierenHell() = foto("konto-zugang-kind-hell", dunkel = false) { Seite(KontoBeispiel.benMitZugang) }

    @Test
    @Config(qualifiers = "w412dp-h1600dp-xxhdpi")
    fun zugangPausierenDunkel() = foto("konto-zugang-kind-dunkel", dunkel = true) { Seite(KontoBeispiel.benMitZugang, Erscheinungsbild.DUNKEL) }

    /** Der Schalter ruft zugangPausieren; ohne Kind gibt es ihn nicht. */
    @Test
    @Config(qualifiers = "w412dp-h1600dp-xxhdpi")
    fun zugangPausierenSchalter() {
        val geschaltet = mutableListOf<Boolean>()
        compose.setContent {
            TcmTheme(dunkel = false) {
                KontoAnsicht(
                    zustand = KontoZustand(inhalt = KontoBeispiel.benMitZugang, laedt = false),
                    erscheinungsbild = Erscheinungsbild.SYSTEM, datenschutz = null, impressum = null,
                    oeffnen = {}, erneut = {}, erscheinungsbildWaehlen = {}, link = {}, abmelden = {},
                    jetzt = KontoBeispiel.jetzt,
                    zugangPausieren = { geschaltet += it },
                )
            }
        }
        compose.onNodeWithText(KontoLogik.zugangTitel("Ben"), substring = true, ignoreCase = true).assertExists()
        compose.onNodeWithText(KontoLogik.ZUGANG_PAUSIEREN).performClick()
        assertEquals(listOf(true), geschaltet)
    }

    @Test
    fun ohneKindKeinSchalter() {
        compose.setContent { TcmTheme(dunkel = false) { Seite(KontoBeispiel.fuerBen) } }
        compose.onNodeWithText(KontoLogik.ZUGANG_PAUSIEREN).assertDoesNotExist()
    }

    @Test
    fun abrechnungZahlerHell() = foto("konto-abrechnung-zahler-hell", dunkel = false) {
        Seite(KontoBeispiel.benAbrechnung, seite = KontoSeite.ABRECHNUNG)
    }

    @Test
    fun abrechnungZahlerDunkel() = foto("konto-abrechnung-zahler-dunkel", dunkel = true) {
        Seite(KontoBeispiel.benAbrechnung, seite = KontoSeite.ABRECHNUNG)
    }

    @Test
    fun abrechnungZeigtZahler() {
        compose.setContent { TcmTheme(dunkel = false) { Seite(KontoBeispiel.benAbrechnung, seite = KontoSeite.ABRECHNUNG) } }
        compose.onNodeWithText("Zahlt Anna Meier · Mandat aktiv").assertExists()
    }

    /** Z-n (Teil 23): zahlt jemand anderes, entfaellt der Satz zum Einzug ueber "dein" Mandat. */
    @Test
    fun abrechnungFremderZahlerOhneEinzugSatz() {
        compose.setContent { TcmTheme(dunkel = false) { Seite(KontoBeispiel.benMitPosten, seite = KontoSeite.ABRECHNUNG) } }
        compose.onNodeWithText("Der Einzug läuft über dein SEPA-Mandat.", substring = true).assertDoesNotExist()
        compose.onNodeWithText("Die Getränke des laufenden Monats kommen mit dem nächsten Einzug.").assertExists()
    }

    @Test
    fun abrechnungZahlerPostenHell() = foto("konto-abrechnung-zahler-posten-hell", dunkel = false) {
        Seite(KontoBeispiel.benMitPosten, seite = KontoSeite.ABRECHNUNG)
    }

    @Test
    fun abrechnungZahlerPostenDunkel() = foto("konto-abrechnung-zahler-posten-dunkel", dunkel = true) {
        Seite(KontoBeispiel.benMitPosten, seite = KontoSeite.ABRECHNUNG)
    }

    @Test
    fun abrechnungEigenesMandatMitEinzugSatz() {
        compose.setContent { TcmTheme(dunkel = false) { Seite(seite = KontoSeite.ABRECHNUNG) } }
        compose.onNodeWithText("Der Einzug läuft über dein SEPA-Mandat.", substring = true).assertExists()
    }

    /** Z-m (Teil 23): widerrufenes Mandat mit Marke statt "Noch kein Mandat". */
    @Test
    fun bankMandatWiderrufenHell() = foto("konto-bank-widerrufen-hell", dunkel = false) { Blatt(KontoBlatt.BANK, KontoBeispiel.mandatWiderrufen) }

    @Test
    fun bankMandatWiderrufenDunkel() = foto("konto-bank-widerrufen-dunkel", dunkel = true) { Blatt(KontoBlatt.BANK, KontoBeispiel.mandatWiderrufen) }

    @Test
    fun bankMandatWiderrufenZeigtMarke() {
        compose.setContent { TcmTheme(dunkel = false) { Blatt(KontoBlatt.BANK, KontoBeispiel.mandatWiderrufen) } }
        compose.onNodeWithText("Mandat widerrufen").assertExists()
        compose.onNodeWithText("15.11.2026").assertExists()
        compose.onNodeWithText(KontoLogik.MANDAT_FEHLT, substring = true).assertDoesNotExist()
    }

    @Test
    fun abrechnungMandatWiderrufen() {
        compose.setContent { TcmTheme(dunkel = false) { Seite(KontoBeispiel.mandatWiderrufen, seite = KontoSeite.ABRECHNUNG) } }
        compose.onNodeWithText("Mandat widerrufen · IBAN •••• 4321").assertExists()
        compose.onNodeWithText("Der Einzug läuft über dein SEPA-Mandat.", substring = true).assertDoesNotExist()
    }

    @Test
    fun abrechnungWiderrufenHell() = foto("konto-abrechnung-widerrufen-hell", dunkel = false) {
        Seite(KontoBeispiel.mandatWiderrufen, seite = KontoSeite.ABRECHNUNG)
    }

    @Test
    fun abrechnungWiderrufenDunkel() = foto("konto-abrechnung-widerrufen-dunkel", dunkel = true) {
        Seite(KontoBeispiel.mandatWiderrufen, seite = KontoSeite.ABRECHNUNG)
    }

    @Test
    fun bankOhneMandatHell() = foto("konto-bank-ohne-mandat-hell", dunkel = false) { Blatt(KontoBlatt.BANK, KontoBeispiel.ohneMandat) }

    @Test
    fun bankOhneMandatDunkel() = foto("konto-bank-ohne-mandat-dunkel", dunkel = true) { Blatt(KontoBlatt.BANK, KontoBeispiel.ohneMandat) }

    @Test
    fun ohneMandatSatz() {
        compose.setContent { TcmTheme(dunkel = false) { Blatt(KontoBlatt.BANK, KontoBeispiel.ohneMandat) } }
        compose.onNodeWithText(KontoLogik.MANDAT_FEHLT, substring = true).assertExists()
        compose.onNodeWithText("Gläubiger", substring = true).assertDoesNotExist()
    }

    /** TCM-123: ohne Mandat ist die Karte rot, sagt warum und fuehrt zum Mandat; ueberwiesen wird nicht. */
    @Test
    fun ohneMandatHell() = foto("konto-ohne-mandat-hell", dunkel = false) { Seite(KontoBeispiel.ohneMandat) }

    @Test
    fun ohneMandatDunkel() = foto("konto-ohne-mandat-dunkel", dunkel = true) { Seite(KontoBeispiel.ohneMandat, Erscheinungsbild.DUNKEL) }

    @Test
    fun abrechnungOhneMandatHell() = foto("konto-abrechnung-ohne-mandat-hell", dunkel = false) {
        Seite(KontoBeispiel.ohneMandat, seite = KontoSeite.ABRECHNUNG)
    }

    @Test
    fun abrechnungOhneMandatDunkel() = foto("konto-abrechnung-ohne-mandat-dunkel", dunkel = true) {
        Seite(KontoBeispiel.ohneMandat, seite = KontoSeite.ABRECHNUNG)
    }

    @Test
    fun mandatWechselnHell() = foto("konto-mandat-wechseln-hell", dunkel = false) { Blatt(KontoBlatt.MANDAT, KontoBeispiel.vorWechsel) }

    @Test
    fun mandatWechselnDunkel() = foto("konto-mandat-wechseln-dunkel", dunkel = true) { Blatt(KontoBlatt.MANDAT, KontoBeispiel.vorWechsel) }

    @Test
    fun bankNachWechselHell() = foto("konto-bank-gewechselt-hell", dunkel = false) { Blatt(KontoBlatt.BANK, KontoBeispiel.mandatGewechselt) }

    @Test
    fun roteKarteFuehrtZumMandat() {
        var mandat = 0
        compose.setContent {
            TcmTheme(dunkel = false) { Seite(KontoBeispiel.ohneMandat, wege = KontoWege(zuMandat = { mandat++ })) }
        }
        compose.onNodeWithText(Mandatregeln.KEIN_MANDAT, substring = true).assertExists()
        compose.onNodeWithText("überweis", substring = true, ignoreCase = true).assertDoesNotExist()
        compose.onNodeWithText(Mandatregeln.HINZUFUEGEN).performClick()
        assertEquals(1, mandat)
    }

    @Test
    fun bankseiteFuehrtZumFormular() {
        var mandat = 0
        compose.setContent { TcmTheme(dunkel = false) { Blatt(KontoBlatt.BANK, zuMandat = { mandat++ }) } }
        compose.onNodeWithText(Mandatregeln.WECHSELN).performClick()
        assertEquals(1, mandat)
    }

    @Test
    fun bankImKontoDesKindesOhneKnopf() {
        compose.setContent { TcmTheme(dunkel = false) { Blatt(KontoBlatt.BANK, zuMandat = null) } }
        compose.onNodeWithText(Mandatregeln.WECHSELN).assertDoesNotExist()
        compose.onNodeWithText(KontoLogik.MANDAT_EIGENES).assertExists()
    }

    @Test
    fun wechselNenntLaufendeEinzuege() {
        compose.setContent { TcmTheme(dunkel = false) { Blatt(KontoBlatt.MANDAT, KontoBeispiel.vorWechsel) } }
        compose.onNodeWithText("Laufende Einzüge werden noch über dein bisheriges Mandat abgerechnet", substring = true).assertExists()
        compose.onNodeWithText(KontoLogik.MANDAT_ERSETZT).assertExists()
        // Erst mit IBAN und Zustimmung.
        compose.onNode(hasText(Mandatregeln.WECHSELN) and hasClickAction()).assertIsNotEnabled()
    }

    /** Reihenfolge wie in iOS; Profilzeile, Abrechnung und Arbeitsdienst fuehren weiter. */
    /** Wie in iOS: Name, Offenes, Persönlich, Datenschutz und Impressum, Abmelden, abgesetzt die Kündigung. */
    @Test
    @Config(qualifiers = "w412dp-h1600dp-xxhdpi")
    fun kontoGliederung() {
        val wege = mutableListOf<String>()
        val blaetter = mutableListOf<KontoBlatt>()
        var abgemeldet = 0
        compose.setContent {
            TcmTheme(dunkel = false) {
                Seite(
                    oeffnen = { blaetter += it },
                    abmelden = { abgemeldet++ },
                    wege = KontoWege(
                        zuEinstellungen = { wege += "einstellungen" },
                        zuAbrechnung = { wege += "abrechnung" },
                    ),
                )
            }
        }
        val name = compose.onNode(hasContentDescription("Anna Meier", substring = true)).fetchSemanticsNode().boundsInRoot.top
        val reihe = listOf(name) + listOf("Offen ·", "PERSÖNLICH", "Datenschutz", "Impressum", "Abmelden", Kuendigung.TITEL).map(::oben)
        assertEquals(reihe.sorted(), reihe)
        // Der Name fuehrt zu Meine Daten, "Abrechnung ansehen" zu den Posten.
        compose.onNode(hasContentDescription("Anna Meier", substring = true)).performClick()
        compose.onNodeWithText("Abrechnung ansehen").performClick()
        compose.onNodeWithText("Notfallkontakt").performClick()
        compose.onNodeWithText("Einstellungen").performClick()
        assertEquals(listOf("abrechnung", "einstellungen"), wege)
        // Abmelden fragt erst nach (U28), die Kuendigung oeffnet ihr Blatt.
        compose.onNode(hasText("Abmelden")).performClick()
        assertEquals(1, abgemeldet)
        compose.onNode(hasText(Kuendigung.TITEL)).performClick()
        assertEquals(listOf(KontoBlatt.DATEN, KontoBlatt.NOTFALL, KontoBlatt.LOESCHEN), blaetter)
    }

    /** Einstellungen: Erscheinungsbild als Vorschau, darunter Mitteilungen und Passwort. */
    @Test
    @Config(qualifiers = "w412dp-h1600dp-xxhdpi")
    fun einstellungenGliederung() {
        val blaetter = mutableListOf<KontoBlatt>()
        val gewaehlt = mutableListOf<Erscheinungsbild>()
        compose.setContent {
            TcmTheme(dunkel = false) {
                Seite(seite = KontoSeite.EINSTELLUNGEN, oeffnen = { blaetter += it }, waehlen = { gewaehlt += it })
            }
        }
        assertTrue(oben("Erscheinungsbild") < oben("Mitteilungen"))
        assertTrue(oben("Mitteilungen") < oben("Passwort ändern"))
        compose.onNode(hasContentDescription("Erscheinungsbild Dunkel")).performClick()
        compose.onNodeWithText("Passwort ändern").performClick()
        assertEquals(listOf(Erscheinungsbild.DUNKEL), gewaehlt)
        assertEquals(listOf(KontoBlatt.PASSWORT), blaetter)
    }

    /** Mit Aenderungen geht Zurueck nicht einfach zu: erst kommt "Änderungen verwerfen?". */
    @Test
    fun formularFragtVorDemVerwerfen() {
        var zu = 0
        compose.setContent { TcmTheme(dunkel = false) { Blatt(KontoBlatt.NOTFALL, zu = { zu++ }) } }
        compose.onNode(hasContentDescription("Zurück")).performClick()
        assertEquals(1, zu)
        compose.onNode(hasText("Jonas Meier")).performTextReplacement("Max Mustermann")
        compose.onNode(hasContentDescription("Zurück")).performClick()
        assertEquals(1, zu)
    }

    private fun oben(text: String) = compose.onNode(hasText(text, substring = true)).fetchSemanticsNode().boundsInRoot.top

    @Test
    fun kontoLaedt() = foto("konto-laedt", dunkel = false) {
        KontoAnsicht(KontoZustand(), Erscheinungsbild.SYSTEM, null, null, {}, {}, {}, {}, {})
    }

    @Test
    fun meineDatenHell() = foto("konto-daten-hell", dunkel = false) { Blatt(KontoBlatt.DATEN) }

    @Test
    fun meineDatenDunkel() = foto("konto-daten-dunkel", dunkel = true) { Blatt(KontoBlatt.DATEN) }

    @Test
    fun notfallkontakt() = foto("konto-notfall-hell", dunkel = false) { Blatt(KontoBlatt.NOTFALL) }

    @Test
    fun tennisHell() = foto("konto-tennis-hell", dunkel = false) { Blatt(KontoBlatt.TENNIS) }

    @Test
    fun tennisDunkel() = foto("konto-tennis-dunkel", dunkel = true) { Blatt(KontoBlatt.TENNIS) }

    /** Ohne Angaben: leere Felder und der Hinweis zur LK. */
    @Test
    fun tennisLeer() = foto("konto-tennis-leer", dunkel = false) {
        Blatt(KontoBlatt.TENNIS, KontoBeispiel.inhalt.copy(profil = Abschnitt.Wert(KontoBeispiel.profil.copy(lk = null, nuligaId = null))))
    }

    @Test
    fun einwilligungenHell() = foto("konto-einwilligungen-hell", dunkel = false) { Blatt(KontoBlatt.EINWILLIGUNGEN) }

    @Test
    fun einwilligungenDunkel() = foto("konto-einwilligungen-dunkel", dunkel = true) { Blatt(KontoBlatt.EINWILLIGUNGEN) }

    @Test
    fun bankHell() = foto("konto-bank-hell", dunkel = false) { Blatt(KontoBlatt.BANK) }

    @Test
    fun bankDunkel() = foto("konto-bank-dunkel", dunkel = true) { Blatt(KontoBlatt.BANK) }

    @Test
    fun passwortHell() = foto("konto-passwort-hell", dunkel = false) { Blatt(KontoBlatt.PASSWORT) }

    @Test
    fun passwortDunkel() = foto("konto-passwort-dunkel", dunkel = true) { Blatt(KontoBlatt.PASSWORT) }

    @Test
    fun kuendigungHell() = foto("konto-kuendigung-hell", dunkel = false) { Blatt(KontoBlatt.LOESCHEN) }

    @Test
    fun kuendigungDunkel() = foto("konto-kuendigung-dunkel", dunkel = true) { Blatt(KontoBlatt.LOESCHEN) }

    // ---- Familie: eine Seite je Person statt Umschalter (Entscheidung 13.12.2026) ----

    /** Das eigene Konto mit der Gruppe „Familie“; wer nur zahlt, steht als „Nur Abrechnung“ da. */
    @Test
    @Config(qualifiers = "w412dp-h1600dp-xxhdpi")
    fun familieHell() = foto("konto-familie-hell", dunkel = false) {
        Seite(familie = KontoBeispiel.familie)
    }

    /** Das Konto von Ben: oben der Weg zurueck, kein „Abmelden“. */
    @Test
    fun familieBen() = foto("konto-familie-ben-hell", dunkel = false) {
        Seite(inhalt = KontoBeispiel.fuerBen, kopf = { ZurueckZeile("Mein Konto") {} }, eigenes = false)
    }

    @Test
    fun familieBenDunkel() = foto("konto-familie-ben-dunkel", dunkel = true) {
        Seite(
            inhalt = KontoBeispiel.fuerBen,
            erscheinungsbild = Erscheinungsbild.DUNKEL,
            kopf = { ZurueckZeile("Mein Konto") {} },
            eigenes = false,
        )
    }

    @Test
    fun familieOeffnetPerson() {
        val geoeffnet = mutableListOf<String>()
        compose.setContent {
            TcmTheme(dunkel = false) {
                Seite(familie = KontoBeispiel.familie, wege = KontoWege(zuFamilie = { geoeffnet += it.id }))
            }
        }
        compose.onNodeWithText("Ben Meier").performScrollTo().performClick()
        assertEquals(listOf("ben"), geoeffnet)
        compose.onNodeWithText("Nur Abrechnung", substring = true).assertExists()
    }

    /** Lena, fuer die man nur zahlt: die Seite heisst „Abrechnung von Lena“. */
    @Test
    fun familieNurAbrechnungNenntDiePerson() {
        val lena = KontoBeispiel.familie.first { it.nurAbrechnung }
        compose.setContent {
            TcmTheme(dunkel = false) {
                Seite(KontoBeispiel.benAbrechnung, seite = KontoSeite.ABRECHNUNG, eigenes = false, abrechnungTitel = FamilienLogik.abrechnungTitel(lena))
            }
        }
        compose.onNodeWithText("Abrechnung von Lena").assertExists()
    }

    // ---- Nur fuer Mitglieder: Buchen und Getraenke ----

    @Test
    @Config(qualifiers = "w412dp-h500dp-xxhdpi")
    fun nurMitgliederBuchen() = foto("nur-mitglieder-buchen-hell", dunkel = false) {
        Column(Modifier.fillMaxSize().background(TcmTheme.farben.bg).padding(16.dp)) {
            NurFuerMitgliederAnsicht(NurMitglieder.BUCHEN, "https://dev.tennisclub-muckensturm.de/antrag") {}
        }
    }

    @Test
    @Config(qualifiers = "w412dp-h500dp-xxhdpi")
    fun nurMitgliederGetraenkeDunkel() = foto("nur-mitglieder-getraenke-dunkel", dunkel = true) {
        Column(Modifier.fillMaxSize().background(TcmTheme.farben.bg).padding(16.dp)) {
            NurFuerMitgliederAnsicht(NurMitglieder.GETRAENKE, "https://dev.tennisclub-muckensturm.de/antrag") {}
        }
    }

    /** Der Knopf oeffnet den Antrag im Web; ohne Adresse (lokal) gibt es keinen Knopf. */
    @Test
    fun nurMitgliederOeffnetDenAntrag() {
        val geoeffnet = mutableListOf<String>()
        compose.setContent {
            TcmTheme(dunkel = false) {
                Column {
                    NurFuerMitgliederAnsicht(NurMitglieder.BUCHEN, "https://example.com/antrag") { geoeffnet += it }
                }
            }
        }
        compose.onNodeWithText(NurMitglieder.KNOPF).performClick()
        assertEquals(listOf("https://example.com/antrag"), geoeffnet)
    }
}
