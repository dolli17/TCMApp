/*
 * Eine Veranstaltung (apps/mobile/app/(tabs)/verein/veranstaltung/[id].tsx)
 *
 * Wie Bildschirme/Verein/VeranstaltungBildschirm.swift der iOS-App: oben
 * rund zurueck, Kalender und Teilen; mittig die grosse Datumskachel, der
 * Titel und die Art, darunter der eigene Stand als Karte (gelb "deins"), die
 * Eckdaten mit Symbolen und die Beschreibung. Angemeldet wird ueber den Knopf
 * unten; er oeffnet das Anmeldeblatt. Wer dabei ist, kann die Anmeldung
 * aendern oder sich nach einer Rueckfrage abmelden.
 *
 * Ob es klappt, entscheiden die RPCs; die Knoepfe zeigen nur, was gerade
 * geht. Der Betrag kommt aus der eigenen Forderung (meine_forderung_* in
 * events_fuer_mitglied) - so steht hier dasselbe wie im Konto.
 */

package de.tcmuckensturm.app.bildschirme.verein

import androidx.compose.runtime.setValue
import androidx.compose.runtime.getValue
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.CalendarContract
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.togetherWith
import de.tcmuckensturm.app.bildschirme.Vereinsbild
import de.tcmuckensturm.app.bildschirme.veranstaltungsbild
import de.tcmuckensturm.app.bildschirme.ruhig
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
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
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.movableContentWithReceiverOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.AbschnittKopf
import de.tcmuckensturm.app.bildschirme.Ansage
import de.tcmuckensturm.app.bildschirme.BLATT_ZU
import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.bildschirme.BlattAblauf
import de.tcmuckensturm.app.bildschirme.BlattFenster
import de.tcmuckensturm.app.bildschirme.BlattSchutz
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.FeldStil
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.GrauFlaeche
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.KnopfGruppe
import de.tcmuckensturm.app.bildschirme.Knopfaufschrift
import de.tcmuckensturm.app.bildschirme.Knopfbild
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.bildschirme.Knopfvorgang
import de.tcmuckensturm.app.bildschirme.KreisArt
import de.tcmuckensturm.app.bildschirme.NamensKreis
import de.tcmuckensturm.app.bildschirme.NurFuerMitglieder
import de.tcmuckensturm.app.bildschirme.NurFuerMitgliederAnsicht
import de.tcmuckensturm.app.bildschirme.NurMitglieder
import de.tcmuckensturm.app.bildschirme.RahmenFeld
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.RunderKnopf
import de.tcmuckensturm.app.bildschirme.SeiteMitLeiste
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.ZurueckKopf
import de.tcmuckensturm.app.bildschirme.druckbar
import de.tcmuckensturm.app.bildschirme.eingabenStehen
import de.tcmuckensturm.app.bildschirme.eintauchen
import de.tcmuckensturm.app.bildschirme.ladezustand
import de.tcmuckensturm.app.bildschirme.mitTrennung
import de.tcmuckensturm.app.bildschirme.plaetze.NACHSEHEN
import de.tcmuckensturm.app.bildschirme.rememberKnopfdruck
import de.tcmuckensturm.app.daten.Anmeldung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Schreibergebnis
import de.tcmuckensturm.app.daten.VeranstaltungDetail
import de.tcmuckensturm.app.daten.VeranstaltungQuelle
import de.tcmuckensturm.app.daten.Vereinsdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Veranstaltungen
import java.time.Instant
import de.tcmuckensturm.kern.Zeit
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

data class VeranstaltungStand(
    val detail: VeranstaltungDetail? = null,
    val fehler: String? = null,
    val laedt: Boolean = true,
    val aktualisiert: Boolean = false,
    /** Nur, was der Haken nicht zeigen konnte. Hier statt in der Anmeldung: die baut sich nach einer Aenderung neu auf. */
    val meldung: String? = null,
    /** Noch nicht vorgelesen. */
    val ansage: String? = null,
)

class VeranstaltungModell(private val daten: VeranstaltungQuelle, private val id: String) : ViewModel() {
    var stand by mutableStateOf(VeranstaltungStand())
        private set

    /** Der Knopf "Abmelden" unten. Hier, damit er Drehen uebersteht; nach dem Wechsel beginnt ein neuer. */
    var abmelden by mutableStateOf(Blatt())
        private set

    /** Was hinausging und ohne Antwort blieb, mit dem angekuendigten Stand: Es gilt vielleicht schon oder kommt noch an. */
    private var offen = emptyMap<Anmeldung, String?>()
    private var abmeldenOffen = false

    /** Der eigene Stand in einem Satz, wie ihn die Datenbank zuletzt bestaetigt hat. */
    private var bestaetigt: String? = null
    private var anfrage = 0

    init {
        laden(nachladen = false)
    }

    override fun onCleared() = abmelden.vorgang.beenden()

    /** `wiederDa`: Von selbst beim Zurueckkommen; ein Nein am Knopf hat da vielleicht noch niemand gelesen. */
    fun laden(nachladen: Boolean, wiederDa: Boolean = false) {
        // Solange der Knopf sendet, sieht er selbst nach; dazwischen zaehlte seine Antwort nicht mehr.
        if (nachladen && abmelden.laeuft) return
        val vorher = abmelden.vorgang.stand
        val bleibt = wiederDa && (vorher as? Knopfstand.Gescheitert)?.fehler?.ohneAntwort == false
        viewModelScope.launch {
            // Der Grund am Knopf hat sich damit beantwortet, ausser er kam erst unterwegs.
            if (holen(nachladen) && !bleibt && abmelden.vorgang.stand === vorher) abmelden.vorgang.fehlerVerwerfen()
        }
    }

