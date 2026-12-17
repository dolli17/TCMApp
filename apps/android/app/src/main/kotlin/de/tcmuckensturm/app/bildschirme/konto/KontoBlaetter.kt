/*
 * Die Formulare des Kontos (KontoBlaetter.swift der iOS-App)
 *
 * Meine Daten und Notfallkontakt (Stammdatenformular), Tennis (wie der
 * Onboarding-Schritt), Einwilligungen, Bankverbindung & Mandat und Passwort
 * aendern sind eigene Seiten (FormSeite: rund Zurueck, Titel, unten fest
 * "Speichern"); mit Aenderungen fragt Zurueck erst nach. Nur die Kuendigung
 * bleibt ein Blatt. "Passwort ändern" nimmt dieselben Regeln wie "Passwort
 * festlegen" (PasswortRegeln).
 *
 * Geschrieben wird ueber KontoAktionen - im Betrieb Kontodaten und Sitzung,
 * in den Screenshot-Tests eine Attrappe ohne Netz.
 */

package de.tcmuckensturm.app.bildschirme.konto

import androidx.compose.runtime.setValue
import androidx.compose.runtime.getValue
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Phone
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.Erledigt
import de.tcmuckensturm.app.bildschirme.Erneut
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.FeldStil
import de.tcmuckensturm.app.bildschirme.FussLeiste
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.GrauFlaeche
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.GrossStil
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.Pille
import de.tcmuckensturm.app.bildschirme.PillenTon
import de.tcmuckensturm.app.bildschirme.RahmenFeld
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.RunderKnopf
import de.tcmuckensturm.app.bildschirme.SchalterZeile
import de.tcmuckensturm.app.bildschirme.schalterFarben
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.SymbolZeile
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.ZurueckKopf
import de.tcmuckensturm.app.bildschirme.onboarding.MandatFelder
import de.tcmuckensturm.app.bildschirme.onboarding.OnboardingLogik
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.Kontodaten
import de.tcmuckensturm.app.start.PasswortRegeln
import de.tcmuckensturm.app.start.PasswortTexte
import de.tcmuckensturm.app.start.Sitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Radius
import de.tcmuckensturm.kern.KontoLoeschen
import de.tcmuckensturm.kern.Kuendigung
import de.tcmuckensturm.kern.Lk
import de.tcmuckensturm.kern.MandatVorschau
import de.tcmuckensturm.kern.Mandatregeln
import de.tcmuckensturm.kern.MeinMandat
import de.tcmuckensturm.kern.MeinProfil
import de.tcmuckensturm.kern.Profil
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Was die Blaetter schreiben. */
interface KontoAktionen {
    /** Stammdaten oder Notfallkontakt (person_aendern); geschickt wird nur, was sich geaendert hat. */
    suspend fun speichereProfil(neu: Map<String, String>, alt: Map<String, String>): Ergebnis

    /** LK und nuLiga-ID (person_aendern); leer heisst keine. */
    suspend fun speichereTennis(lk: String, nuligaId: String): Ergebnis
    suspend fun setzeMerkmal(code: String, option: String? = null, text: String? = null): Ergebnis
    suspend fun entferneMerkmal(code: String, option: String? = null): Ergebnis

    /** Das eigene SEPA-Mandat hinzufuegen oder wechseln (mandat_erteilen). */
    suspend fun erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Boolean): Ergebnis

    /** null bei Erfolg, sonst der Satz fuer die Anzeige. */
    suspend fun passwortSpeichern(neu: String): String?

    /** Kuendigung zum Jahresende (kuendigen). */
    suspend fun kuendigen(grund: String?): Ergebnis

    /** Solange der Vorstand nicht bestaetigt hat (kuendigung_zuruecknehmen). */
    suspend fun kuendigungZuruecknehmen(): Ergebnis

    /** Saetze, die gegen das Loeschen sprechen (konto_loeschen_pruefen); leer heisst: es geht. */
    suspend fun loeschHindernisse(): List<String>

    /** Konto loeschen (konto_loeschen); danach meldet die Sitzung ab. */
    suspend fun kontoLoeschen(bestaetigung: String, nachname: String): Ergebnis
}

/** Im Betrieb: Kontodaten fuer die RPCs, die Sitzung fuer Passwort und Abmelden. */
class SitzungsAktionen(
    private val daten: Kontodaten,
    private val sitzung: Sitzung,
) : KontoAktionen {
    override suspend fun speichereProfil(neu: Map<String, String>, alt: Map<String, String>) = daten.speichereProfil(neu, alt)
    override suspend fun speichereTennis(lk: String, nuligaId: String) = daten.speichereTennis(lk, nuligaId)
    override suspend fun setzeMerkmal(code: String, option: String?, text: String?) = daten.setzeMerkmal(code, option, text)
    override suspend fun entferneMerkmal(code: String, option: String?) = daten.entferneMerkmal(code, option)

    override suspend fun erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Boolean) = daten.erteileMandat(iban, kontoinhaber, bestaetigt)

    // imKonto: ist die Sitzung weg (401, session_not_found), heisst es "neu anmelden" statt "Link abgelaufen".
    override suspend fun passwortSpeichern(neu: String) = sitzung.passwortSpeichern(neu, imKonto = true)
    override suspend fun kuendigen(grund: String?) = daten.kuendigen(grund)
    override suspend fun kuendigungZuruecknehmen() = daten.kuendigungZuruecknehmen()
    override suspend fun loeschHindernisse() = daten.loeschHindernisse()
    override suspend fun kontoLoeschen(bestaetigung: String, nachname: String): Ergebnis {
        val r = daten.kontoLoeschen(bestaetigung, nachname)
        if (r.ok) sitzung.abmelden()
        return r
    }
}

/** Die Werte des Profils fuer die Formulare: Feld -> Text, leer statt null. */
private val MeinProfil.formWerte: Map<String, String> get() = felder.mapValues { it.value ?: "" }

