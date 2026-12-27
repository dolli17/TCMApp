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
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Phone
import androidx.compose.material3.Icon
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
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
import de.tcmuckensturm.app.bildschirme.Ansage
import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.bildschirme.BlattFenster
import de.tcmuckensturm.app.bildschirme.BlattSchutz
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.Erneut
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.FeldStil
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.GrauFlaeche
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.GrossStil
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.KnopfGruppe
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.bildschirme.Pille
import de.tcmuckensturm.app.bildschirme.PillenTon
import de.tcmuckensturm.app.bildschirme.FeldReihe
import de.tcmuckensturm.app.bildschirme.RahmenFeld
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.RueckmeldungAusSnackbar
import de.tcmuckensturm.app.bildschirme.RunderKnopf
import de.tcmuckensturm.app.bildschirme.SeiteMitLeiste
import de.tcmuckensturm.app.bildschirme.eingabenStehen
import de.tcmuckensturm.app.bildschirme.schalterFarben
import de.tcmuckensturm.app.bildschirme.zeigtFehler
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.ZurueckKopf
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.bildschirme.knopf
import de.tcmuckensturm.app.bildschirme.onboarding.MandatFelder
import de.tcmuckensturm.app.bildschirme.verein.Ladekreis
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.Kontodaten
import de.tcmuckensturm.app.start.PasswortRegeln
import de.tcmuckensturm.app.start.PasswortTexte
import de.tcmuckensturm.app.start.Sitzung
import de.tcmuckensturm.app.theme.TcmTheme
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
import kotlinx.coroutines.Job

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

    suspend fun passwortSpeichern(neu: String): Ergebnis

    /** Kuendigung zum Jahresende (kuendigen). */
    suspend fun kuendigen(grund: String?): Ergebnis

    /** Solange der Vorstand nicht bestaetigt hat (kuendigung_zuruecknehmen). */
    suspend fun kuendigungZuruecknehmen(): Ergebnis

    /** Saetze, die gegen das Loeschen sprechen (konto_loeschen_pruefen); leer heisst: es geht. */
    suspend fun loeschHindernisse(): List<String>

    /** Konto loeschen (konto_loeschen). Abgemeldet wird erst, wenn der Knopf es gezeigt hat. */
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
    override suspend fun passwortSpeichern(neu: String) =
        sitzung.passwortSpeichern(neu, imKonto = true)?.let { Ergebnis.fehler(it.text, ohneAntwort = it.ohneAntwort) }
            ?: Ergebnis.erfolg(PasswortTexte.GESPEICHERT)

    override suspend fun kuendigen(grund: String?) = daten.kuendigen(grund)
    override suspend fun kuendigungZuruecknehmen() = daten.kuendigungZuruecknehmen()
    override suspend fun loeschHindernisse() = daten.loeschHindernisse()
    override suspend fun kontoLoeschen(bestaetigung: String, nachname: String) = daten.kontoLoeschen(bestaetigung, nachname)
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

/** Diese Formulare aendern, was geladen ist. */
private val KontoBlatt.aendertGeladenes: Boolean get() = this != KontoBlatt.BANK && this != KontoBlatt.PASSWORT

/**
 * Schickt ab und laedt dahinter gleich neu, auch ohne Antwort: Dort zeigt sich, ob es doch geklappt hat. `offen`: was
 * dann zuerst zu pruefen ist, sobald der neue Stand da ist; ohne Angabe darf man es einfach noch einmal versuchen.
 * `felder` stehen im Formular, ein Grund zu einem anderen steht am Knopf. Mit `danach` bleibt das Blatt offen und zeigt
 * die Meldung selbst.
 */
private fun Blatt.senden(
    offen: String?,
    nachladen: () -> Job?,
    felder: Set<String> = emptySet(),
    danach: (() -> Unit)? = null,
    tun: suspend () -> Ergebnis,
) = vorgang.senden {
    val r = tun()
    val neuerStand = if (r.ok || r.ohneAntwort) nachladen() else null
    if (r.ohneAntwort && offen != null) neuerStand?.join()
    if (r.ok) {
        Knopfstand.Geschafft(r.meldung, bleibt = danach != null, danach = danach ?: {})
    } else {
        Knopfstand.Gescheitert(
            Knopffehler(
                offen.takeIf { r.ohneAntwort } ?: r.meldung,
                erneut = r.ohneAntwort && offen == null,
                feld = r.feld?.takeIf { it in felder },
                ohneAntwort = r.ohneAntwort,
            ),
        )
    }
}

/** Nur noch die Kuendigung ist ein Blatt; Wegwischen und die Zurueck-Geste fragen dort nicht nach. */
@Composable
fun KuendigungsBlatt(
    inhalt: KontoInhalt?,
    aktionen: KontoAktionen,
    melden: (text: String, gesehen: Boolean) -> Unit,
    weg: () -> Unit,
    nachladen: () -> Job?,
    erneut: () -> Unit,
    veraltet: Boolean,
    geloescht: () -> Unit,
) {
    BlattFenster(melden, weg, schuetzt = false) { blatt ->
        KontoBlattInhalt(KontoBlatt.LOESCHEN, inhalt, email = null, aktionen, blatt, nachladen, erneut, veraltet = veraltet, geloescht = geloescht)
    }
}