    /** Ob die Seite jetzt zeigt, was in der Datenbank steht. `still`: Den Fehler zeigt schon der Knopf. */
    private suspend fun holen(nachladen: Boolean = false, still: Boolean = false): Boolean {
        // Eine späte Antwort darf keine neuere Zusage oder Abmeldung überschreiben.
        val nummer = ++anfrage
        if (nachladen) stand = stand.copy(aktualisiert = true)
        try {
            val neu = daten.veranstaltung(id)
            if (nummer != anfrage) return false
            val spaet = neu?.event?.let(::angekommen)
            val satz = spaet ?: neu?.event?.let(VereinLogik::standSatz)
            // Nachgerueckt, abgesagt oder ausgetragen: Was davor gemeldet war, gilt nicht mehr.
            val anders = stand.detail?.let { VereinLogik.standSatz(it.event) != satz } == true
            stand = stand.copy(
                detail = neu,
                fehler = null,
                meldung = if (anders) spaet else stand.meldung,
                ansage = if (anders) satz else stand.ansage,
            )
            return true
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (nummer == anfrage && !still) stand = stand.copy(fehler = Meldung.aus(e).text)
            return false
        } finally {
            if (nummer == anfrage) stand = stand.copy(laedt = false, aktualisiert = false)
        }
    }

    /** Was ohne Antwort blieb und jetzt dasteht, ist angekommen: der Satz dazu. Spaeter beweist es nichts mehr. */
    private fun angekommen(e: MitgliedEvent): String? {
        if (abmeldenOffen && e.meinStand == "abgemeldet") {
            abmeldenOffen = false
            return VereinLogik.ABGEMELDET
        }
        val (a, erwartet) = offen.entries.firstOrNull { it.key.steht(e) } ?: return null
        offen -= a
        return VereinLogik.anmeldeSatz(a, e.meinStand.orEmpty(), erwartet)
    }

    /** Was jetzt in der Datenbank steht. Null: Es laesst sich nicht laden, also ist nichts bewiesen. */
    private suspend fun nachsehen(): MitgliedEvent? =
        if (withTimeoutOrNull(NACHSEHEN) { holen(still = true) } == true) stand.detail?.event else null

    /** Hat der Haken es gezeigt, steht auf der Seite nichts mehr dazu; vorgelesen wird es immer. */
    fun melden(text: String, gesehen: Boolean) {
        // Kam waehrend des Hakens etwas Neueres, etwa eine Absage, ist es schon gemeldet.
        if (stand.detail?.event?.let(VereinLogik::standSatz) != bestaetigt) return
        stand = stand.copy(meldung = if (gesehen) null else text, ansage = text)
    }

    fun meldungWeg() {
        stand = stand.copy(meldung = null)
    }

    fun angesagt() {
        stand = stand.copy(ansage = null)
    }

    /**
     * Anmelden oder aendern aus dem Blatt. Kam keine Antwort, zaehlt, was in der Datenbank steht; nach einem Nein nur,
     * wenn genau das schon einmal ohne Antwort hinausging. `erwartet` ist der Stand, den das Blatt angekuendigt hat:
     * Kommt es anders, geht es sofort und ohne Haken weiter, und die Seite sagt es.
     */
    suspend fun schicke(a: Anmeldung, erwartet: String?): Knopfstand {
        // Steht genau das schon da, beweist Nachsehen nichts: Ein frueherer Versuch kann noch ankommen.
        val schon = stand.detail?.event?.let(a::steht) == true
        val nochmal = a in offen
        val r = daten.sende(id, a)
        val dabei = when (r) {
            is Schreibergebnis.Ok -> r.wert
            is Schreibergebnis.Fehler -> {
                if (r.ohneAntwort && !schon) offen += a to erwartet
                // Auch nach einem Nein: Kam ein anderer Versuch an, aendert das Blatt von da an diese Anmeldung.
                val da = if (r.ohneAntwort || nochmal || offen.isNotEmpty()) nachsehen() else null
                // Kam ein frueherer Versuch an, geht es jetzt um eine Aenderung.
                val neu = a.neu && da?.let(VereinLogik::dabei) != true
                da?.takeIf { (r.ohneAntwort || nochmal) && !schon && a.steht(it) }?.meinStand ?: return Knopfstand.Gescheitert(
                    if (!r.ohneAntwort) Knopffehler(r.meldung)
                    else Knopffehler(if (neu) VereinLogik.ANMELDEN_OFFEN else VereinLogik.AENDERN_OFFEN, erneut = true, ohneAntwort = true),
                )
            }
        }
        // Ein Grund am Knopf "Abmelden" galt der Anmeldung von davor, auch wenn ihn noch niemand lesen konnte.
        abmelden = Blatt()
        geschafft(r.ok) { it.copy(meinStand = dabei, meineBegleitpersonen = a.begleitpersonen, meineBemerkung = a.bemerkung, meineGebuehrCent = null) }
        val text = VereinLogik.anmeldeSatz(a, dabei, erwartet)
        if (dabei == erwartet) return Knopfstand.Geschafft(text)
        melden(text, gesehen = false)
        return Knopfstand.Erfolg
    }

    fun meldeAb() {
        abmelden.vorgang.senden {
            meldungWeg()
            val nochmal = abmeldenOffen
            val r = daten.meldeAb(id)
            val ohneAntwort = r is Schreibergebnis.Fehler && r.ohneAntwort
            if (ohneAntwort) abmeldenOffen = true
            when {
                r.ok || (ohneAntwort || nochmal) && nachsehen()?.meinStand == "abgemeldet" -> {
                    geschafft(r.ok) { it.copy(meinStand = "abgemeldet") }
                    Knopfstand.Geschafft(VereinLogik.ABGEMELDET)
                }
                ohneAntwort -> Knopfstand.Gescheitert(Knopffehler(VereinLogik.ABMELDEN_OFFEN, ohneAntwort = true))
                else -> Knopfstand.Gescheitert(Knopffehler((r as Schreibergebnis.Fehler).meldung))
            }
        }
    }

    /**
     * Die Datenbank hat es bestaetigt. Mit `antwort` gilt `neu`, auch wenn sich die Seite danach nicht laden laesst;
     * ohne hat [nachsehen] sie gerade geladen.
     */
    private fun geschafft(antwort: Boolean, neu: (MitgliedEvent) -> MitgliedEvent) {
        offen = emptyMap()
        abmeldenOffen = false
        stand = stand.copy(
            detail = if (antwort) stand.detail?.let { VeranstaltungDetail(neu(it.event), wartePlatz = null, belegungGilt = false) } else stand.detail,
            meldung = null,
            ansage = null,
        )
        bestaetigt = stand.detail?.event?.let(VereinLogik::standSatz)
        if (antwort) laden(nachladen = false)
    }