fun KontoBlatt.titel(): String = when (this) {
    KontoBlatt.DATEN -> "Meine Daten"
    KontoBlatt.NOTFALL -> "Notfallkontakt"
    KontoBlatt.TENNIS -> "Tennis"
    KontoBlatt.EINWILLIGUNGEN -> "Einwilligungen"
    KontoBlatt.BANK -> "Bankverbindung & Mandat"
    KontoBlatt.MANDAT -> "Mandat"
    KontoBlatt.PASSWORT -> "Passwort ändern"
    KontoBlatt.LOESCHEN -> Kuendigung.TITEL
}

/** Nur noch die Kuendigung: als Bottom Sheet, ganz aufgezogen; die Zurueck-Geste schliesst es. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun KontoBlattFenster(
    art: KontoBlatt,
    inhalt: KontoInhalt?,
    email: String?,
    aktionen: KontoAktionen,
    zu: () -> Unit,
    gespeichert: (String) -> Unit,
    geaendert: () -> Unit,
    erneut: () -> Unit,
) {
    val f = TcmTheme.farben
    val zustand = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val scope = rememberCoroutineScope()
    // Erst zuschieben, dann entfernen - sonst springt das Blatt weg.
    val schliessen: () -> Unit = { scope.launch { zustand.hide() }.invokeOnCompletion { zu() } }
    ModalBottomSheet(
        onDismissRequest = zu,
        sheetState = zustand,
        containerColor = f.bg,
        shape = RoundedCornerShape(topStart = Radius.blatt, topEnd = Radius.blatt),
        dragHandle = { BottomSheetDefaults.DragHandle(color = f.line2) },
    ) {
        KontoBlattInhalt(art, inhalt, email, aktionen, schliessen, gespeichert, geaendert, erneut)
    }
}

/** Nach dem Speichern zeigt der Knopf unten kurz "Gespeichert", dann geht die Seite zu. */
private val LocalFormErledigt = staticCompositionLocalOf { false }

/** Der Inhalt eines Formulars als Seite (auch fuer die Screenshot-Tests). */
@Composable
fun KontoBlattInhalt(
    art: KontoBlatt,
    inhalt: KontoInhalt?,
    email: String?,
    aktionen: KontoAktionen,
    zu: () -> Unit,
    gespeichert: (String) -> Unit,
    geaendert: () -> Unit,
    erneut: () -> Unit,
    /** Von der Bankseite zum Formular des Mandats; null im Konto einer anderen Person. */
    zuMandat: (() -> Unit)? = null,
) {
    val scope = rememberCoroutineScope()
    var erledigt by remember { mutableStateOf(false) }
    val mitHaken: (String) -> Unit = { text ->
        scope.launch {
            erledigt = true
            delay(800)
            gespeichert(text)
            erledigt = false
        }
    }
    val titel = art.titel()
    val nochmal = Erneut(false, erneut)
    CompositionLocalProvider(LocalFormErledigt provides erledigt) {
        when (art) {
            KontoBlatt.DATEN, KontoBlatt.NOTFALL -> {
                val p = inhalt?.profil?.wert
                if (p == null) {
                    FormSeite(titel, zu = zu) {
                        FehlerKarte(inhalt?.profil?.fehler ?: "Deine Daten konnten nicht geladen werden.", erneut = nochmal.aktion)
                    }
                } else if (art == KontoBlatt.DATEN) {
                    val vorname = p.vorname
                    val nachname = p.nachname
                    Stammdatenformular(
                        titel = titel,
                        erklaerung = "Änderungen sind sofort für den Verein sichtbar.",
                        kopf = { PersonKopf("$vorname $nachname", KontoLogik.initialen(vorname, nachname)) },
                        reihen = stammdatenReihen,
                        gesperrt = listOfNotNull(email?.takeIf { it.isNotEmpty() }?.let { "E-Mail" to it }),
                        werte = p.formWerte,
                        zu = zu,
                        speichern = { neu -> aktionen.speichereProfil(neu, p.formWerte) },
                        gespeichert = mitHaken,
                    )
                } else {
                    Stammdatenformular(
                        titel = titel,
                        erklaerung = null,
                        kopf = { FormEinleitung(Icons.Outlined.Phone, "Wen sollen wir anrufen, wenn auf der Anlage etwas passiert?") },
                        reihen = notfallReihen,
                        gesperrt = emptyList(),
                        werte = p.formWerte,
                        zu = zu,
                        speichern = { neu -> aktionen.speichereProfil(neu, p.formWerte) },
                        gespeichert = mitHaken,
                    )
                }
            }
            KontoBlatt.TENNIS -> {
                val fehler = inhalt?.profil?.fehler
                if (fehler != null) {
                    FormSeite(titel, zu = zu) { FehlerKarte(fehler, erneut = nochmal.aktion) }
                } else {
                    TennisFormular(inhalt?.profil?.wert, aktionen, zu, mitHaken)
                }
            }
            KontoBlatt.EINWILLIGUNGEN -> FormSeite(titel, zu = zu) {
                val fehler = inhalt?.merkmale?.fehler
                if (fehler != null) {
                    FehlerKarte(fehler, erneut = nochmal.aktion)
                } else {
                    Einwilligungen(KontoLogik.merkmale(inhalt?.merkmale?.wert.orEmpty()), aktionen, geaendert)
                }
            }
            KontoBlatt.BANK -> {
                val aktion = inhalt?.takeIf { it.mandat.fehler == null }?.let(KontoLogik::mandatAktion)
                FormSeite(
                    titel,
                    grosserTitel = true,
                    speichern = zuMandat?.takeIf { aktion?.knopf != null },
                    speichernText = aktion?.knopf ?: "",
                    zu = zu,
                ) {
                    val fehler = inhalt?.mandat?.fehler
                    if (fehler != null) {
                        FehlerKarte(fehler, erneut = nochmal.aktion)
                    } else {
                        Bank(inhalt?.mandat?.wert, if (zuMandat == null) KontoLogik.MANDAT_EIGENES else aktion?.text)
                    }
                }
            }
            KontoBlatt.MANDAT -> {
                val vorschau = inhalt?.vorschau?.wert
                val aktion = inhalt?.let(KontoLogik::mandatAktion)
                val fehler = inhalt?.mandat?.fehler ?: inhalt?.vorschau?.fehler
                when {
                    fehler != null -> FormSeite(titel, zu = zu) { FehlerKarte(fehler, erneut = nochmal.aktion) }
                    inhalt == null -> FormSeite(titel, zu = zu) {}
                    aktion?.knopf == null || vorschau == null -> FormSeite(titel, zu = zu) { FormMeldung(aktion?.text ?: "") }
                    else -> MandatFormular(aktion.knopf!!, vorschau, KontoLogik.mandatHinweise(inhalt), aktionen, zu, mitHaken)
                }
            }
            KontoBlatt.PASSWORT -> PasswortAendern(email, aktionen, zu, mitHaken)
            KontoBlatt.LOESCHEN -> EndeFormular(inhalt?.profil?.wert, aktionen, zu, geaendert)
        }
    }
}

