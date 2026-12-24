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
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetValue
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.AbschnittKopf
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.Erledigt
import de.tcmuckensturm.app.bildschirme.ErledigtStil
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.GrauFlaeche
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.KreisArt
import de.tcmuckensturm.app.bildschirme.NamensKreis
import de.tcmuckensturm.app.bildschirme.NurFuerMitglieder
import de.tcmuckensturm.app.bildschirme.NurFuerMitgliederAnsicht
import de.tcmuckensturm.app.bildschirme.NurMitglieder
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.RunderKnopf
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.ZurueckKopf
import de.tcmuckensturm.app.bildschirme.mitTrennung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.VeranstaltungDetail
import de.tcmuckensturm.app.daten.Vereinsdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Radius
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Veranstaltungen
import java.time.Instant
import de.tcmuckensturm.kern.Zeit
import kotlinx.coroutines.delay
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

data class VeranstaltungStand(
    val detail: VeranstaltungDetail? = null,
    val fehler: String? = null,
    val laedt: Boolean = true,
    val aktualisiert: Boolean = false,
    /** Hier statt in der Anmeldung: die baut sich nach einer Aenderung neu auf, die Meldung bleibt. */
    val meldung: Vereinsdaten.Ergebnis? = null,
    val laeuft: Boolean = false,
)

class VeranstaltungModell(private val daten: Vereinsdaten, private val id: String) : ViewModel() {
    var stand by mutableStateOf(VeranstaltungStand())
        private set
    private var anfrage = 0

    init {
        laden(nachladen = false)
    }

    fun laden(nachladen: Boolean) {
        viewModelScope.launch { ladenUndWarten(nachladen) }
    }

    private suspend fun ladenUndWarten(nachladen: Boolean) {
        // Eine späte Antwort darf keine neuere Zusage oder Abmeldung überschreiben.
        val nummer = ++anfrage
        if (nachladen) stand = stand.copy(aktualisiert = true)
        stand = try {
            val neu = daten.veranstaltung(id)
            if (nummer != anfrage) return
            val nachgerueckt = stand.detail?.event?.meinStand == "wartend" && neu?.event?.meinStand == "angemeldet"
            stand.copy(detail = neu, fehler = null, meldung = if (nachgerueckt) null else stand.meldung)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (nummer != anfrage) return
            stand.copy(fehler = Meldung.aus(e).text)
        }
        stand = stand.copy(laedt = false, aktualisiert = false)
    }

    fun meldungWeg() {
        stand = stand.copy(meldung = null)
    }

    /** Anmelden oder aendern aus dem Blatt: das Ergebnis geht an das Blatt zurueck, die Seite laedt erst mit `fertig`. */
    fun schicke(neu: Boolean, begleitpersonen: Int, bemerkung: String, ergebnis: (Vereinsdaten.Ergebnis) -> Unit) {
        viewModelScope.launch {
            ergebnis(if (neu) daten.meldeAn(id, begleitpersonen, bemerkung) else daten.aendereAnmeldung(id, begleitpersonen, bemerkung))
        }
    }

    /** Das Blatt ist zu: die Meldung steht auf der Seite, der eigene Stand wird neu geladen. */
    fun fertig(r: Vereinsdaten.Ergebnis) {
        stand = stand.copy(meldung = r)
        laden(nachladen = false)
    }

    fun meldeAb() {
        if (stand.laeuft) return
        stand = stand.copy(laeuft = true)
        viewModelScope.launch {
            val r = daten.meldeAb(id)
            stand = stand.copy(laeuft = false, meldung = r)
            if (r.ok) ladenUndWarten(nachladen = false)
        }
    }
}

/** Was die Seite bei einer Handlung aufruft. */
class VeranstaltungAktionen(
    val zurueck: () -> Unit = {},
    val nachladen: () -> Unit = {},
    val meldungWeg: () -> Unit = {},
    /** Neu (true) oder aendern, Begleitpersonen, Bemerkung; das Ergebnis geht ans Blatt. */
    val schicke: (Boolean, Int, String, (Vereinsdaten.Ergebnis) -> Unit) -> Unit = { _, _, _, _ -> },
    val fertig: (Vereinsdaten.Ergebnis) -> Unit = {},
    val meldeAb: () -> Unit = {},
)