    /** Nach dem Haken: Die Seite zeigt den neuen Stand. */
    fun abgemeldet() {
        abmelden = Blatt()
    }

    /** Das Anmeldeblatt ist zu. Was ohne Antwort blieb, ist inzwischen vielleicht angekommen. */
    fun blattZu() {
        if (offen.isNotEmpty() || abmeldenOffen) laden(nachladen = false)
    }
}

/** Was die Seite bei einer Handlung aufruft. */
class VeranstaltungAktionen(
    val zurueck: () -> Unit = {},
    val nachladen: () -> Unit = {},
    val wiederDa: () -> Unit = {},
    val meldungWeg: () -> Unit = {},
    val melden: (text: String, gesehen: Boolean) -> Unit = { _, _ -> },
    val angesagt: () -> Unit = {},
    val schicke: Absenden = { _, _ -> Knopfstand.Ruhe },
    val blattZu: () -> Unit = {},
    val meldeAb: () -> Unit = {},
    val abgemeldet: () -> Unit = {},
)

/** Was das Anmeldeblatt zum Senden aufruft: die Anmeldung und der Stand, den es angekuendigt hat. */
typealias Absenden = suspend (Anmeldung, String?) -> Knopfstand

@Composable
fun VeranstaltungBildschirm(id: String, zurueck: () -> Unit) {
    val sitzung = LocalSitzung.current
    val modell = viewModel(key = "veranstaltung-$id") { VeranstaltungModell(Vereinsdaten(sitzung.client), id) }
    val ich by sitzung.ich.collectAsState()
    VeranstaltungSeite(modell, Instant::now, zurueck, mitglied = ich?.mitglied, nurMitglieder = { NurFuerMitglieder(it) })
}

/** `uhr`: Mit jedem neuen Stand zaehlt die neue Uhrzeit, sonst bliebe der Anmeldeschluss auf der offenen Seite stehen. */
@Composable
internal fun VeranstaltungSeite(
    modell: VeranstaltungModell,
    uhr: () -> Instant,
    zurueck: () -> Unit,
    mitglied: Boolean?,
    nurMitglieder: @Composable (String) -> Unit,
) = VeranstaltungSeite(
    stand = modell.stand,
    uhrzeit = uhr(),
    aktionen = VeranstaltungAktionen(
        zurueck = zurueck,
        nachladen = { modell.laden(nachladen = true) },
        wiederDa = { modell.laden(nachladen = true, wiederDa = true) },
        meldungWeg = modell::meldungWeg,
        melden = modell::melden,
        angesagt = modell::angesagt,
        schicke = modell::schicke,
        blattZu = modell::blattZu,
        meldeAb = modell::meldeAb,
        abgemeldet = modell::abgemeldet,
    ),
    abmelden = modell.abmelden,
    mitglied = mitglied,
    nurMitglieder = nurMitglieder,
)

/** Welches Blatt offen ist: neu anmelden oder die bestehende Anmeldung aendern. */
enum class AnmeldeArt { NEU, AENDERN }

@Composable
fun VeranstaltungSeite(
    stand: VeranstaltungStand,
    uhrzeit: Instant,
    aktionen: VeranstaltungAktionen,
    /** Der Knopf "Abmelden". Bis er weicht, bleibt die Seite, wie sie beim Absenden war. */
    abmelden: Blatt = remember { Blatt() },
    /** false: kein Mitglied, etwa aus einem geteilten Link. Dann der Weg zum Antrag. */
    mitglied: Boolean? = null,
    nurMitglieder: @Composable (String) -> Unit = { NurFuerMitgliederAnsicht(it, null) {} },
) {
    val f = TcmTheme.farben
    val context = LocalContext.current
    val (d, jetzt) = abmelden.fest(stand.detail to uhrzeit)
    val e = d?.event
    // Mit alten Zahlen verspricht der Knopf keine Warteliste; kommt es anders, sagt es die Antwort.
    val angebot = d?.angebot
    // Was das Nachladen waehrenddessen meldet, sagt gleich der Knopf.
    val sendet = abmelden.vorgang.gesperrt
    var blatt by rememberSaveable { mutableStateOf<AnmeldeArt?>(null) }
    var frage by rememberSaveable { mutableStateOf(false) }

    BlattAblauf(abmelden, aktionen.melden, aktionen.abgemeldet)
    // Inzwischen abgesagt oder ausgetragen: Den Knopf gibt es nicht mehr, also auch keinen Platz fuer sein Ergebnis.
    val abmeldbar = e != null && Veranstaltungen.eventAbmeldbar(e, jetzt)
    LaunchedEffect(abmeldbar) { if (!abmeldbar) frage = false }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (e?.meinStand == "wartend" && e.stand != "abgesagt" && !stand.aktualisiert && !sendet && blatt == null) {
            aktionen.wiederDa()
        }
    }

    Column(Modifier.fillMaxSize().background(f.bg).statusBarsPadding()) {
        // Wie im Entwurf: rund zurueck, rechts rund Kalender und Teilen.
        ZurueckKopf(aktion = aktionen.zurueck) {
            if (e != null) {
                RunderKnopf(Symbol.kalender, "Zum Kalender") { zumKalender(context, e) }
                RunderKnopf(Symbol.teilen, "Teilen") { teilen(context, e) }
            }
        }
        TennisAktualisieren(stand.aktualisiert, aktionen.nachladen, Modifier.weight(1f)) {
            val scroll = rememberScrollState()
            val inhalt by rememberUpdatedState<@Composable ColumnScope.() -> Unit> {
                Column(Modifier.padding(horizontal = 20.dp).padding(top = 8.dp, bottom = 28.dp)) {
                    val fehler = stand.fehler.takeIf { mitglied != false }
                    fehler?.let {
                        FehlerKarte(it, stand.aktualisiert, aktionen.nachladen)
                        Spacer(Modifier.height(16.dp))
                    }
                    when {
                        mitglied == false -> nurMitglieder(NurMitglieder.VERANSTALTUNGEN)
                        stand.laedt && d == null -> Ladekreis()
                        // Laedt es nach einer eigenen Aenderung nicht, stimmt die Zahl der freien Plaetze nicht mehr.
                        d != null -> Inhalt(d, jetzt, stand.meldung.takeUnless { sendet }, belegung = d.belegungGilt || stand.fehler == null)
                        fehler == null -> GrauFlaeche {
                            Text("Diese Veranstaltung gibt es nicht (mehr).", style = Entwurf.body, color = f.ink2)
                        }
                    }
                }
            }
            // Mit oder ohne Leiste dieselbe Seite: Bei einer Absage blendet die Karte um, statt zu springen.
            val seite = remember { movableContentWithReceiverOf<ColumnScope> { inhalt() } }
            // Unten fest: Preis und "Anmelden", angemeldet "Anmeldung ändern" und "Abmelden". Wird es eng, scrollt es mit.
            if (angebot != null && hatFuss(angebot, jetzt)) {
                SeiteMitLeiste(
                    leiste = {
                        Fuss(
                            angebot,
                            jetzt,
                            abmelden.vorgang,
                            aendern = {
                                aktionen.meldungWeg()
                                blatt = AnmeldeArt.AENDERN
                            },
                            abmelden = { frage = true },
                            anmelden = {
                                aktionen.meldungWeg()
                                blatt = AnmeldeArt.NEU
                            },
                        )
                    },
                    scroll = scroll,
                    inhalt = seite,
                )
            } else {
                Column(Modifier.fillMaxSize().verticalScroll(scroll), content = seite)
            }
            // Hinter einem offenen Blatt hoerte es niemand.
            Ansage(stand.ansage.takeUnless { sendet || blatt != null }, warten = BLATT_ZU, gesagt = aktionen.angesagt)
        }
    }

    if (frage && e != null) {
        Rueckfrage(
            titel = VereinLogik.abmeldenFrage(e, jetzt),
            aktion = Veranstaltungen.eventAbmeldenKnopf(e, jetzt),
            abbrechen = { frage = false },
            bestaetigen = {
                frage = false
                aktionen.meldeAb()
            },
        )
    }
    val art = blatt
    if (art != null && angebot != null) {
        // Mit Aenderungen schliesst Wischen das Blatt nicht; erst die Rueckfrage.
        BlattFenster(
            aktionen.melden,
            weg = {
                blatt = null
                aktionen.blattZu()
            },
        ) { AnmeldeBlattInhalt(angebot, art, aktionen.schicke, it) }
    }
}