// ---- Geruest der Formulare --------------------------------------------------

/**
 * Seite eines Formulars wie im Entwurf: oben rund Zurueck und mittig der
 * Titel, darunter der Inhalt, unten fest der grosse Knopf ("Speichern").
 * Mit Aenderungen fragt Zurueck erst nach.
 */
@Composable
private fun FormSeite(
    titel: String,
    grosserTitel: Boolean = false,
    geaendert: Boolean = false,
    laeuft: Boolean = false,
    /** null: nichts zu speichern, kein Knopf unten. */
    speichern: (() -> Unit)? = null,
    speichernGesperrt: Boolean = false,
    speichernText: String = "Speichern",
    zu: () -> Unit,
    inhalt: @Composable ColumnScope.() -> Unit,
) {
    val f = TcmTheme.farben
    val erledigt = LocalFormErledigt.current
    var verwerfen by rememberSaveable { mutableStateOf(false) }
    val zurueck: () -> Unit = { if (geaendert && !erledigt) verwerfen = true else zu() }
    // Die Zurueck-Geste geht denselben Weg wie der Knopf.
    BackHandler(enabled = geaendert && !erledigt) { verwerfen = true }
    Column(Modifier.fillMaxSize().background(f.bg).statusBarsPadding().imePadding()) {
        ZurueckKopf(if (grosserTitel) "" else titel, aktion = zurueck)
        Column(
            Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(top = 10.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            if (grosserTitel) {
                Text(
                    titel,
                    style = Entwurf.schrift(32.sp, FontWeight.ExtraBold, (-0.8).sp).copy(lineHeight = 36.sp),
                    color = f.ink,
                    modifier = Modifier.padding(horizontal = 4.dp).padding(bottom = 10.dp).semantics { heading() },
                )
            }
            inhalt()
        }
        if (speichern != null) {
            FussLeiste {
                GrossKnopf(
                    speichernText,
                    laeuft = laeuft,
                    gesperrt = speichernGesperrt,
                    erledigt = if (erledigt) Erledigt("Gespeichert") else null,
                    aktion = speichern,
                )
            }
        }
    }
    if (verwerfen) {
        Rueckfrage(
            titel = "Änderungen verwerfen?",
            aktion = "Verwerfen",
            abbrechenText = "Weiter bearbeiten",
            abbrechen = { verwerfen = false },
            bestaetigen = {
                verwerfen = false
                zu()
            },
        )
    }
}

/** Meldung oben im Formular: gruen bei Erfolg, rot bei Fehler. */
@Composable
private fun FormMeldung(text: String, ok: Boolean = false) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .background((if (ok) f.green else f.red).copy(alpha = 0.1f), RoundedCornerShape(16.dp))
            .padding(14.dp)
            .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(if (ok) Icons.Outlined.CheckCircle else Symbol.achtung, contentDescription = null, tint = if (ok) f.greenInk else f.redInk, modifier = Modifier.size(20.dp))
        Text(text, style = Entwurf.subheadline, color = if (ok) f.greenInk else f.redInk)
    }
}

/** Oben auf einer Formularseite: Symbol im hellblauen Kreis und ein Satz darunter. */
@Composable
private fun FormEinleitung(symbol: ImageVector, text: String) {
    val f = TcmTheme.farben
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 12.dp).padding(top = 6.dp, bottom = 12.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(Modifier.size(64.dp).background(f.blueSoft, CircleShape), contentAlignment = Alignment.Center) {
            Icon(symbol, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(28.dp))
        }
        Text(text, style = Entwurf.body, color = f.ink2, textAlign = TextAlign.Center)
    }
}