@Composable
fun VeranstaltungBildschirm(id: String, zurueck: () -> Unit) {
    val sitzung = LocalSitzung.current
    val modell = viewModel(key = "veranstaltung-$id") { VeranstaltungModell(Vereinsdaten(sitzung.client), id) }
    val ich by sitzung.ich.collectAsState()
    VeranstaltungSeite(
        stand = modell.stand,
        jetzt = Instant.now(),
        aktionen = VeranstaltungAktionen(
            zurueck = zurueck,
            nachladen = { modell.laden(nachladen = true) },
            meldungWeg = modell::meldungWeg,
            schicke = modell::schicke,
            fertig = modell::fertig,
            meldeAb = modell::meldeAb,
        ),
        mitglied = ich?.mitglied,
        nurMitglieder = { NurFuerMitglieder(it) },
    )
}

/** Welches Blatt offen ist: neu anmelden oder die bestehende Anmeldung aendern. */
enum class AnmeldeArt { NEU, AENDERN }

@Composable
fun VeranstaltungSeite(
    stand: VeranstaltungStand,
    jetzt: Instant,
    aktionen: VeranstaltungAktionen,
    /** false: kein Mitglied, etwa aus einem geteilten Link. Dann der Weg zum Antrag. */
    mitglied: Boolean? = null,
    nurMitglieder: @Composable (String) -> Unit = { NurFuerMitgliederAnsicht(it, null) {} },
) {
    val f = TcmTheme.farben
    val context = LocalContext.current
    val e = stand.detail?.event
    var blatt by rememberSaveable { mutableStateOf<AnmeldeArt?>(null) }
    var frage by rememberSaveable { mutableStateOf(false) }

    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (e?.meinStand == "wartend" && e.stand != "abgesagt" && !stand.aktualisiert && !stand.laeuft && blatt == null) {
            aktionen.nachladen()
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
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 20.dp)
                    .padding(top = 8.dp, bottom = 28.dp),
            ) {
                val d = stand.detail
                val fehler = stand.fehler.takeIf { mitglied != false }
                fehler?.let {
                    FehlerKarte(it, stand.aktualisiert, aktionen.nachladen)
                    Spacer(Modifier.height(16.dp))
                }
                when {
                    mitglied == false -> nurMitglieder(NurMitglieder.VERANSTALTUNGEN)
                    stand.laedt && d == null -> Ladekreis()
                    d != null -> Inhalt(d, jetzt, stand.meldung)
                    fehler == null -> GrauFlaeche {
                        Text("Diese Veranstaltung gibt es nicht (mehr).", style = Entwurf.body, color = f.ink2)
                    }
                }
            }
        }
        // Unten fest: Preis und "Anmelden", angemeldet "Anmeldung ändern" und "Abmelden".
        e?.let {
            Fuss(
                it,
                jetzt,
                stand.laeuft,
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
    if (art != null && e != null) {
        AnmeldeBlatt(e, art, aktionen.schicke, fertig = aktionen.fertig) { blatt = null }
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

@Composable
private fun Fuss(e: MitgliedEvent, jetzt: Instant, laeuft: Boolean, aendern: () -> Unit, abmelden: () -> Unit, anmelden: () -> Unit) {
    val f = TcmTheme.farben
    val dabei = VereinLogik.dabei(e)
    val aenderbar = dabei && Veranstaltungen.eventAenderbar(e, jetzt)
    val abmeldbar = dabei && Veranstaltungen.eventAbmeldbar(e, jetzt)
    if (dabei && (aenderbar || abmeldbar)) {
        Leiste {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                if (aenderbar) {
                    KapselKnopf("Anmeldung ändern", f.blueInk, f.blueSoft, Modifier.weight(1f), aktion = aendern)
                }
                if (abmeldbar) {
                    KapselKnopf("Abmelden", f.redInk, f.red.copy(alpha = 0.1f), Modifier.weight(1f), laeuft = laeuft, aktion = abmelden)
                }
            }
        }
    } else if (!dabei && Veranstaltungen.eventAnmeldbar(e, jetzt)) {
        Leiste {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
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
}

@Composable
private fun Leiste(inhalt: @Composable () -> Unit) {
    val f = TcmTheme.farben
    Column(Modifier.fillMaxWidth().background(f.bg)) {
        Box(Modifier.fillMaxWidth().height(1.dp).background(f.line))
        Box(Modifier.navigationBarsPadding().padding(horizontal = 20.dp).padding(top = 12.dp, bottom = 8.dp)) { inhalt() }
    }
}

@Composable
private fun KapselKnopf(
    text: String,
    vorne: Color,
    hinten: Color,
    modifier: Modifier,
    laeuft: Boolean = false,
    breit: Dp = 12.dp,
    fett: Boolean = false,
    aktion: () -> Unit,
) {
    Box(
        modifier
            .heightIn(min = 52.dp)
            .clip(CircleShape)
            .background(hinten)
            .clickable(enabled = !laeuft, role = Role.Button, onClick = aktion)
            .padding(horizontal = breit),
        contentAlignment = Alignment.Center,
    ) {
        if (laeuft) {
            CircularProgressIndicator(color = vorne, strokeWidth = 2.dp, modifier = Modifier.size(20.dp))
        } else {
            Text(text, style = Entwurf.schrift(17.sp, if (fett) FontWeight.Bold else FontWeight.SemiBold), color = vorne, maxLines = 1)
        }
    }
}

// ---- Inhalt --------------------------------------------------------------------

@Composable
private fun Inhalt(d: VeranstaltungDetail, jetzt: Instant, meldung: Vereinsdaten.Ergebnis?) {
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

    meldung?.let { m ->
        Row(
            Modifier.padding(top = 14.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(
                if (m.ok) Icons.Filled.CheckCircle else Icons.Filled.Warning,
                contentDescription = null,
                tint = if (m.ok) f.greenInk else f.redInk,
                modifier = Modifier.size(18.dp),
            )
            Text(m.meldung, style = Entwurf.subheadline, color = if (m.ok) f.greenInk else f.redInk)
        }
    }

    Eckdaten(e, jetzt, Modifier.padding(top = 14.dp))

    val text = e.beschreibung?.trim()
    if (!text.isNullOrEmpty()) {
        AbschnittKopf("Beschreibung", Modifier.padding(top = 26.dp, bottom = 8.dp))
        Text(text, style = Entwurf.schrift(17.sp).copy(lineHeight = 26.sp), color = f.ink)
    }

    if (!abgesagt && !dabei && e.mitAnmeldung == true && !Veranstaltungen.eventAnmeldbar(e, jetzt)) {
        Spacer(Modifier.height(22.dp))
        GrauFlaeche { Text(VereinLogik.nichtsZuTun(e, jetzt), style = Entwurf.body, color = f.ink2) }
    } else if (Veranstaltungen.eventAnmeldbar(e, jetzt)) {
        Veranstaltungen.eventGebuehrHinweis(e)?.let {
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
            .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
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
private fun Eckdaten(e: MitgliedEvent, jetzt: Instant, modifier: Modifier) {
    val context = LocalContext.current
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
            Eckzeile(Symbol.euro, "${Geld.formatCents(fee)} pro Person", VereinLogik.preisHinweis(e, jetzt))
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
            if (!abgesagt) {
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
 * fehl, bleibt das Blatt offen und zeigt den Grund; klappt es, wird der Knopf
 * gelb (grau auf der Warteliste), dann schliesst das Blatt.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AnmeldeBlatt(
    e: MitgliedEvent,
    art: AnmeldeArt,
    schicke: (Boolean, Int, String, (Vereinsdaten.Ergebnis) -> Unit) -> Unit,
    fertig: (Vereinsdaten.Ergebnis) -> Unit,
    schliessen: () -> Unit,
) {
    val f = TcmTheme.farben
    var sperre by remember { mutableStateOf(false) }
    val sperrt by rememberUpdatedState(sperre)
    val zustand = rememberModalBottomSheetState(skipPartiallyExpanded = true, confirmValueChange = { it != SheetValue.Hidden || !sperrt })
    ModalBottomSheet(
        onDismissRequest = schliessen,
        sheetState = zustand,
        containerColor = f.bg,
        contentColor = f.ink,
        shape = RoundedCornerShape(topStart = Radius.blatt, topEnd = Radius.blatt),
    ) {
        AnmeldeBlattInhalt(e, art, schicke, fertig, schliessen, gesperrt = { sperre = it })
    }
}

/** Der Inhalt des Blatts, ohne das Blatt selbst - so zeichnen ihn auch die Bildschirmfotos. */
@Composable
fun AnmeldeBlattInhalt(
    e: MitgliedEvent,
    art: AnmeldeArt,
    schicke: (Boolean, Int, String, (Vereinsdaten.Ergebnis) -> Unit) -> Unit,
    fertig: (Vereinsdaten.Ergebnis) -> Unit,
    schliessen: () -> Unit,
    gesperrt: (Boolean) -> Unit = {},
) {
    val f = TcmTheme.farben
    val arbeitsdienst = e.art == "arbeitseinsatz"
    val aendern = art == AnmeldeArt.AENDERN
    var begleitung by rememberSaveable { mutableIntStateOf(if (aendern) e.meineBegleitpersonen ?: 0 else 0) }
    var bemerkung by rememberSaveable { mutableStateOf(if (aendern) e.meineBemerkung ?: "" else "") }
    var fehler by remember { mutableStateOf<String?>(null) }
    var laeuft by remember { mutableStateOf(false) }
    var erledigt by remember { mutableStateOf<Erledigt?>(null) }
    var ergebnis by remember { mutableStateOf<Vereinsdaten.Ergebnis?>(null) }
    var verwerfen by remember { mutableStateOf(false) }
    val geaendert = if (aendern) {
        begleitung != (e.meineBegleitpersonen ?: 0) || bemerkung != (e.meineBemerkung ?: "")
    } else {
        begleitung != 0 || bemerkung.isNotEmpty()
    }
    // Mit Aenderungen schliesst Wischen das Blatt nicht; erst die Rueckfrage.
    LaunchedEffect(geaendert, laeuft, erledigt) { gesperrt(geaendert || laeuft || erledigt != null) }
    val still = ruhig()
    LaunchedEffect(erledigt) {
        val r = ergebnis
        if (erledigt != null && r != null) {
            if (!still) delay(250)
            fertig(r)
            schliessen()
        }
    }

    Column(Modifier.fillMaxWidth().imePadding()) {
        Column(
            Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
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
                RunderKnopf(Icons.Filled.Close, "Schließen", groesse = 36.dp, farbe = f.ink2) {
                    if (geaendert && erledigt == null) verwerfen = true else schliessen()
                }
            }
            Spacer(Modifier.height(24.dp))

            fehler?.let {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .background(f.red.copy(alpha = 0.1f), RoundedCornerShape(16.dp))
                        .padding(14.dp)
                        .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Assertive },
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(Icons.Filled.Warning, contentDescription = null, tint = f.redInk, modifier = Modifier.size(18.dp))
                    Text(it, style = Entwurf.subheadline, color = f.redInk)
                }
                Spacer(Modifier.height(16.dp))
            }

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
                    Modifier.fillMaxWidth().padding(vertical = 16.dp),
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
                    ) { begleitung = (begleitung + it).coerceIn(0, MAX_BEGLEITUNG) }
                }
            }
            if (!aendern && Veranstaltungen.eventNurWarteliste(e, begleitung)) {
                Text(VereinLogik.wartelisteVorab(begleitung), style = Entwurf.subheadline, color = f.ink2, modifier = Modifier.padding(top = 4.dp))
            }

            AbschnittKopf("Bemerkung (freiwillig)", Modifier.padding(top = 22.dp, bottom = 10.dp))
            BasicTextField(
                value = bemerkung,
                onValueChange = { bemerkung = it.take(MAX_BEMERKUNG) },
                textStyle = Entwurf.body.copy(color = f.ink),
                cursorBrush = SolidColor(f.blue),
                maxLines = 4,
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 48.dp)
                    .background(f.chip, RoundedCornerShape(14.dp))
                    .semantics { contentDescription = "Bemerkung" },
                decorationBox = { feld ->
                    Box(Modifier.padding(horizontal = 14.dp, vertical = 13.dp)) {
                        if (bemerkung.isEmpty()) {
                            Text(if (arbeitsdienst) "z. B. komme erst um 10 Uhr" else "z. B. vegetarisch", style = Entwurf.body, color = f.muted)
                        }
                        feld()
                    }
                },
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
        Column(Modifier.fillMaxWidth()) {
            Box(Modifier.fillMaxWidth().height(1.dp).background(f.line))
            GrossKnopf(
                if (aendern) "Änderung speichern" else Veranstaltungen.eventAnmeldenKnopf(e, begleitung),
                Modifier.navigationBarsPadding().padding(horizontal = 20.dp).padding(top = 12.dp, bottom = 8.dp),
                laeuft = laeuft,
                gesperrt = aendern && !geaendert,
                erledigt = erledigt,
            ) {
                if (laeuft || erledigt != null) return@GrossKnopf
                laeuft = true
                fehler = null
                schicke(!aendern, begleitung, bemerkung) { r ->
                    laeuft = false
                    if (r.ok) {
                        // Ob angemeldet oder Warteliste, sagt die Antwort der Datenbank.
                        ergebnis = r
                        erledigt = when {
                            aendern -> Erledigt("Gespeichert")
                            r.warteliste -> Erledigt("Auf der Warteliste", ErledigtStil.WARTELISTE)
                            else -> Erledigt("Angemeldet", ErledigtStil.GELB)
                        }
                    } else {
                        fehler = r.meldung
                    }
                }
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
                schliessen()
            },
        )
    }
}