// ---- Kalender und Teilen ---------------------------------------------------------

/** Das Fenster "Neuer Termin" der Kalender-App, vorausgefuellt; gespeichert wird erst dort. */
private fun zumKalender(context: Context, e: MitgliedEvent) {
    val beginn = Zeit.datum(e.beginn) ?: return
    val ende = e.ende?.let(Zeit::datum) ?: beginn.plusSeconds(2 * 3600)
    val intent = Intent(Intent.ACTION_INSERT)
        .setData(CalendarContract.Events.CONTENT_URI)
        .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, beginn.toEpochMilli())
        .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, ende.toEpochMilli())
        .putExtra(CalendarContract.Events.TITLE, e.titel)
        .putExtra(CalendarContract.Events.EVENT_LOCATION, e.ort)
        .putExtra(CalendarContract.Events.DESCRIPTION, e.beschreibung)
    // Ohne Kalender-App passiert nichts.
    try {
        context.startActivity(intent)
    } catch (_: ActivityNotFoundException) {
    }
}

private fun teilen(context: Context, e: MitgliedEvent) {
    val senden = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, VereinLogik.teilenText(e))
    try {
        context.startActivity(Intent.createChooser(senden, null))
    } catch (_: ActivityNotFoundException) {
    }
}

private fun inKarten(context: Context, ort: String) {
    try {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=" + Uri.encode(ort))))
    } catch (_: ActivityNotFoundException) {
    }
}

// ---- Fussleiste ----------------------------------------------------------------

private fun hatFuss(e: MitgliedEvent, jetzt: Instant): Boolean =
    if (VereinLogik.dabei(e)) Veranstaltungen.eventAenderbar(e, jetzt) || Veranstaltungen.eventAbmeldbar(e, jetzt)
    else Veranstaltungen.eventAnmeldbar(e, jetzt)

@Composable
private fun Fuss(e: MitgliedEvent, jetzt: Instant, vorgang: Knopfvorgang, aendern: () -> Unit, abmelden: () -> Unit, anmelden: () -> Unit) {
    val f = TcmTheme.farben
    if (VereinLogik.dabei(e)) {
        KnopfGruppe(vorgang, inLeiste = true, rot = true) { bild ->
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                if (Veranstaltungen.eventAenderbar(e, jetzt)) {
                    KapselKnopf("Anmeldung ändern", f.blueInk, f.blueSoft, Modifier.weight(1f), gesperrt = vorgang.gesperrt, aktion = aendern)
                }
                if (Veranstaltungen.eventAbmeldbar(e, jetzt)) {
                    KapselKnopf("Abmelden", f.redInk, f.red.copy(alpha = 0.1f), Modifier.weight(1f), bild = bild, aktion = abmelden)
                }
            }
        }
    } else {
        NebenOderUeberKnopf {
            Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(VereinLogik.fussTitel(e), style = Entwurf.schrift(18.sp, FontWeight.Bold), color = f.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (e.mitAnmeldung == true) {
                    Text(
                        "Anmeldeschluss ${Veranstaltungen.eventTagKurz(Veranstaltungen.eventSchluss(e))}",
                        style = Entwurf.footnote,
                        color = f.ink2,
                    )
                }
            }
            KapselKnopf(
                if (Veranstaltungen.eventNurWarteliste(e, 0)) "Auf die Warteliste" else "Anmelden",
                f.onBrand,
                f.blue,
                Modifier,
                breit = 30.dp,
                fett = true,
                aktion = anmelden,
            )
        }
    }
}