/** Meine Daten: Initialen gross im Kreis, darunter der Name. */
@Composable
private fun PersonKopf(name: String, initialen: String) {
    val f = TcmTheme.farben
    Column(
        Modifier.fillMaxWidth().padding(bottom = 10.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Box(Modifier.size(84.dp).background(f.blueSoft, CircleShape).clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
            GedeckelteSchrift { Text(initialen, style = Entwurf.schrift(28.sp, FontWeight.Bold), color = f.blueInk) }
        }
        Text(name, style = Entwurf.schrift(20.sp, FontWeight.Bold), color = f.ink)
    }
}

/** Weisse Karte mit Titel, grauem Text darunter und rechts einem Schalter. */
@Composable
private fun SchalterKarte(titel: String, text: String? = null, an: Boolean, gesperrt: Boolean = false, umschalten: (Boolean) -> Unit) {
    val f = TcmTheme.farben
    Karte {
        Row(
            Modifier
                .fillMaxWidth()
                .toggleable(value = an, enabled = !gesperrt, role = Role.Switch, onValueChange = umschalten)
                .padding(16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(titel, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
                if (!text.isNullOrEmpty()) Text(text, style = Entwurf.subheadline, color = f.ink2)
            }
            // Das Tippen nimmt die ganze Karte (toggleable).
            Switch(checked = an, onCheckedChange = null, enabled = !gesperrt, colors = schalterFarben())
        }
    }
}

// ---- Meine Daten und Notfallkontakt -----------------------------------------

private data class Feld(
    val name: String,
    val label: String,
    val inhalt: ContentType? = null,
    val tastatur: KeyboardType = KeyboardType.Text,
    val gross: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    val platzhalter: String? = null,
    /** Feste Breite in der Reihe (PLZ), sonst teilen sich die Felder die Reihe. */
    val breite: Dp? = null,
)

private val stammdatenReihen = listOf(
    listOf(
        Feld("vorname", "Vorname", ContentType.PersonFirstName, gross = KeyboardCapitalization.Words),
        Feld("nachname", "Nachname", ContentType.PersonLastName, gross = KeyboardCapitalization.Words),
    ),
    listOf(Feld("titel", "Titel (freiwillig)", ContentType.PersonNamePrefix)),
    listOf(
        Feld("telefon", "Telefon", ContentType.PhoneNumber, KeyboardType.Phone),
        Feld("mobil", "Mobil", ContentType.PhoneNumber, KeyboardType.Phone),
    ),
    listOf(Feld("strasse", "Straße und Hausnummer", ContentType.AddressStreet, gross = KeyboardCapitalization.Words)),
    listOf(
        Feld("plz", "PLZ", ContentType.PostalCode, KeyboardType.Number, breite = 110.dp),
        Feld("ort", "Ort", ContentType.AddressLocality, gross = KeyboardCapitalization.Words),
    ),
)

private val notfallReihen = listOf(
    listOf(Feld("notfall_name", "Name", ContentType.PersonFullName, gross = KeyboardCapitalization.Words)),
    listOf(Feld("notfall_telefon", "Telefon", ContentType.PhoneNumber, KeyboardType.Phone)),
    listOf(Feld("notfall_beziehung", "Beziehung", platzhalter = "etwa Mutter, Partner")),
)

/** Ein Fehler mit Feld steht am Feld, nicht noch einmal oben. */
@Composable
private fun Stammdatenformular(
    titel: String,
    erklaerung: String?,
    kopf: @Composable () -> Unit,
    reihen: List<List<Feld>>,
    /** Was der Vorstand aendert: grau mit Schloss. */
    gesperrt: List<Pair<String, String>>,
    werte: Map<String, String>,
    zu: () -> Unit,
    speichern: suspend (Map<String, String>) -> Ergebnis,
    gespeichert: (String) -> Unit,
) {
    val scope = rememberCoroutineScope()
    // Der Entwurf startet beim gespeicherten Stand.
    val entwurf = remember { mutableStateMapOf<String, String>().apply { putAll(werte) } }
    var fehlerFeld by remember { mutableStateOf<String?>(null) }
    var meldung by remember { mutableStateOf<Ergebnis?>(null) }
    var laeuft by remember { mutableStateOf(false) }
    val geaendert = reihen.flatten().any { (entwurf[it.name] ?: "") != (werte[it.name] ?: "") }

    val absenden: () -> Unit = absenden@{
        if (laeuft) return@absenden
        laeuft = true
        scope.launch {
            val r = speichern(entwurf.toMap())
            laeuft = false
            if (r.ok) {
                gespeichert(r.meldung)
            } else {
                meldung = r
                fehlerFeld = r.feld
            }
        }
    }

    FormSeite(titel, geaendert = geaendert, laeuft = laeuft, speichern = absenden, zu = zu) {
        kopf()
        val m = meldung
        if (m != null && fehlerFeld == null) FormMeldung(m.meldung, m.ok)
        for (reihe in reihen) {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.Top) {
                for (feld in reihe) {
                    RahmenFeld(
                        label = feld.label,
                        wert = entwurf[feld.name] ?: "",
                        aendern = {
                            if (fehlerFeld == feld.name) fehlerFeld = null
                            entwurf[feld.name] = it
                        },
                        modifier = if (feld.breite != null) Modifier.width(feld.breite) else Modifier.weight(1f),
                        platzhalter = feld.platzhalter,
                        fehler = if (fehlerFeld == feld.name) meldung?.meldung else null,
                        tastatur = KeyboardOptions(capitalization = feld.gross, keyboardType = feld.tastatur),
                        inhaltsTyp = feld.inhalt,
                    )
                }
            }
        }
        if (gesperrt.isNotEmpty()) {
            KleinKopf("Ändert der Vorstand", Modifier.padding(top = 14.dp))
            for ((label, wert) in gesperrt) RahmenFeld(label = label, wert = wert, aendern = {}, gesperrt = true)
        }
        if (erklaerung != null) {
            Text(erklaerung, style = Entwurf.footnote, color = TcmTheme.farben.ink2, modifier = Modifier.padding(horizontal = 4.dp).padding(top = 2.dp))
        }
    }
}

// ---- Tennis -----------------------------------------------------------------

/**
 * LK und nuLiga-ID - dieselben Felder, Texte und Pruefungen wie der
 * Onboarding-Schritt (Profil.tennisEingabePruefen); gespeichert ueber
 * person_aendern.
 */
@Composable
private fun TennisFormular(
    profil: MeinProfil?,
    aktionen: KontoAktionen,
    zu: () -> Unit,
    gespeichert: (String) -> Unit,
) {
    val f = TcmTheme.farben
    val scope = rememberCoroutineScope()
    val lkVorher = profil?.lk ?: ""
    val nuligaVorher = profil?.nuligaId ?: ""
    var lk by rememberSaveable { mutableStateOf(lkVorher) }
    var nuliga by rememberSaveable { mutableStateOf(nuligaVorher) }
    var fehlerFeld by remember { mutableStateOf<String?>(null) }
    var meldung by remember { mutableStateOf<Ergebnis?>(null) }
    var laeuft by remember { mutableStateOf(false) }
    val geaendert = lk != lkVorher || nuliga != nuligaVorher

    val absenden: () -> Unit = absenden@{
        if (laeuft) return@absenden
        when (val e = Profil.tennisEingabePruefen(lk, nuliga)) {
            is Profil.Tennis.Fehler -> {
                val feld = if (e.meldung == Profil.NULIGA_ID_FEHLER) "nuliga_id" else "lk"
                meldung = Ergebnis.fehler(e.meldung, feld)
                fehlerFeld = feld
            }
            is Profil.Tennis.Ok -> {
                laeuft = true
                scope.launch {
                    val r = aktionen.speichereTennis(e.lk ?: "", e.nuligaId ?: "")
                    laeuft = false
                    if (r.ok) {
                        gespeichert(r.meldung)
                    } else {
                        meldung = r
                        fehlerFeld = r.feld
                    }
                }
            }
        }
    }
    val feldFehler = { feld: String -> if (fehlerFeld == feld) meldung?.meldung else null }

    FormSeite("Tennis", geaendert = geaendert, laeuft = laeuft, speichern = absenden, zu = zu) {
        val m = meldung
        if (m != null && fehlerFeld == null) FormMeldung(m.meldung, m.ok)
        // Der gespeicherte Stand gross auf der blauen Karte, wie im Entwurf.
        profil?.lk?.removePrefix("LK")?.trim()?.takeIf { it.isNotEmpty() }?.let { stand ->
            Row(
                Modifier
                    .padding(bottom = 6.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(22.dp))
                    .background(Entwurf.verlauf)
                    .padding(horizontal = 20.dp, vertical = 18.dp)
                    .semantics(mergeDescendants = true) {},
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("Aktuell", style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = f.onBrand.copy(alpha = 0.9f))
                    Text("Leistungsklasse", style = Entwurf.subheadline, color = f.onBrand.copy(alpha = 0.9f))
                }
                Text(stand, style = Entwurf.schrift(44.sp, FontWeight.ExtraBold, (-1).sp).copy(fontFeatureSettings = "tnum"), color = f.onBrand, maxLines = 1)
            }
        }
        KleinKopf("Spielstärke", Modifier.padding(top = 8.dp))
        RahmenFeld(
            label = Lk.FELD_LABEL,
            wert = lk,
            aendern = {
                if (fehlerFeld == "lk") fehlerFeld = null
                lk = it
            },
            platzhalter = "etwa 14,5",
            fehler = feldFehler("lk"),
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.Characters, keyboardType = KeyboardType.Decimal),
            bedienName = Lk.FELD_LABEL,
        )
        RahmenFeld(
            label = KontoLogik.NULIGA_LABEL,
            wert = nuliga,
            aendern = {
                if (fehlerFeld == "nuliga_id") fehlerFeld = null
                nuliga = it
            },
            platzhalter = "freiwillig",
            fehler = feldFehler("nuliga_id"),
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.None),
        )
        Text(
            "${KontoLogik.TENNIS_ERKLAERUNG} ${Lk.FELD_HINWEIS}",
            style = Entwurf.footnote,
            color = f.ink2,
            modifier = Modifier.padding(horizontal = 4.dp),
        )
    }
}