/** Der Inhalt eines Formulars als Seite (auch fuer die Screenshot-Tests). */
@Composable
fun KontoBlattInhalt(
    art: KontoBlatt,
    /** Der geladene Stand; das Formular haelt ihn vom Absenden bis zum Wechsel fest. */
    inhalt: KontoInhalt?,
    email: String?,
    aktionen: KontoAktionen,
    blatt: Blatt,
    /** Laedt im Hintergrund neu; null, wenn niemand darauf warten kann. */
    nachladen: () -> Job?,
    erneut: () -> Unit,
    /** Von der Bankseite zum Formular des Mandats. */
    zuMandat: () -> Unit = {},
    /** [KontoZustand.veraltet]: Was `inhalt` aendert, beginnt erst mit dem neuen Stand. Sonst schriebe es Altes zurueck. */
    veraltet: Boolean = false,
    /** Der Stand gleich nach dem Nachladen, noch bevor er hier gezeichnet ist. */
    neuester: () -> KontoInhalt? = { inhalt },
    /** Das Konto ist weg: abmelden. */
    geloescht: () -> Unit = {},
) {
    val titel = art.titel()
    val nochmal = Erneut(false, erneut)
    if (art.aendertGeladenes && (inhalt == null || (veraltet && !blatt.hatStand))) {
        if (art == KontoBlatt.LOESCHEN) EndeOhneStand(blatt) { Ladekreis() } else FormSeite(titel, blatt) { Ladekreis() }
        return
    }
    @Suppress("NAME_SHADOWING")
    val inhalt = when (art) {
        // Zeigen immer den neuesten Stand.
        KontoBlatt.EINWILLIGUNGEN -> blatt.geladen(inhalt) { false }
        KontoBlatt.BANK -> inhalt
        KontoBlatt.MANDAT -> blatt.fest(blatt.geladen(inhalt) { it?.mandatFehler != null }, auchOhneAntwort = true)
        else -> blatt.fest(blatt.geladen(inhalt) { it?.profil?.fehler != null }, auchOhneAntwort = true)
    }
    val senden: Senden = { offen, felder, tun -> blatt.senden(offen, nachladen, felder, tun = tun) }
    when (art) {
        KontoBlatt.DATEN, KontoBlatt.NOTFALL -> {
            val p = inhalt?.profil?.wert
            if (p == null) {
                FormSeite(titel, blatt) {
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
                    aktionen = aktionen,
                    blatt = blatt,
                    senden = senden,
                )
            } else {
                Stammdatenformular(
                    titel = titel,
                    erklaerung = null,
                    kopf = { FormEinleitung(Icons.Outlined.Phone, "Wen sollen wir anrufen, wenn auf der Anlage etwas passiert?") },
                    reihen = notfallReihen,
                    gesperrt = emptyList(),
                    werte = p.formWerte,
                    aktionen = aktionen,
                    blatt = blatt,
                    senden = senden,
                )
            }
        }
        KontoBlatt.TENNIS -> {
            val fehler = inhalt?.profil?.fehler
            if (fehler != null) {
                FormSeite(titel, blatt) { FehlerKarte(fehler, erneut = nochmal.aktion) }
            } else {
                TennisFormular(inhalt?.profil?.wert, aktionen, blatt, senden)
            }
        }
        // Jede Aenderung gilt fuer sich: Zurueck geht immer, ohne Rueckfrage.
        KontoBlatt.EINWILLIGUNGEN -> FormSeite(titel, blatt) {
            val fehler = inhalt?.merkmale?.fehler
            if (fehler != null) {
                MitAnsage(blatt) { FehlerKarte(fehler, erneut = nochmal.aktion) }
            } else {
                Einwilligungen(KontoLogik.merkmale(inhalt?.merkmale?.wert.orEmpty()), aktionen, blatt, nachladen)
            }
        }
        KontoBlatt.BANK -> {
            val aktion = inhalt?.takeIf { it.mandat.fehler == null }?.let(KontoLogik::mandatAktion)
            FormSeite(
                titel,
                blatt,
                grosserTitel = true,
                speichern = zuMandat.takeIf { aktion?.knopf != null },
                speichernText = aktion?.knopf ?: "",
            ) {
                val fehler = inhalt?.mandat?.fehler
                if (fehler != null) {
                    FehlerKarte(fehler, erneut = nochmal.aktion)
                } else {
                    Bank(inhalt?.mandat?.wert, aktion?.text)
                }
            }
        }
        KontoBlatt.MANDAT -> {
            val vorschau = inhalt?.vorschau?.wert
            val aktion = inhalt?.let(KontoLogik::mandatAktion)
            val fehler = inhalt?.mandatFehler
            when {
                fehler != null -> FormSeite(titel, blatt) { FehlerKarte(fehler, erneut = nochmal.aktion) }
                aktion?.knopf == null || vorschau == null -> FormSeite(titel, blatt) { FormMeldung(aktion?.text ?: "") }
                else -> MandatFormular(aktion.knopf!!, vorschau, KontoLogik.mandatHinweise(inhalt), aktionen, blatt, senden, inhalt.mandat.wert?.mandat?.id) {
                    nachladen()?.join()
                    neuester()?.takeIf { it.mandatFehler == null }
                }
            }
        }
        // Vom Passwort steht dahinter nichts.
        KontoBlatt.PASSWORT -> PasswortAendern(email, aktionen, blatt) { offen, felder, tun -> blatt.senden(offen, { null }, felder, tun = tun) }
        KontoBlatt.LOESCHEN -> {
            val fehler = inhalt?.profil?.fehler
            if (fehler != null) {
                EndeOhneStand(blatt) { FehlerKarte(fehler, erneut = nochmal.aktion) }
            } else {
                EndeFormular(inhalt?.profil?.wert, aktionen, blatt, nachladen, geloescht)
            }
        }
    }
}