/** Erst der Text, dann der Knopf. Ist neben ihm zu wenig Platz, etwa bei grosser Schrift, steht der Text darueber. */
@Composable
private fun NebenOderUeberKnopf(inhalt: @Composable () -> Unit) = Layout(inhalt) { (text, knopf), grenzen ->
    val breite = grenzen.maxWidth
    val rest = breite - knopf.maxIntrinsicWidth(grenzen.maxHeight) - 14.dp.roundToPx()
    // Etwa so breit wie "Anmeldeschluss".
    val neben = rest >= 13.sp.roundToPx() * 7
    val k = knopf.measure(Constraints(minWidth = if (neben) 0 else breite, maxWidth = breite))
    val t = text.measure(Constraints.fixedWidth(if (neben) rest else breite))
    val hoehe = if (neben) maxOf(t.height, k.height) else t.height + 12.dp.roundToPx() + k.height
    layout(breite, hoehe) {
        t.placeRelative(0, if (neben) Alignment.CenterVertically.align(t.height, hoehe) else 0)
        k.placeRelative(breite - k.width, if (neben) Alignment.CenterVertically.align(k.height, hoehe) else hoehe - k.height)
    }
}

/** `bild`: Der Knopf zeigt Laden und Ergebnis selbst, getoent wie sein Grund. */
@Composable
private fun KapselKnopf(
    text: String,
    vorne: Color,
    hinten: Color,
    modifier: Modifier,
    gesperrt: Boolean = false,
    breit: Dp = 12.dp,
    fett: Boolean = false,
    bild: Knopfbild? = null,
    aktion: () -> Unit,
) {
    val druck = rememberKnopfdruck(gesperrt, vorgang = bild?.vorgang)
    val stil = Entwurf.schrift(17.sp, if (fett) FontWeight.Bold else FontWeight.SemiBold)
    Box(
        modifier
            .heightIn(min = 52.dp)
            .druckbar(druck, aktion)
            .eintauchen(druck, CircleShape, hinten, bild = bild, getoent = vorne)
            .then(if (bild != null) Modifier.ladezustand(bild) else Modifier)
            .padding(horizontal = breit),
        contentAlignment = Alignment.Center,
    ) {
        if (bild != null) Knopfaufschrift(text, vorne, bild, stil) else Text(text, style = stil, color = vorne, maxLines = 1)
    }
}

// ---- Inhalt --------------------------------------------------------------------

@Composable
private fun Inhalt(d: VeranstaltungDetail, jetzt: Instant, meldung: String?, belegung: Boolean) {
    val f = TcmTheme.farben
    val e = d.event
    val dabei = VereinLogik.dabei(e)
    val abgesagt = e.stand == "abgesagt"
    Kopf(e, jetzt)
    Spacer(Modifier.height(16.dp))
    if (!abgesagt) {
        Vereinsbild(veranstaltungsbild(e), Modifier.clip(RoundedCornerShape(18.dp)), format = 3.2f, licht = !Veranstaltungen.eventVorbei(e, jetzt))
        Spacer(Modifier.height(16.dp))
    }

    val still = ruhig()
    AnimatedContent(
        targetState = d,
        contentKey = { it.event.stand to it.event.meinStand },
        transitionSpec = {
            val nachgerueckt = initialState.event.meinStand == "wartend" && targetState.event.meinStand == "angemeldet"
            val dauer = if (still) 0 else if (nachgerueckt) 300 else 250
            (fadeIn(tween(dauer)) togetherWith fadeOut(tween(dauer))).using(null)
        },
        label = "Deine Anmeldung",
    ) { detail ->
        when {
            detail.event.stand == "abgesagt" -> StatusKarte(Icons.Filled.Close, "Diese Veranstaltung ist abgesagt.", art = StatusArt.ROT)
            VereinLogik.dabei(detail.event) -> MeinStand(detail, jetzt)
            detail.event.mitAnmeldung != true -> StatusKarte(Icons.Filled.Check, "Ohne Anmeldung – komm einfach vorbei.", art = StatusArt.BLAU)
        }
    }

    meldung?.let {
        // Warteliste statt Zusage: ein gruener Haken saehe nach dem aus, was gerade nicht geklappt hat.
        val wartet = e.meinStand == "wartend"
        val farbe = if (wartet) f.ink2 else f.greenInk
        Row(
            Modifier.padding(top = 14.dp).semantics(mergeDescendants = true) {},
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(if (wartet) Symbol.sanduhr else Icons.Filled.CheckCircle, contentDescription = null, tint = farbe, modifier = Modifier.size(18.dp))
            Text(it, style = Entwurf.subheadline, color = farbe)
        }
    }

    Eckdaten(d, jetzt, belegung, Modifier.padding(top = 14.dp))

    val text = e.beschreibung?.trim()
    if (!text.isNullOrEmpty()) {
        AbschnittKopf("Beschreibung", Modifier.padding(top = 26.dp, bottom = 8.dp))
        Text(text, style = Entwurf.schrift(17.sp).copy(lineHeight = 26.sp), color = f.ink)
    }

    if (!abgesagt && !dabei && e.mitAnmeldung == true && !Veranstaltungen.eventAnmeldbar(e, jetzt)) {
        Spacer(Modifier.height(22.dp))
        GrauFlaeche { Text(VereinLogik.nichtsZuTun(e, jetzt), style = Entwurf.body, color = f.ink2) }
    } else if (Veranstaltungen.eventAnmeldbar(e, jetzt)) {
        Veranstaltungen.eventGebuehrHinweis(d.angebot)?.let {
            Text(it, style = Entwurf.footnote, color = f.ink2, modifier = Modifier.padding(top = 22.dp))
        }
    }
}