// ---- Einwilligungen ---------------------------------------------------------

/**
 * Nur Merkmale, die das Mitglied selbst setzen darf. Ob es sie aendern darf,
 * entscheidet die Datenbank - darf_ich kommt fertig aus der RPC. Jede
 * Aenderung gilt sofort, wie ein Schalter in den Einstellungen.
 */
@Composable
private fun Einwilligungen(merkmale: List<Merkmal>, aktionen: KontoAktionen, geaendert: () -> Unit) {
    val f = TcmTheme.farben
    val scope = rememberCoroutineScope()
    var laeuft by remember { mutableStateOf(false) }
    var meldung by remember { mutableStateOf<Ergebnis?>(null) }
    val texte = remember { mutableStateMapOf<String, String>() }

    fun ausfuehren(tun: suspend () -> Ergebnis) {
        if (laeuft) return
        laeuft = true
        scope.launch {
            val r = tun()
            laeuft = false
            meldung = r
            if (r.ok) {
                texte.clear()
                geaendert()
            }
        }
    }

    meldung?.takeIf { !it.ok }?.let { FormMeldung(it.meldung) }
    // Wie im Entwurf: jede Einwilligung als eigene Karte.
    for (m in merkmale) {
        if (m.darstellung == Merkmal.Darstellung.JA_NEIN) {
            val seit = m.werte.firstOrNull()?.seit
            val text = listOfNotNull(
                m.beschreibung.takeIf { it.isNotEmpty() },
                if (m.gesetzt && seit != null) "Erteilt am ${KontoLogik.tagDatum(seit)}." else null,
            ).joinToString(" ")
            SchalterKarte(m.name, text, an = m.gesetzt, gesperrt = laeuft) { ja ->
                if (ja != m.gesetzt) {
                    ausfuehren { if (ja) aktionen.setzeMerkmal(m.code, option = "true") else aktionen.entferneMerkmal(m.code) }
                }
            }
            continue
        }
        Karte(innen = 16.dp) {
            Column(Modifier.padding(bottom = 6.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(m.name, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
                if (m.beschreibung.isNotEmpty()) Text(m.beschreibung, style = Entwurf.subheadline, color = f.ink2)
            }
            when (m.darstellung) {
                Merkmal.Darstellung.NUR_LESEN -> Text(KontoLogik.nurLesenText(m), style = Entwurf.body, color = f.ink2)
                Merkmal.Darstellung.EINZELWAHL -> m.optionen.forEachIndexed { i, o ->
                    if (i > 0) Trennlinie(0.dp)
                    WahlZeile(o.bezeichnung ?: o.wert, an = m.werte.firstOrNull()?.option == o.wert, gesperrt = laeuft, einzeln = true) {
                        if (o.wert != m.werte.firstOrNull()?.option) ausfuehren { aktionen.setzeMerkmal(m.code, option = o.wert) }
                    }
                }
                Merkmal.Darstellung.LISTE -> m.optionen.forEachIndexed { i, o ->
                    val an = m.werte.any { it.option == o.wert }
                    if (i > 0) Trennlinie(0.dp)
                    WahlZeile(o.bezeichnung ?: o.wert, an = an, gesperrt = laeuft, einzeln = false) {
                        ausfuehren { if (an) aktionen.entferneMerkmal(m.code, option = o.wert) else aktionen.setzeMerkmal(m.code, option = o.wert) }
                    }
                }
                Merkmal.Darstellung.EINGABE -> {
                    val gespeichert = m.werte.firstOrNull()?.text ?: ""
                    val text = texte[m.code] ?: gespeichert
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        RahmenFeld(
                            label = "",
                            wert = text,
                            aendern = { texte[m.code] = it },
                            modifier = Modifier.weight(1f),
                            platzhalter = m.name,
                            stil = FeldStil.GRAU,
                            tastatur = KeyboardOptions(keyboardType = if (m.art == "number") KeyboardType.Decimal else KeyboardType.Text),
                            bedienName = m.name,
                        )
                        if (texte[m.code] != null && text != gespeichert) {
                            Text(
                                "Sichern",
                                style = Entwurf.schrift(17.sp, FontWeight.SemiBold),
                                color = if (laeuft) f.muted else f.blueInk,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(8.dp))
                                    .clickable(enabled = !laeuft, role = Role.Button) { ausfuehren { aktionen.setzeMerkmal(m.code, text = text) } }
                                    .padding(8.dp),
                            )
                        }
                    }
                }
                Merkmal.Darstellung.JA_NEIN -> {}
            }
        }
    }
    Text(
        "Was du hier setzt, kannst du jederzeit wieder zurücknehmen.",
        style = Entwurf.footnote,
        color = f.ink2,
        modifier = Modifier.padding(horizontal = 4.dp),
    )
}