/** Warum sich das Formular des Mandats nicht zeigen laesst. */
private val KontoInhalt.mandatFehler: String? get() = mandat.fehler ?: vorschau.fehler

/** [Blatt.senden] mit dem Nachladen der Seite. */
private typealias Senden = (offen: String?, felder: Set<String>, tun: suspend () -> Ergebnis) -> Unit

// ---- Geruest der Formulare --------------------------------------------------

/**
 * Seite eines Formulars wie im Entwurf: oben rund Zurueck und mittig der
 * Titel, darunter der Inhalt, unten fest der grosse Knopf ("Speichern"), der
 * Laden, Fehler und Haken selbst zeigt. Mit Aenderungen fragt Zurueck erst nach.
 */
@Composable
private fun FormSeite(
    titel: String,
    blatt: Blatt,
    grosserTitel: Boolean = false,
    /** Eingaben, die beim Verlassen verloren gingen. */
    geaendert: Boolean = false,
    /** null: nichts zu speichern, kein Knopf unten. */
    speichern: (() -> Unit)? = null,
    speichernGesperrt: Boolean = false,
    speichernText: String = "Speichern",
    inhalt: @Composable ColumnScope.() -> Unit,
) {
    val f = TcmTheme.farben
    // Die Zurueck-Geste geht denselben Weg wie der Knopf.
    if (speichern != null) BlattSchutz(blatt, ungesichert = geaendert)
    val spalte: @Composable ColumnScope.() -> Unit = {
        Column(
            Modifier
                .fillMaxWidth()
                .then(if (speichern != null) Modifier.eingabenStehen(blatt.vorgang) else Modifier)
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
    }
    // Fuer den Fehler, wenn die Leiste mitscrollt und der Knopf gerade nicht zu sehen ist.
    val meldungen = remember { SnackbarHostState() }
    Box(Modifier.fillMaxSize().background(f.bg).statusBarsPadding().imePadding()) {
        Column(Modifier.fillMaxSize()) {
            ZurueckKopf(if (grosserTitel) "" else titel, gesperrt = speichern != null && blatt.laeuft, aktion = { if (speichern != null) blatt.zurueck() else blatt.weg() })
            if (speichern == null) {
                Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()), content = spalte)
            } else {
                SeiteMitLeiste(
                    leiste = {
                        KnopfGruppe(blatt.vorgang, inLeiste = true, meldungen = meldungen) {
                            GrossKnopf(speichernText, gesperrt = speichernGesperrt, bild = it, aktion = speichern)
                        }
                    },
                    modifier = Modifier.weight(1f),
                    inhalt = spalte,
                )
            }
        }
        SnackbarHost(meldungen, Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(12.dp)) { RueckmeldungAusSnackbar(it) }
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
        Icon(if (ok) Icons.Outlined.CheckCircle else Icons.Filled.Warning, contentDescription = null, tint = if (ok) f.greenInk else f.redInk, modifier = Modifier.size(20.dp))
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
private fun SchalterKarte(
    titel: String,
    text: String?,
    an: Boolean,
    gesperrt: Boolean,
    modifier: Modifier,
    fehler: String?,
    umschalten: (Boolean) -> Unit,
) {
    val f = TcmTheme.farben
    Karte(modifier) {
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
        if (fehler != null) Box(Modifier.padding(horizontal = 16.dp).padding(bottom = 10.dp)) { GrundZeile(fehler) }
    }
}

// ---- Meine Daten und Notfallkontakt -----------------------------------------

private data class Feld(
    val name: String,
    val label: String,
    val inhalt: ContentType? = null,
    val tastatur: KeyboardType = KeyboardType.Text,
    val gross: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    val hinweis: String? = null,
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
    listOf(Feld("notfall_beziehung", "Verhältnis", hinweis = "z. B. Mutter, Partner")),
)

/** Ein Fehler mit Feld steht am Feld, sonst am Knopf. */
@Composable
private fun Stammdatenformular(
    titel: String,
    erklaerung: String?,
    kopf: @Composable () -> Unit,
    reihen: List<List<Feld>>,
    /** Was der Vorstand aendert: grau mit Schloss. */
    gesperrt: List<Pair<String, String>>,
    werte: Map<String, String>,
    aktionen: KontoAktionen,
    blatt: Blatt,
    senden: Senden,
) {
    val vorgang = blatt.vorgang
    val felder = reihen.flatten().map { it.name }.toSet()
    // Nur, was jemand hier geschrieben hat; darunter liegt der gespeicherte Stand.
    var entwurf by blatt.merken("entwurf") { emptyMap<String, String>() }
    // Felder, die ohne Antwort hinausgingen: Gespeichert ist vielleicht schon, was dort stand. Bis zum Erfolg gehen sie
    // immer mit, auch zurueckgestellt; eine Absage danach sagt nichts ueber den Versuch davor.
    var ungewiss by blatt.merken("ungewiss") { emptySet<String>() }
    val neu = werte + entwurf
    val geaendert = ungewiss.isNotEmpty() || felder.any { (neu[it] ?: "") != (werte[it] ?: "") }

    fun aendern(feld: String, wert: String) {
        if (vorgang.gesperrt) return
        // Steht wieder der gespeicherte Wert da, gilt er und nicht der Entwurf.
        entwurf = if (feld !in ungewiss && wert == (werte[feld] ?: "")) entwurf - feld else entwurf + (feld to wert)
        // "Beides oder keins" haengt an zwei Feldern: Behoben ist es erst, wenn sie zueinander passen.
        if (vorgang.feldfehler("notfall_name") != Profil.NOTFALL_PAAR_TEXT && vorgang.feldfehler("notfall_telefon") != Profil.NOTFALL_PAAR_TEXT) {
            vorgang.fehlerVerwerfen(feld)
        } else if (Profil.pruefen(werte + entwurf)?.meldung != Profil.NOTFALL_PAAR_TEXT) {
            vorgang.fehlerVerwerfen()
        }
    }

    fun speichern() {
        val eingabe = werte + entwurf
        // Geschickt wird nur, was vom Vergleich abweicht. Ein ungewisses Feld weicht immer ab.
        val vergleich = werte + ungewiss.associateWith { if (eingabe[it].isNullOrBlank()) "?" else "" }
        senden(null, felder) {
            aktionen.speichereProfil(eingabe, vergleich).also { r ->
                if (r.ohneAntwort) ungewiss += Profil.profilAenderung(eingabe, vergleich).keys
            }
        }
    }

    FormSeite(titel, blatt, geaendert = geaendert, speichern = ::speichern) {
        kopf()
        for (reihe in reihen) {
            FeldReihe { breite ->
                for (feld in reihe) {
                    RahmenFeld(
                        label = feld.label,
                        wert = neu[feld.name] ?: "",
                        aendern = { aendern(feld.name, it) },
                        modifier = breite(feld.breite).zeigtFehler(vorgang, feld.name),
                        hinweis = feld.hinweis,
                        fehler = vorgang.feldfehler(feld.name),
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
    blatt: Blatt,
    senden: Senden,
) {
    val f = TcmTheme.farben
    val vorgang = blatt.vorgang
    val lkVorher = profil?.lk ?: ""
    val nuligaVorher = profil?.nuligaId ?: ""
    // Nur, was vom gespeicherten Stand abweicht, wie bei den Stammdaten.
    var lkNeu by rememberSaveable { mutableStateOf<String?>(null) }
    var nuligaNeu by rememberSaveable { mutableStateOf<String?>(null) }
    val lk = lkNeu ?: lkVorher
    val nuliga = nuligaNeu ?: nuligaVorher

    val absenden: () -> Unit = {
        senden(null, setOf("lk", "nuliga_id")) {
            when (val e = Profil.tennisEingabePruefen(lkNeu ?: lkVorher, nuligaNeu ?: nuligaVorher)) {
                is Profil.Tennis.Fehler -> Ergebnis.fehler(e.meldung, if (e.meldung == Profil.NULIGA_ID_FEHLER) "nuliga_id" else "lk")
                is Profil.Tennis.Ok -> aktionen.speichereTennis(e.lk ?: "", e.nuligaId ?: "")
            }
        }
    }

    FormSeite("Tennis", blatt, geaendert = lk != lkVorher || nuliga != nuligaVorher, speichern = absenden) {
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
            aendern = vorgang.eingabe("lk") { neu -> lkNeu = neu.takeIf { it != lkVorher } },
            modifier = Modifier.zeigtFehler(vorgang, "lk"),
            hinweis = "z. B. 18,5",
            fehler = vorgang.feldfehler("lk"),
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.Characters, keyboardType = KeyboardType.Decimal),
        )
        RahmenFeld(
            label = KontoLogik.NULIGA_LABEL,
            wert = nuliga,
            aendern = vorgang.eingabe("nuliga_id") { neu -> nuligaNeu = neu.takeIf { it != nuligaVorher } },
            modifier = Modifier.zeigtFehler(vorgang, "nuliga_id"),
            hinweis = "Freiwillig",
            fehler = vorgang.feldfehler("nuliga_id"),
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
private fun Einwilligungen(merkmale: List<Merkmal>, aktionen: KontoAktionen, blatt: Blatt, nachladen: () -> Job?) {
    val f = TcmTheme.farben
    val vorgang = blatt.vorgang
    val laeuft = vorgang.laeuft
    // Noch nicht gesicherte Texte. Am Blatt, damit sie auch einen Fehler beim Laden ueberstehen.
    var texte by blatt.merken("texte") { emptyMap<String, String>() }
    // Der Grund je Merkmal: Gelingt oder scheitert ein anderes, bleibt er stehen.
    var gruende by blatt.merken("gruende") { emptyMap<String, String>() }
    var gemeldet by blatt.gemeldet()
    // Das zuletzt abgeschickte Merkmal.
    var gesendet by blatt.merken<String?>("gesendet") { null }

    fun ausfuehren(m: Merkmal, tun: suspend () -> Ergebnis) {
        if (vorgang.gesperrt) return
        val entwurf = texte[m.code]
        gesendet = m.code
        vorgang.senden {
            // Ohne Antwort ist hier schon neu geladen (KontoModell): Der Grund schickt auf diese Seite.
            val r = tun().let {
                if (it.ohneAntwort) it.copy(meldung = if (entwurf == null) KontoLogik.EINWILLIGUNG_OFFEN else KontoLogik.FREITEXT_OFFEN) else it
            }
            // Die Absage gilt einem Text, der nicht mehr dasteht.
            if (!r.ok && !r.ohneAntwort && texte[m.code] != entwurf) return@senden Knopfstand.Ruhe
            gemeldet = r
            gruende = if (r.ok) gruende - m.code else gruende + (m.code to r.meldung)
            if (!r.ok) return@senden Knopfstand.Gescheitert(Knopffehler(r.meldung, feld = m.code, ohneAntwort = r.ohneAntwort))
            nachladen()?.join()
            // Erst jetzt steht der neue Wert da. Andere Entwuerfe und was seither getippt wurde, bleiben (TCM-172).
            if (texte[m.code] == entwurf) texte = texte - m.code
            Knopfstand.Ruhe
        }
    }

    // Wie im Entwurf: jede Einwilligung als eigene Karte.
    for (m in merkmale) {
        if (m.darstellung == Merkmal.Darstellung.JA_NEIN) {
            val seit = m.werte.firstOrNull()?.seit
            val text = listOfNotNull(
                m.beschreibung.takeIf { it.isNotEmpty() },
                if (m.gesetzt && seit != null) "Erteilt am ${KontoLogik.tagDatum(seit)}." else null,
            ).joinToString(" ")
            SchalterKarte(m.name, text, an = m.gesetzt, gesperrt = laeuft, Modifier.zeigtFehler(vorgang, m.code), gruende[m.code]) { ja ->
                if (ja != m.gesetzt) {
                    ausfuehren(m) { if (ja) aktionen.setzeMerkmal(m.code, option = "true") else aktionen.entferneMerkmal(m.code) }
                }
            }
            continue
        }
        Karte(Modifier.zeigtFehler(vorgang, m.code), innen = 16.dp) {
            // Bei einer Eingabe steht der Name im Feld und die Beschreibung darunter.
            if (m.darstellung != Merkmal.Darstellung.EINGABE) {
                Column(Modifier.padding(bottom = 6.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(m.name, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
                    if (m.beschreibung.isNotEmpty()) Text(m.beschreibung, style = Entwurf.subheadline, color = f.ink2)
                }
            }
            when (m.darstellung) {
                Merkmal.Darstellung.NUR_LESEN -> Text(KontoLogik.nurLesenText(m), style = Entwurf.body, color = f.ink2)
                Merkmal.Darstellung.EINZELWAHL -> m.optionen.forEachIndexed { i, o ->
                    if (i > 0) Trennlinie(0.dp)
                    WahlZeile(o.bezeichnung ?: o.wert, an = m.werte.firstOrNull()?.option == o.wert, gesperrt = laeuft, einzeln = true) {
                        if (o.wert != m.werte.firstOrNull()?.option) ausfuehren(m) { aktionen.setzeMerkmal(m.code, option = o.wert) }
                    }
                }
                Merkmal.Darstellung.LISTE -> m.optionen.forEachIndexed { i, o ->
                    val an = m.werte.any { it.option == o.wert }
                    if (i > 0) Trennlinie(0.dp)
                    WahlZeile(o.bezeichnung ?: o.wert, an = an, gesperrt = laeuft, einzeln = false) {
                        ausfuehren(m) { if (an) aktionen.entferneMerkmal(m.code, option = o.wert) else aktionen.setzeMerkmal(m.code, option = o.wert) }
                    }
                }
                Merkmal.Darstellung.EINGABE -> {
                    val gespeichert = m.werte.firstOrNull()?.text ?: ""
                    val text = texte[m.code] ?: gespeichert
                    RahmenFeld(
                        label = m.name,
                        wert = text,
                        aendern = {
                            // Zurueckgestellt ist es kein Entwurf mehr, ausser genau dieses Merkmal wird gerade gesichert.
                            val unterwegs = vorgang.laeuft && gesendet == m.code
                            texte = if (it == gespeichert && !unterwegs) texte - m.code else texte + (m.code to it)
                            gruende = gruende - m.code
                        },
                        stil = FeldStil.GRAU,
                        fehler = gruende[m.code],
                        hinweis = m.beschreibung.ifEmpty { null },
                        tastatur = KeyboardOptions(keyboardType = if (m.istZahl) KeyboardType.Decimal else KeyboardType.Text),
                    )
                    // Steht immer da: Kaeme es erst beim Tippen, schoebe es die Karten darunter weg.
                    val offen = KontoLogik.textGeaendert(text, gespeichert) && !laeuft
                    Box(
                        Modifier
                            .align(Alignment.End)
                            .heightIn(min = 48.dp)
                            .knopf(RoundedCornerShape(8.dp), Color.Transparent, klein = true, gesperrt = !offen, haptik = false) {
                                // Jetzt gelesen: Der letzte Buchstabe ist vielleicht noch nicht gezeichnet.
                                val jetzt = texte[m.code] ?: gespeichert
                                if (KontoLogik.textGeaendert(jetzt, gespeichert)) ausfuehren(m) { aktionen.setzeMerkmal(m.code, text = jetzt) }
                            }
                            .padding(horizontal = 8.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("Sichern", style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = if (offen) f.blueInk else f.muted)
                    }
                }
                Merkmal.Darstellung.JA_NEIN -> {}
            }
            if (m.darstellung != Merkmal.Darstellung.EINGABE) gruende[m.code]?.let { GrundZeile(it) }
        }
    }
    MitAnsage(blatt) {
        Text(
            "Was du hier setzt, kannst du jederzeit wieder zurücknehmen.",
            style = Entwurf.footnote,
            color = f.ink2,
            modifier = Modifier.padding(horizontal = 4.dp),
        )
    }
}

/** Wie die letzte Einwilligung ausging, bis es einmal gespuert und vorgelesen ist. */
private fun Blatt.gemeldet() = merken<Ergebnis?>("gemeldet") { null }

/** Auch neben dem Ladefehler: Ohne Netz steht er statt der Karten da. */
@Composable
private fun MitAnsage(blatt: Blatt, inhalt: @Composable () -> Unit) {
    val haptik = LocalHapticFeedback.current
    var gemeldet by blatt.gemeldet()
    Box {
        inhalt()
        Ansage(gemeldet?.meldung) {
            gemeldet?.let { haptik.performHapticFeedback(if (it.ok) HapticFeedbackType.Confirm else HapticFeedbackType.Reject) }
            gemeldet = null
        }
    }
}

/** Warum es nicht geklappt hat, unten in der Karte, zu der es gehoert. */
@Composable
private fun GrundZeile(text: String) {
    val f = TcmTheme.farben
    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(Icons.Filled.Warning, contentDescription = null, tint = f.redInk, modifier = Modifier.size(18.dp))
        Text(text, style = Entwurf.schrift(15.sp, FontWeight.Medium), color = f.redInk)
    }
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

/** `vorher`: die Kennung des Mandats, das vor dem ersten Versuch galt. */
private data class Mandatsauftrag(val vorher: String?)

/** Das eigene Mandat hinzufuegen oder wechseln, mit den Feldern des Onboardings (TCM-123). */
@Composable
private fun MandatFormular(
    titel: String,
    vorschau: MandatVorschau,
    hinweise: List<String>,
    aktionen: KontoAktionen,
    blatt: Blatt,
    senden: Senden,
    /** Die Kennung des bisherigen Mandats. */
    bisher: String?,
    /** Laedt neu und wartet darauf; null, wenn der Stand danach nicht feststeht. */
    nachsehen: suspend () -> KontoInhalt?,
) {
    val vorgang = blatt.vorgang
    // Am Blatt und nicht im Saveable: Die IBAN laege sonst im gespeicherten Zustand der App.
    var kontoinhaber by blatt.merken("kontoinhaber") { "" }
    var iban by blatt.merken("iban") { "" }
    // Der Text, dem jemand zugestimmt hat: Steht ein anderer da, gilt die Zustimmung nicht mehr.
    var zugestimmt by blatt.merken<String?>("zugestimmt") { null }
    fun bestaetigt() = zugestimmt != null && zugestimmt == vorschau.mandatstext
    var unbeantwortet by blatt.merken<Mandatsauftrag?>("unbeantwortet") { null }

    /** Kam ein Mandat ohne Antwort doch an, widerriefe derselbe Auftrag es und legte noch eins an. */
    suspend fun erteilen(): Ergebnis {
        val auftrag = unbeantwortet ?: Mandatsauftrag(bisher)
        if (unbeantwortet != null) {
            val stand = nachsehen() ?: return Ergebnis.fehler(KontoLogik.MANDAT_OFFEN)
            val jetzt = stand.mandat.wert?.mandat
            if (jetzt != null && jetzt.id != auftrag.vorher) {
                // Erledigt. Ein neuer Auftrag beginnt von vorn.
                kontoinhaber = ""
                iban = ""
                zugestimmt = null
                unbeantwortet = null
                return Ergebnis.fehler(KontoLogik.MANDAT_INZWISCHEN)
            }
            if (stand.vorschau.wert?.mandatstext != zugestimmt) return Ergebnis.fehler(KontoLogik.MANDATSTEXT_NEU)
        }
        return aktionen.erteileMandat(iban, kontoinhaber, bestaetigt()).also { if (it.ohneAntwort) unbeantwortet = auftrag }
    }
    FormSeite(
        titel,
        blatt,
        geaendert = iban.isNotBlank() || kontoinhaber.isNotBlank() || bestaetigt(),
        speichernText = titel,
        speichernGesperrt = iban.isBlank() || kontoinhaber.isBlank() || !bestaetigt(),
        speichern = { senden(KontoLogik.MANDAT_OFFEN, setOf("iban")) { erteilen() } },
    ) {
        hinweise.forEach { HinweisKasten(it) }
        MandatFelder(
            vorschau,
            kontoinhaber,
            vorgang.eingabe("kontoinhaber") { kontoinhaber = it },
            iban,
            vorgang.eingabe("iban") { iban = it },
            bestaetigt(),
            vorgang.eingabe("bestaetigt") { zugestimmt = if (it) vorschau.mandatstext else null },
            ibanFehler = vorgang.feldfehler("iban"),
            ibanModifier = Modifier.zeigtFehler(vorgang, "iban"),
        )
    }
}

// ---- Passwort aendern -------------------------------------------------------

/** Neues Passwort fuer das angemeldete Konto, ohne Link aus der E-Mail. */
@Composable
private fun PasswortAendern(email: String?, aktionen: KontoAktionen, blatt: Blatt, senden: Senden) {
    val f = TcmTheme.farben
    val vorgang = blatt.vorgang
    var passwort by rememberSaveable { mutableStateOf("") }
    var wiederholung by rememberSaveable { mutableStateOf("") }

    val speichern: () -> Unit = {
        senden(PasswortTexte.PASSWORT_OFFEN, setOf("passwort", "wiederholung")) {
            val absage = PasswortRegeln.pruefen(passwort, wiederholung)
            if (absage == null) {
                aktionen.passwortSpeichern(passwort)
            } else {
                Ergebnis.fehler(absage, if (absage == PasswortTexte.ZU_KURZ) "passwort" else "wiederholung")
            }
        }
    }

    FormSeite(
        "Passwort ändern",
        blatt,
        geaendert = passwort.isNotEmpty() || wiederholung.isNotEmpty(),
        speichern = speichern,
        speichernGesperrt = passwort.isEmpty() || wiederholung.isEmpty(),
    ) {
        if (email != null) FormEinleitung(Icons.Outlined.Lock, "Für $email")
        RahmenFeld(
            label = "Neues Passwort",
            wert = passwort,
            aendern = vorgang.eingabe { passwort = it },
            modifier = Modifier.zeigtFehler(vorgang, "passwort"),
            geheim = true,
            fehler = vorgang.feldfehler("passwort"),
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.None, imeAction = ImeAction.Next),
            inhaltsTyp = ContentType.NewPassword,
        )
        RahmenFeld(
            label = "Passwort wiederholen",
            wert = wiederholung,
            // "Zu kurz" haengt nicht an der Wiederholung.
            aendern = vorgang.eingabe("wiederholung") { wiederholung = it },
            modifier = Modifier.zeigtFehler(vorgang, "wiederholung"),
            geheim = true,
            fehler = vorgang.feldfehler("wiederholung"),
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.None, imeAction = ImeAction.Go),
            inhaltsTyp = ContentType.NewPassword,
        )
        Text(PasswortTexte.SETZEN_UNTERZEILE, style = Entwurf.footnote, color = f.ink2, modifier = Modifier.padding(horizontal = 4.dp))
    }
}

// ---- Kuendigung und Konto loeschen ------------------------------------------

/** Das Blatt, solange niemand weiss, ob schon gekuendigt ist: Dann bietet es nichts an, auch nicht nach einem Ladefehler. */
@Composable
private fun EndeOhneStand(blatt: Blatt, inhalt: @Composable () -> Unit) {
    Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(bottom = 40.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(top = 8.dp), contentAlignment = Alignment.CenterEnd) {
            RunderKnopf(Icons.Outlined.Close, "Schließen", groesse = 36.dp, farbe = TcmTheme.farben.ink2, aktion = blatt::zurueck)
        }
        Box(Modifier.padding(horizontal = 20.dp)) { inhalt() }
    }
}

private enum class Endeart { KUENDIGEN, ZURUECKNEHMEN, LOESCHEN }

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
private fun EndeFormular(profil: MeinProfil?, aktionen: KontoAktionen, blatt: Blatt, nachladen: () -> Job?, geloescht: () -> Unit) {
    val f = TcmTheme.farben
    val vorgang = blatt.vorgang
    val mitglied = profil?.mitglied ?: true
    val stand = Kuendigung.stand(profil?.mitgliedschaft, Zeit.berlinDay(Instant.now()))
    val art = when {
        !mitglied -> Endeart.LOESCHEN
        stand?.zuruecknehmbar == true -> Endeart.ZURUECKNEHMEN
        else -> Endeart.KUENDIGEN
    }
    val nurStand = mitglied && stand != null && !stand.kuendbar && !stand.zuruecknehmbar
    val feld = if (mitglied) "grund" else "bestaetigung"
    val nachname = profil?.nachname ?: ""
    var text by rememberSaveable { mutableStateOf("") }
    // Sie gilt dem, wonach sie fragt, auch wenn dahinter neu geladen wird.
    var rueckfrage by rememberSaveable { mutableStateOf<Endeart?>(null) }
    var hindernisse by remember { mutableStateOf<List<String>>(emptyList()) }
    // Ein falscher Name geht gar nicht erst ab.
    var geschickt by blatt.merken("geschickt") { false }
    val fertig = blatt.ergebnis != null

    if (!mitglied) {
        LaunchedEffect(Unit) {
            val gefunden = runCatching { aktionen.loeschHindernisse() }.getOrDefault(emptyList())
            // Nach dem Absenden antwortet die Datenbank selbst, und ihr Grund braucht den Knopf.
            if (!geschickt && gefunden.isNotEmpty()) {
                hindernisse = gefunden
                rueckfrage = null
            }
        }
    }
    BlattSchutz(blatt, ungesichert = text.isNotEmpty() && !fertig, auchTaste = false)

    // Der Knopf weicht der Meldung im Blatt.
    fun senden(was: Endeart) {
        geschickt = true
        when (was) {
            Endeart.LOESCHEN -> blatt.senden(KontoLogik.LOESCHEN_OFFEN, { null }, setOf(feld), geloescht) { aktionen.kontoLoeschen(text, nachname) }
            Endeart.ZURUECKNEHMEN -> blatt.senden(KontoLogik.ZURUECKNEHMEN_OFFEN, nachladen, danach = {}) { aktionen.kuendigungZuruecknehmen() }
            Endeart.KUENDIGEN -> blatt.senden(KontoLogik.KUENDIGEN_OFFEN, nachladen, setOf(feld), danach = {}) { aktionen.kuendigen(text.ifBlank { null }) }
        }
    }

    val titel = if (mitglied) KontoLogik.kuendigungTitel(stand) else KontoLoeschen.TITEL
    val erklaerung = if (mitglied) Kuendigung.erklaerung else KontoLoeschen.erklaerung
    val aktion = when (art) {
        Endeart.LOESCHEN -> KontoLoeschen.ABSENDEN
        Endeart.ZURUECKNEHMEN -> Kuendigung.ZURUECKNEHMEN
        Endeart.KUENDIGEN -> Kuendigung.ABSENDEN
    }

    val spalte: @Composable ColumnScope.() -> Unit = {
        Column(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp)
                .padding(top = 8.dp, bottom = 20.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.Top) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(if (mitglied) "MITGLIEDSCHAFT" else "LÖSCHEN", style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.6.sp), color = f.redInk)
                    Text(
                        titel,
                        style = Entwurf.schrift(28.sp, FontWeight.ExtraBold, (-0.6).sp).copy(lineHeight = 32.sp),
                        color = f.ink,
                        modifier = Modifier.semantics { heading() },
                    )
                }
                RunderKnopf(Icons.Outlined.Close, "Schließen", groesse = 36.dp, farbe = f.ink2, gesperrt = blatt.laeuft, aktion = blatt::zurueck)
            }
            blatt.ergebnis?.let { FormMeldung(it, ok = true) }
            // Bestaetigte der Vorstand, waehrend die Rueckfrage offen war, hat der Grund keinen Knopf mehr.
            if (nurStand) vorgang.grund?.let { FormMeldung(it.text) }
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
            if (!fertig && art != Endeart.ZURUECKNEHMEN && !nurStand && hindernisse.isEmpty()) {
                Column(Modifier.padding(top = 4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (!mitglied) Text(KontoLoeschen.BESTAETIGUNG_LABEL, style = Entwurf.headline, color = f.ink)
                    RahmenFeld(
                        if (mitglied) Kuendigung.GRUND_LABEL else "Nachname",
                        text,
                        vorgang.eingabe { text = if (mitglied) it.take(Kuendigung.GRUND_MAX) else it },
                        Modifier.eingabenStehen(vorgang).zeigtFehler(vorgang, feld),
                        stil = FeldStil.GRAU,
                        fehler = vorgang.feldfehler(feld),
                        zeilen = if (mitglied) 4..Int.MAX_VALUE else 1..1,
                    )
                }
            }
        }
    }
    val aussen = Modifier.fillMaxWidth().background(f.bg).imePadding()
    if (!fertig && !nurStand && (mitglied || hindernisse.isEmpty())) {
        SeiteMitLeiste(
            leiste = {
                KnopfGruppe(vorgang, inLeiste = true, rot = true) { bild ->
                    GrossKnopf(aktion, stil = GrossStil.ROT, bild = bild) {
                        val absage = if (mitglied) null else KontoLoeschen.pruefen(text, nachname)
                        if (absage == null) rueckfrage = art else vorgang.senden { Knopfstand.Gescheitert(Knopffehler(absage, feld = feld)) }
                    }
                }
            },
            modifier = aussen,
            fuellt = false,
            inhalt = spalte,
        )
    } else {
        // Beginnt oben, wo die Meldung steht.
        Column(aussen.verticalScroll(rememberScrollState()).navigationBarsPadding(), content = spalte)
    }
    rueckfrage?.let { was ->
        Rueckfrage(
            titel = when (was) {
                Endeart.LOESCHEN -> KontoLoeschen.BESTAETIGUNG_FRAGE
                Endeart.ZURUECKNEHMEN -> Kuendigung.ZURUECKNEHMEN_FRAGE
                Endeart.KUENDIGEN -> Kuendigung.BESTAETIGUNG_FRAGE
            },
            aktion = when (was) {
                Endeart.LOESCHEN -> KontoLoeschen.BESTAETIGEN
                Endeart.ZURUECKNEHMEN -> Kuendigung.ZURUECKNEHMEN_BESTAETIGEN
                Endeart.KUENDIGEN -> Kuendigung.BESTAETIGEN
            },
            abbrechenText = Kuendigung.ABBRECHEN,
            abbrechen = { rueckfrage = null },
            bestaetigen = {
                if (rueckfrage != null) {
                    rueckfrage = null
                    senden(was)
                }
            },
        )
    }
}