/** Wie im Entwurf: mittig die Datumskachel, darunter gross der Titel und klein die Art; abgesagt mit rotem Kicker. */
@Composable
private fun Kopf(e: MitgliedEvent, jetzt: Instant) {
    val f = TcmTheme.farben
    val abgesagt = e.stand == "abgesagt"
    val k = Veranstaltungen.eventDatumKachel(e.beginn)
    val farbe = if (abgesagt) f.muted else f.blueInk
    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        GedeckelteSchrift {
            Column(
                Modifier
                    .padding(bottom = 12.dp)
                    .size(width = 76.dp, height = 80.dp)
                    .background(if (abgesagt) f.chip else f.blueSoft, RoundedCornerShape(18.dp))
                    .clearAndSetSemantics {},
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                Text(k.monat.uppercase(), style = Entwurf.schrift(14.sp, FontWeight.Bold), color = farbe)
                Text(k.tag, style = Entwurf.schrift(36.sp, FontWeight.ExtraBold).copy(fontFeatureSettings = "tnum", lineHeight = 40.sp), color = farbe)
            }
        }
        val kicker = when {
            abgesagt -> "Abgesagt" to f.redInk
            Veranstaltungen.eventVorbei(e, jetzt) -> "Vorbei" to f.ink2
            else -> null
        }
        kicker?.let { (text, tinte) ->
            Text(text.uppercase(), style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.8.sp), color = tinte)
        }
        Text(
            e.titel ?: "",
            style = Entwurf.schrift(32.sp, FontWeight.ExtraBold, (-0.6).sp).mitTrennung(),
            color = f.ink,
            textAlign = TextAlign.Center,
            modifier = Modifier.semantics { heading() },
        )
        Text(
            Veranstaltungen.artLabel[e.art ?: ""] ?: "Veranstaltung",
            style = Entwurf.schrift(16.sp),
            color = f.ink2,
            modifier = Modifier.padding(top = 2.dp),
        )
    }
}

/** Gelb "deins", rot abgesagt, hellblau ohne Anmeldung, blau umrandet die Warteliste. */
enum class StatusArt { GOLD, ROT, BLAU, GRAU }