/** Wie im Entwurf: rechts ein runder Haken, gewaehlt blau gefuellt. */
@Composable
private fun WahlZeile(text: String, an: Boolean, gesperrt: Boolean, einzeln: Boolean, aktion: () -> Unit) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .then(
                if (einzeln) {
                    Modifier.selectable(selected = an, enabled = !gesperrt, role = Role.RadioButton, onClick = aktion)
                } else {
                    Modifier.toggleable(value = an, enabled = !gesperrt, role = Role.Checkbox, onValueChange = { aktion() })
                },
            )
            .heightIn(min = 44.dp)
            .padding(vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(text, style = Entwurf.body, color = f.ink, modifier = Modifier.weight(1f))
        Box(
            Modifier
                .size(24.dp)
                .then(if (an) Modifier.background(f.blue, CircleShape) else Modifier.border(2.dp, f.line2, CircleShape)),
            contentAlignment = Alignment.Center,
        ) {
            if (an) Icon(Icons.Outlined.Check, contentDescription = null, tint = f.onBrand, modifier = Modifier.size(15.dp))
        }
    }
}

// ---- Bankverbindung & Mandat ------------------------------------------------

/** Das eigene Mandat; hinzufuegen und wechseln geht ueber den Knopf unten (TCM-123). [satz] sagt, wenn nicht, warum. */
@Composable
private fun Bank(m: MeinMandat?, satz: String?) {
    val f = TcmTheme.farben
    if (m?.mandat == null) {
        GrauFlaeche {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Icon(Icons.Outlined.Info, contentDescription = null, tint = f.ink, modifier = Modifier.size(20.dp))
                Text(KontoLogik.MANDAT_FEHLT, style = Entwurf.body, color = f.ink)
            }
        }
        BankSatz(satz)
        return
    }
    // Wie im Entwurf: oben die Karte mit IBAN und "Mandat aktiv", darunter die Angaben.
    val form = RoundedCornerShape(24.dp)
    Column(
        Modifier
            .fillMaxWidth()
            .clip(form)
            .background(Brush.linearGradient(listOf(f.blueSoft, f.surf)))
            .border(1.dp, f.line, form)
            .padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(BankSymbol, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(28.dp))
            Spacer(Modifier.weight(1f))
            // Auch ein widerrufenes oder erloschenes Mandat steht mit seiner Marke da (Teil 23, Z-m).
            val stand = m.mandat?.stand.orEmpty()
            Pille(KontoLogik.mandatMarke(stand), if (KontoLogik.mandatAktiv(stand)) PillenTon.GRUEN else PillenTon.GRAU)
        }
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(
                KontoLogik.ibanMaskiert(m),
                style = Entwurf.schrift(22.sp, FontWeight.Bold, 1.sp).copy(fontFeatureSettings = "tnum"),
                color = f.ink,
                maxLines = 1,
            )
            m.mandat?.inhaber?.takeIf { it.isNotEmpty() }?.let { Text(it, style = Entwurf.subheadline, color = f.ink2) }
            KontoLogik.zahltFuerText(m)?.let { Text(it, style = Entwurf.subheadline, color = f.ink2) }
        }
    }
    KleinKopf("SEPA-Lastschriftmandat", Modifier.padding(top = 10.dp))
    Karte {
        KontoLogik.mandatZeilen(m).filter { it.first != "IBAN" }.forEachIndexed { i, (titel, wert) ->
            if (i > 0) Trennlinie()
            Row(
                Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 14.dp)
                    .semantics(mergeDescendants = true) {},
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(titel, style = Entwurf.body, color = f.ink2)
                Text(
                    wert,
                    style = Entwurf.schrift(17.sp, FontWeight.SemiBold).copy(fontFeatureSettings = "tnum"),
                    color = f.ink,
                    textAlign = TextAlign.End,
                    modifier = Modifier.weight(1f),
                )
            }
        }
    }
    Mandatregeln.laufendeEinzuegeText(m, vorWechsel = false)?.let { HinweisKasten(it) }
    BankSatz(satz)
}

@Composable
private fun BankSatz(text: String?) {
    if (text != null) Text(text, style = Entwurf.footnote, color = TcmTheme.farben.ink2, modifier = Modifier.padding(horizontal = 4.dp))
}

/** Ein Satz, den man vor oder nach dem Wechsel wissen muss. */
@Composable
private fun HinweisKasten(text: String) {
    val f = TcmTheme.farben
    GrauFlaeche {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Icon(Icons.Outlined.Info, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(20.dp))
            Text(text, style = Entwurf.subheadline, color = f.ink, modifier = Modifier.weight(1f))
        }
    }
}

/** Das eigene Mandat hinzufuegen oder wechseln, mit den Feldern des Onboardings (TCM-123). */
@Composable
private fun MandatFormular(
    titel: String,
    vorschau: MandatVorschau,
    hinweise: List<String>,
    aktionen: KontoAktionen,
    zu: () -> Unit,
    gespeichert: (String) -> Unit,
) {
    val scope = rememberCoroutineScope()
    // Die IBAN nicht im Saveable: Sie laege sonst im gespeicherten Zustand der App.
    var kontoinhaber by remember { mutableStateOf(vorschau.inhaber) }
    var iban by remember { mutableStateOf("") }
    var bestaetigt by remember { mutableStateOf(false) }
    var fehler by remember { mutableStateOf<String?>(null) }
    var laeuft by remember { mutableStateOf(false) }
    FormSeite(
        titel,
        geaendert = iban.isNotBlank() || bestaetigt,
        laeuft = laeuft,
        speichernText = titel,
        speichernGesperrt = iban.isBlank() || kontoinhaber.isBlank() || !bestaetigt,
        speichern = {
            if (!laeuft) {
                laeuft = true
                scope.launch {
                    val r = aktionen.erteileMandat(iban, kontoinhaber, bestaetigt)
                    laeuft = false
                    if (r.ok) gespeichert(r.meldung) else fehler = r.meldung
                }
            }
        },
        zu = zu,
    ) {
        fehler?.let { FormMeldung(it) }
        hinweise.forEach { HinweisKasten(it) }
        MandatFelder(vorschau, kontoinhaber, { kontoinhaber = it }, iban, { iban = it; fehler = null }, bestaetigt, { bestaetigt = it })
    }
}

// ---- Passwort aendern -------------------------------------------------------

/** Neues Passwort fuer das angemeldete Konto, ohne Link aus der E-Mail. */
@Composable
private fun PasswortAendern(email: String?, aktionen: KontoAktionen, zu: () -> Unit, gespeichert: (String) -> Unit) {
    val f = TcmTheme.farben
    val scope = rememberCoroutineScope()
    var passwort by rememberSaveable { mutableStateOf("") }
    var wiederholung by rememberSaveable { mutableStateOf("") }
    var fehler by rememberSaveable { mutableStateOf<String?>(null) }
    var laeuft by remember { mutableStateOf(false) }

    val speichern: () -> Unit = speichern@{
        if (laeuft) return@speichern
        fehler = PasswortRegeln.pruefen(passwort, wiederholung)
        if (fehler != null) return@speichern
        laeuft = true
        scope.launch {
            val meldung = aktionen.passwortSpeichern(passwort)
            laeuft = false
            if (meldung != null) fehler = meldung else gespeichert("Passwort gespeichert.")
        }
    }

    FormSeite(
        "Passwort ändern",
        geaendert = passwort.isNotEmpty() || wiederholung.isNotEmpty(),
        laeuft = laeuft,
        speichern = speichern,
        speichernGesperrt = passwort.isEmpty() || wiederholung.isEmpty(),
        zu = zu,
    ) {
        if (email != null) FormEinleitung(Icons.Outlined.Lock, "Für $email")
        fehler?.let { FormMeldung(it) }
        RahmenFeld(
            label = "Neues Passwort",
            wert = passwort,
            aendern = { passwort = it },
            geheim = true,
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.None, imeAction = ImeAction.Next),
            inhaltsTyp = ContentType.NewPassword,
        )
        RahmenFeld(
            label = "Passwort wiederholen",
            wert = wiederholung,
            aendern = { wiederholung = it },
            platzhalter = "Erforderlich",
            geheim = true,
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.None, imeAction = ImeAction.Go),
            inhaltsTyp = ContentType.NewPassword,
        )
        Text(PasswortTexte.SETZEN_UNTERZEILE, style = Entwurf.footnote, color = f.ink2, modifier = Modifier.padding(horizontal = 4.dp))
    }
}

// ---- Kuendigung und Konto loeschen ------------------------------------------

/**
 * Wie im Entwurf: Blatt mit rotem Kicker, grossem Titel, Erklaerung, Hinweis
 * und unten rot die Aktion; die Rueckfrage kommt als Blatt. Was es zeigt,
 * folgt der Mitgliedschaft (Kuendigung.stand, wie im Web):
 * - laeuft: kuendigen, mit freiwilligem Grund
 * - eingereicht: zuruecknehmen, solange der Vorstand nicht bestaetigt hat
 * - bestaetigt oder beendet: nur der Stand
 * - ohne Mitgliedschaft: Konto loeschen, bestaetigt mit dem Nachnamen
 */