@Composable
private fun StatusKarte(symbol: ImageVector, titel: String, zeilen: List<String> = emptyList(), art: StatusArt) {
    val f = TcmTheme.farben
    val grund = when (art) {
        StatusArt.GOLD -> f.goldSoft
        StatusArt.ROT -> f.red.copy(alpha = 0.1f)
        StatusArt.BLAU, StatusArt.GRAU -> f.blueSoft
    }
    val rand = when (art) {
        StatusArt.GOLD -> f.goldLine
        StatusArt.GRAU -> f.blue.copy(alpha = 0.3f)
        else -> null
    }
    val kreis = when (art) {
        StatusArt.GOLD -> f.gold
        StatusArt.ROT -> f.red
        StatusArt.BLAU -> Color.Transparent
        StatusArt.GRAU -> f.blue
    }
    val tinte = when (art) {
        StatusArt.GOLD -> f.onGold
        StatusArt.BLAU -> f.blueInk
        else -> f.onBrand
    }
    val text = when (art) {
        StatusArt.GOLD -> f.goldInk
        StatusArt.ROT -> f.redInk
        else -> f.blueInk
    }
    val form = RoundedCornerShape(18.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .background(grund, form)
            .then(if (rand != null) Modifier.border(1.5.dp, rand, form) else Modifier)
            .padding(16.dp)
            // Vorgelesen wird ein neuer Stand einmal von der Seite, nicht noch von hier ([VeranstaltungStand.ansage]).
            .semantics(mergeDescendants = true) {},
        verticalAlignment = if (zeilen.isEmpty()) Alignment.CenterVertically else Alignment.Top,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        val groesse = if (art == StatusArt.BLAU) 20.dp else 34.dp
        Box(Modifier.size(groesse).background(kreis, CircleShape), contentAlignment = Alignment.Center) {
            Icon(symbol, contentDescription = null, tint = tinte, modifier = Modifier.size(18.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(titel, style = Entwurf.schrift(17.sp, FontWeight.Bold), color = if (art == StatusArt.BLAU) f.blueInk else f.ink)
            for (z in zeilen) Text(z, style = Entwurf.subheadline, color = text)
        }
    }
}

@Composable
private fun MeinStand(d: VeranstaltungDetail, jetzt: Instant) {
    val e = d.event
    val wartet = e.meinStand == "wartend"
    val zeilen = buildList {
        add(Veranstaltungen.eventPersonenText(e.meineBegleitpersonen ?: 0))
        if (wartet) {
            add(
                if (Veranstaltungen.eventSchlussVorbei(e, jetzt)) "Der Anmeldeschluss ist vorbei. Du bist nicht nachgerückt."
                else Veranstaltungen.eventWartelisteText(d.wartePlatz, e.warteliste ?: 0),
            )
        } else {
            VereinLogik.meineGebuehr(e)?.let { add(it) }
        }
        e.meineBemerkung?.trim()?.takeIf { it.isNotEmpty() }?.let { add("Bemerkung: $it") }
    }
    StatusKarte(
        if (wartet) Symbol.sanduhr else Icons.Filled.Check,
        if (wartet) "Du stehst auf der Warteliste" else "Du bist angemeldet",
        zeilen,
        if (wartet) StatusArt.GRAU else StatusArt.GOLD,
    )
}

// ---- Eckdaten ------------------------------------------------------------------

/** Die Eckdaten wie im Entwurf: Symbol, Text und grau der Zusatz, dazwischen eine feine Linie. */
@Composable
private fun Eckdaten(d: VeranstaltungDetail, jetzt: Instant, belegung: Boolean, modifier: Modifier) {
    val context = LocalContext.current
    val e = d.event
    val abgesagt = e.stand == "abgesagt"
    val (tag, uhr) = VereinLogik.tagUndUhr(e)
    Column(modifier.fillMaxWidth()) {
        Eckzeile(Symbol.uhr, tag, uhr.takeIf { it.isNotEmpty() }, durch = abgesagt)
        e.ort?.trim()?.takeIf { it.isNotEmpty() }?.let { ort ->
            Trennlinie(38.dp)
            Eckzeile(Symbol.ort, ort, durch = abgesagt, verweis = if (abgesagt) null else "In Karten öffnen" to { inKarten(context, ort) })
        }
        val fee = e.gebuehrCent
        if (fee != null && fee != 0) {
            Trennlinie(38.dp)
            Eckzeile(Symbol.euro, "${Geld.formatCents(fee)} pro Person", VereinLogik.preisHinweis(d.angebot, jetzt))
        }
        val h = e.stunden
        if (e.art == "arbeitseinsatz" && h != null) {
            Trennlinie(38.dp)
            Eckzeile(
                Symbol.werkzeug,
                "${Veranstaltungen.stundenText(h)} Stunden Arbeitsdienst",
                "Werden gutgeschrieben, sobald der Vorstand deine Teilnahme bestätigt.",
            )
        }
        if (e.mitAnmeldung == true) {
            Trennlinie(38.dp)
            Eckzeile(
                Symbol.sanduhr,
                "Anmeldeschluss ${VereinLogik.tagLang(Veranstaltungen.eventSchluss(e))}",
                if (!abgesagt && (e.gebuehrCent ?: 0) != 0 && e.meinStand == "angemeldet") "Wer sich danach abmeldet, zahlt trotzdem." else null,
            )
            if (!abgesagt && belegung) {
                Trennlinie(38.dp)
                Eckzeile(Symbol.raster, VereinLogik.platzText(e))
            }
        }
    }
}

@Composable
private fun Eckzeile(
    symbol: ImageVector,
    titel: String,
    zusatz: String? = null,
    durch: Boolean = false,
    verweis: Pair<String, () -> Unit>? = null,
) {
    val f = TcmTheme.farben
    val strich = if (durch) TextDecoration.LineThrough else null
    Row(
        Modifier.fillMaxWidth().padding(vertical = 14.dp).semantics(mergeDescendants = true) {},
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Icon(symbol, contentDescription = null, tint = f.ink2, modifier = Modifier.padding(top = 2.dp).size(22.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(titel, style = Entwurf.schrift(18.sp).copy(textDecoration = strich), color = f.ink)
            zusatz?.let { Text(it, style = Entwurf.subheadline, color = f.ink2) }
            verweis?.let { (text, aktion) ->
                Text(
                    text,
                    style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
                    color = f.blueInk,
                    modifier = Modifier.clickable(role = Role.Button, onClick = aktion),
                )
            }
        }
    }
}

// ---- Die Anmeldekarte ------------------------------------------------------------

private const val MAX_BEGLEITUNG = 20
private const val MAX_BEMERKUNG = 500

/**
 * Anmelden oder die Anmeldung aendern als Blatt: Kicker, gross der Titel,
 * rund ✕; "Wer kommt", die Bemerkung, unten der grosse Knopf. Schlaegt es
 * fehl, bleibt das Blatt offen und zeigt den Grund am Knopf; klappt es, zeigt
 * der Knopf den Haken, dann schliesst das Blatt. So, ohne das Blatt selbst,
 * zeichnen es auch die Bildschirmfotos.
 */
@Composable
fun AnmeldeBlattInhalt(
    aktuell: MitgliedEvent,
    art: AnmeldeArt,
    schicke: Absenden,
    blatt: Blatt,
) {
    val f = TcmTheme.farben
    val vorgang = blatt.vorgang
    // Dahinter ist nach dem Absenden schon neu geladen.
    val e = blatt.fest(aktuell)
    val arbeitsdienst = e.art == "arbeitseinsatz"
    var aendern by rememberSaveable { mutableStateOf(art == AnmeldeArt.AENDERN) }
    var begleitung by rememberSaveable { mutableIntStateOf(if (aendern) e.meineBegleitpersonen ?: 0 else 0) }
    var bemerkung by rememberSaveable { mutableStateOf(if (aendern) e.meineBemerkung ?: "" else "") }
    // Was man in diesem Blatt angefasst hat, bleibt, auch wenn es zufaellig dem Stand von davor gleicht.
    var begleitungGewaehlt by rememberSaveable { mutableStateOf(false) }
    var bemerkungGetippt by rememberSaveable { mutableStateOf(false) }
    val geaendert = if (aendern) {
        begleitung != (e.meineBegleitpersonen ?: 0) || bemerkung.trim() != e.meineBemerkung.orEmpty().trim()
    } else {
        begleitung != 0 || bemerkung.isNotEmpty()
    }
    // Ein Versuch blieb ohne Antwort: Vielleicht gilt schon der, auch wenn die Eingabe wieder zurueck ist.
    var offen by blatt.merken("offen") { false }
    BlattSchutz(blatt, ungesichert = geaendert)
    val haptik = LocalHapticFeedback.current
    LaunchedEffect(vorgang.stand) {
        if (vorgang.stand != Knopfstand.Erfolg) return@LaunchedEffect
        // Es kam anders als angekuendigt: ohne Haken, die Seite sagt es. Zu spueren ist nur eine Zusage.
        if (aktuell.meinStand == "angemeldet") vorgang.spueren(haptik)
        blatt.weg()
    }
    val a = Anmeldung(neu = !aendern, begleitung, bemerkung.trim())
    // Ein Versuch von davor kam an, auch nach einem Prozessende. Wer hier schon etwas angefasst hat, aendert ihn.
    LaunchedEffect(e) {
        if (!VereinLogik.dabei(e)) return@LaunchedEffect
        val unberuehrt = !begleitungGewaehlt && !bemerkungGetippt
        if (!aendern && vorgang.stand == Knopfstand.Ruhe && unberuehrt) return@LaunchedEffect blatt.weg()
        aendern = true
        // Unberuehrte Felder zeigen, was jetzt gilt: Sonst schriebe das Blatt den Stand von davor zurueck.
        if (!begleitungGewaehlt) begleitung = e.meineBegleitpersonen ?: 0
        if (!bemerkungGetippt) bemerkung = e.meineBemerkung.orEmpty()
    }

    val absenden: () -> Unit = {
        val erwartet = if (aendern) e.meinStand else if (Veranstaltungen.eventNurWarteliste(e, begleitung)) "wartend" else "angemeldet"
        vorgang.senden { schicke(a, erwartet).also { if ((it as? Knopfstand.Gescheitert)?.fehler?.ohneAntwort == true) offen = true } }
    }

    SeiteMitLeiste(
        leiste = {
            KnopfGruppe(vorgang, inLeiste = true) {
                GrossKnopf(
                    if (aendern) "Änderung speichern" else Veranstaltungen.eventAnmeldenKnopf(e, begleitung),
                    // Wurde aus dem Anmelden ein Aendern, sperrt er nicht unter den Fingern.
                    gesperrt = art == AnmeldeArt.AENDERN && !geaendert && !offen,
                    bild = it,
                    aktion = absenden,
                )
            }
        },
        modifier = Modifier.imePadding(),
        fuellt = false,
    ) {
        Column(
            Modifier
                .padding(horizontal = 20.dp)
                .padding(top = 12.dp, bottom = 20.dp),
        ) {
            Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        (if (aendern) "Anmeldung ändern" else if (arbeitsdienst) "Für den Arbeitsdienst anmelden" else "Anmelden").uppercase(),
                        style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.6.sp),
                        color = f.blueInk,
                    )
                    Text(
                        e.titel ?: "",
                        style = Entwurf.schrift(30.sp, FontWeight.ExtraBold, (-0.6).sp).mitTrennung(),
                        color = f.ink,
                        modifier = Modifier.semantics { heading() },
                    )
                    Text(Veranstaltungen.eventZeitText(e.beginn, e.ende), style = Entwurf.schrift(16.sp), color = f.ink2)
                }
                RunderKnopf(Icons.Filled.Close, "Schließen", groesse = 36.dp, farbe = f.ink2, gesperrt = blatt.laeuft, aktion = blatt::zurueck)
            }
            Spacer(Modifier.height(24.dp))

            AbschnittKopf("Wer kommt", Modifier.padding(bottom = 6.dp))
            // Gelb heisst "deins": der eigene Kreis mit "Du".
            Row(
                Modifier.fillMaxWidth().padding(vertical = 14.dp).semantics(mergeDescendants = true) {},
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                NamensKreis(art = KreisArt.DU, groesse = 44.dp)
                Text("Du", style = Entwurf.schrift(18.sp, FontWeight.SemiBold), color = f.ink, modifier = Modifier.weight(1f))
                Text("meldest dich an", style = Entwurf.subheadline, color = f.ink2)
            }
            if (e.begleitpersonenErlaubt == true) {
                Trennlinie(0.dp)
                Row(
                    Modifier.fillMaxWidth().eingabenStehen(vorgang).padding(vertical = 16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    Box(Modifier.size(44.dp).background(f.blueSoft, CircleShape), contentAlignment = Alignment.Center) {
                        Icon(Symbol.personen2, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(22.dp))
                    }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text("Begleitpersonen", style = Entwurf.schrift(18.sp, FontWeight.SemiBold), color = f.ink)
                        Text(VereinLogik.begleitHinweis(e), style = Entwurf.subheadline, color = f.ink2)
                    }
                    MengenKapsel(
                        menge = begleitung,
                        weniger = "Eine Begleitperson weniger",
                        mehr = "Eine Begleitperson mehr",
                        zahlBeschreibung = "$begleitung ${if (begleitung == 1) "Begleitperson" else "Begleitpersonen"}",
                        minusAus = begleitung <= 0,
                        plusAus = begleitung >= MAX_BEGLEITUNG,
                        zahlFarbe = f.blueInk,
                        aendern = vorgang.eingabe {
                            begleitung = (begleitung + it).coerceIn(0, MAX_BEGLEITUNG)
                            begleitungGewaehlt = true
                        },
                    )
                }
            }
            if (!aendern && Veranstaltungen.eventNurWarteliste(e, begleitung)) {
                Text(VereinLogik.wartelisteVorab(begleitung), style = Entwurf.subheadline, color = f.ink2, modifier = Modifier.padding(top = 4.dp))
            }

            RahmenFeld(
                "Bemerkung (freiwillig)",
                bemerkung,
                vorgang.eingabe {
                    bemerkung = it.take(MAX_BEMERKUNG)
                    bemerkungGetippt = true
                },
                Modifier.eingabenStehen(vorgang).padding(top = 22.dp),
                hinweis = if (arbeitsdienst) "z. B. komme erst um 10 Uhr" else "z. B. vegetarisch",
                stil = FeldStil.GRAU,
                zeilen = 1..4,
            )

            val fee = e.gebuehrCent
            val h = e.stunden
            if (fee != null && fee != 0) {
                Column(
                    Modifier
                        .padding(top = 22.dp)
                        .fillMaxWidth()
                        .background(f.chip, RoundedCornerShape(16.dp))
                        .padding(16.dp)
                        .semantics(mergeDescendants = true) {},
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            "${begleitung + 1} ${if (begleitung == 0) "Person" else "Personen"} × ${Geld.formatCents(fee)}",
                            style = Entwurf.schrift(16.sp),
                            color = f.ink,
                            modifier = Modifier.weight(1f),
                        )
                        Text(
                            Geld.formatCents(Veranstaltungen.eventGebuehrCents(fee, begleitung)),
                            style = Entwurf.schrift(17.sp, FontWeight.Bold).copy(fontFeatureSettings = "tnum"),
                            color = f.ink,
                        )
                    }
                    Veranstaltungen.eventGebuehrHinweis(e, begleitung)?.let { Text(it, style = Entwurf.footnote, color = f.ink2) }
                }
            } else if (arbeitsdienst && h != null && h > 0) {
                Row(
                    Modifier
                        .padding(top = 22.dp)
                        .fillMaxWidth()
                        .background(f.blueSoft, RoundedCornerShape(16.dp))
                        .padding(16.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Icon(Symbol.werkzeug, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(20.dp))
                    Text(
                        buildAnnotatedString {
                            withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append("+${Veranstaltungen.stundenText(h)} Stunden") }
                            append(" für dich, sobald der Termin vorbei ist und du dabei warst.")
                        },
                        style = Entwurf.subheadline,
                        color = f.blueInk,
                    )
                }
            }
        }
    }
}