@Composable
private fun EndeFormular(profil: MeinProfil?, aktionen: KontoAktionen, zu: () -> Unit, geaendert: () -> Unit) {
    val f = TcmTheme.farben
    val scope = rememberCoroutineScope()
    val mitglied = profil?.mitglied ?: true
    val stand = Kuendigung.stand(profil?.mitgliedschaft, Zeit.berlinDay(Instant.now()))
    val zuruecknehmen = mitglied && stand?.zuruecknehmbar == true
    val nurStand = mitglied && stand != null && !stand.kuendbar && !stand.zuruecknehmbar
    var text by rememberSaveable { mutableStateOf("") }
    var rueckfrage by rememberSaveable { mutableStateOf(false) }
    var verwerfen by rememberSaveable { mutableStateOf(false) }
    var laeuft by remember { mutableStateOf(false) }
    var meldung by remember { mutableStateOf<Ergebnis?>(null) }
    var hindernisse by remember { mutableStateOf<List<String>>(emptyList()) }
    val fertig = meldung?.ok == true

    if (!mitglied) {
        LaunchedEffect(Unit) { hindernisse = runCatching { aktionen.loeschHindernisse() }.getOrDefault(emptyList()) }
    }

    fun senden() {
        if (laeuft) return
        laeuft = true
        scope.launch {
            val r = when {
                !mitglied -> aktionen.kontoLoeschen(text, profil?.nachname ?: "")
                zuruecknehmen -> aktionen.kuendigungZuruecknehmen()
                else -> aktionen.kuendigen(text.ifBlank { null })
            }
            laeuft = false
            meldung = r
            if (r.ok) geaendert()
        }
    }

    val titel = if (mitglied) Kuendigung.TITEL else KontoLoeschen.TITEL
    val erklaerung = if (mitglied) Kuendigung.erklaerung else KontoLoeschen.erklaerung
    val aktion = when {
        !mitglied -> KontoLoeschen.ABSENDEN
        zuruecknehmen -> Kuendigung.ZURUECKNEHMEN
        else -> Kuendigung.ABSENDEN
    }

    Column(Modifier.fillMaxWidth().background(f.bg).imePadding()) {
        Column(
            Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(top = 8.dp, bottom = 20.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.Top) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(if (mitglied) "KÜNDIGEN" else "LÖSCHEN", style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.6.sp), color = f.redInk)
                    Text(
                        titel,
                        style = Entwurf.schrift(28.sp, FontWeight.ExtraBold, (-0.6).sp).copy(lineHeight = 32.sp),
                        color = f.ink,
                        modifier = Modifier.semantics { heading() },
                    )
                }
                RunderKnopf(Icons.Outlined.Close, "Schließen", groesse = 36.dp, farbe = f.ink2) {
                    if (text.isEmpty() || fertig) zu() else verwerfen = true
                }
            }
            meldung?.let { FormMeldung(it.meldung, it.ok) }
            if (mitglied && stand != null && stand.stand != Kuendigung.StandArt.LAEUFT && !fertig) {
                Text(stand.text, style = Entwurf.headline, color = f.ink)
            }
            erklaerung.firstOrNull()?.let { Text(it, style = Entwurf.body, color = f.ink) }
            for (satz in erklaerung.drop(1) + hindernisse) {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .background(f.chip, RoundedCornerShape(16.dp))
                        .padding(horizontal = 16.dp, vertical = 14.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Icon(Icons.Outlined.Info, contentDescription = null, tint = f.ink2, modifier = Modifier.size(20.dp))
                    Text(satz, style = Entwurf.subheadline, color = f.ink2)
                }
            }
            if (!fertig && !zuruecknehmen && !nurStand) {
                val label = if (mitglied) Kuendigung.GRUND_LABEL else KontoLoeschen.BESTAETIGUNG_LABEL
                Column(Modifier.padding(top = 4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(label, style = Entwurf.headline, color = f.ink)
                    BasicTextField(
                        value = text,
                        onValueChange = { text = if (mitglied) it.take(Kuendigung.GRUND_MAX) else it },
                        enabled = !laeuft,
                        singleLine = !mitglied,
                        textStyle = Entwurf.body.copy(color = f.ink),
                        cursorBrush = SolidColor(f.blue),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = if (mitglied) 110.dp else 52.dp)
                            .background(f.chip, RoundedCornerShape(14.dp))
                            .padding(14.dp)
                            .semantics { contentDescription = label },
                        decorationBox = { feld ->
                            if (text.isEmpty()) Text(if (mitglied) "Freiwillig" else "Nachname", style = Entwurf.body, color = f.muted)
                            feld()
                        },
                    )
                }
            }
        }
        if (!fertig && !nurStand && (mitglied || hindernisse.isEmpty())) {
            FussLeiste {
                GrossKnopf(aktion, stil = GrossStil.ROT, laeuft = laeuft) { rueckfrage = true }
            }
        } else {
            Spacer(Modifier.navigationBarsPadding())
        }
    }
    if (rueckfrage) {
        Rueckfrage(
            titel = when {
                !mitglied -> KontoLoeschen.BESTAETIGUNG_FRAGE
                zuruecknehmen -> Kuendigung.ZURUECKNEHMEN_FRAGE
                else -> Kuendigung.BESTAETIGUNG_FRAGE
            },
            aktion = when {
                !mitglied -> KontoLoeschen.BESTAETIGEN
                zuruecknehmen -> Kuendigung.ZURUECKNEHMEN_BESTAETIGEN
                else -> Kuendigung.BESTAETIGEN
            },
            abbrechenText = Kuendigung.ABBRECHEN,
            abbrechen = { rueckfrage = false },
            bestaetigen = {
                rueckfrage = false
                senden()
            },
        )
    }
    if (verwerfen) {
        Rueckfrage(
            titel = "Änderungen verwerfen?",
            aktion = "Verwerfen",
            abbrechenText = "Weiter bearbeiten",
            abbrechen = { verwerfen = false },
            bestaetigen = {
                verwerfen = false
                zu()
            },
        )
    }
}
