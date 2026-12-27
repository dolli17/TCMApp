/*
 * Die Schritte des Onboardings (die Schritt-Komponenten in onboarding.tsx,
 * Bildschirme/Onboarding/OnboardingSchritte.swift der iOS-App)
 *
 * Jeder Schritt haelt sein Formular selbst und ruft beim Weiter erst seine
 * RPC, dann `k.weiter`. Ein Fehler mit Feld steht rot am Feld; sobald man
 * dort tippt, verschwindet er (useFeldfehler).
 *
 * Eingaben mit `retain`: Sie ueberstehen eine neu gebaute Activity, kommen aber
 * nie in deren gespeicherten Zustand - den koennte schon das naechste Konto lesen.
 */

package de.tcmuckensturm.app.bildschirme.onboarding

import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.runtime.withFrameNanos
import de.tcmuckensturm.app.bildschirme.WahlFelder
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.FeldReihe
import de.tcmuckensturm.app.bildschirme.RahmenFeld
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.DatumFeld
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.foundation.clickable
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material3.Icon
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.Icons
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.border
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.retain.retain
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.HakenZeile
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.OnboardingZustand
import de.tcmuckensturm.app.start.PasswortRegeln
import de.tcmuckensturm.app.start.PasswortTexte
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.MandatVorschau
import de.tcmuckensturm.kern.Mandatregeln
import de.tcmuckensturm.kern.OnboardingSchrittKey
import de.tcmuckensturm.kern.Lk
import de.tcmuckensturm.kern.Profil
import java.time.LocalDate
import java.time.ZoneOffset

// ---- Bausteine -------------------------------------------------------------

/** Ein Satz in einem getoenten Kasten: gruen erledigt, rot Warnung, sonst blau (SchrittHinweis in iOS). */
@Composable
private fun SchrittHinweis(text: String, ok: Boolean = false, warnung: Boolean = false) {
    val f = TcmTheme.farben
    val ton = if (ok) f.green else if (warnung) f.red else f.blue
    Row(
        Modifier
            .fillMaxWidth()
            .background(ton.copy(alpha = 0.1f), RoundedCornerShape(16.dp))
            .padding(14.dp)
            .semantics(mergeDescendants = true) {},
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(
            if (ok) Icons.Filled.CheckCircle else if (warnung) Icons.Filled.Warning else Icons.Filled.Info,
            contentDescription = null,
            tint = if (ok) f.greenInk else if (warnung) f.redInk else f.blueInk,
            modifier = Modifier.size(20.dp),
        )
        Text(text, style = Entwurf.schrift(15.sp), color = if (ok) f.greenInk else if (warnung) f.redInk else f.ink)
    }
}

/** Grauer Satz unter einem Abschnitt (footer in iOS). */
@Composable
private fun Fuss(text: String) {
    Text(text, style = Entwurf.footnote, color = TcmTheme.farben.ink2, modifier = Modifier.padding(horizontal = 4.dp))
}

/** Ein runder Haken: blau gefuellt oder leerer Kreis. */
@Composable
private fun RundHaken(an: Boolean, groesse: Dp = 26.dp) {
    val f = TcmTheme.farben
    if (an) {
        Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = f.blue, modifier = Modifier.size(groesse))
    } else {
        Box(Modifier.padding(2.dp).size(groesse - 4.dp).border(1.5.dp, f.line2, CircleShape))
    }
}

// ---- Passwort ---------------------------------------------------------------

@Composable
fun SchrittPasswort(k: OnboardingKontext) {
    if (k.zustand.erledigt(OnboardingSchrittKey.PASSWORT)) {
        SchrittHinweis("Dein Passwort ist gesetzt.", ok = true)
        OnboardingKnoepfe(k, speichern = k.weiter)
        return
    }
    var passwort by retain { mutableStateOf("") }
    var wiederholung by retain { mutableStateOf("") }
    var fehler by remember { mutableStateOf<Profil.Fehler?>(null) }

    val speichern: suspend () -> Ergebnis = speichern@{
        // Dieselben Regeln wie "Passwort festlegen".
        PasswortRegeln.pruefen(passwort, wiederholung)?.let { text ->
            fehler = Profil.Fehler(if (text == PasswortTexte.ZU_KURZ) "passwort" else "wiederholung", text)
            return@speichern Ergebnis.erfolg("")
        }
        k.aktionen.passwortSpeichern(passwort)?.let { text ->
            fehler = Profil.Fehler("passwort", text)
            return@speichern Ergebnis.erfolg("")
        }
        k.weiter()
    }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        RahmenFeld(
            "Neues Passwort", passwort, { if (fehler?.feld == "passwort") fehler = null; passwort = it },
            geheim = true, inhaltsTyp = ContentType.NewPassword,
            fehler = fehler?.takeIf { it.feld == "passwort" }?.meldung,
            tastatur = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Next),
        )
        RahmenFeld(
            "Passwort wiederholen", wiederholung, { if (fehler?.feld == "wiederholung") fehler = null; wiederholung = it },
            geheim = true, inhaltsTyp = ContentType.NewPassword,
            fehler = fehler?.takeIf { it.feld == "wiederholung" }?.meldung,
            tastatur = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Done),
        )
        Fuss(PasswortTexte.SETZEN_UNTERZEILE)
    }
    OnboardingKnoepfe(k, speichern = speichern)
}

// ---- Stammdaten -------------------------------------------------------------

@Composable
fun SchrittStammdaten(k: OnboardingKontext) {
    val werte = retain { mutableStateMapOf<String, String>().apply { putAll(OnboardingLogik.stammdatenWerte(k.zustand.profil)) } }
    var fehler by remember { mutableStateOf<Profil.Fehler?>(null) }

    val felder = remember { OnboardingLogik.stammdatenFelder.associateWith { BringIntoViewRequester() } }

    suspend fun zeigeFehler(f: Profil.Fehler) {
        fehler = f
        withFrameNanos { }
        felder.getValue(f.feld).bringIntoView()
    }

    val setzen: (String, String) -> Unit = { name, wert ->
        fehler = OnboardingLogik.restfehler(fehler, name, wert)
        werte[name] = wert
    }
    val fehlerText = { name: String -> fehler?.takeIf { it.feld == name }?.meldung }

    @Composable
    fun Feld(
        name: String,
        label: String,
        modifier: Modifier = Modifier,
        hinweis: String? = null,
        inhalt: ContentType? = null,
        tastatur: KeyboardType = KeyboardType.Text,
        gross: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    ) = RahmenFeld(
        label = label,
        wert = werte[name] ?: "",
        aendern = { setzen(name, it) },
        modifier = modifier.bringIntoViewRequester(felder.getValue(name)),
        hinweis = hinweis,
        fehler = fehlerText(name),
        inhaltsTyp = inhalt,
        tastatur = KeyboardOptions(capitalization = gross, keyboardType = tastatur, imeAction = ImeAction.Next),
    )

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        KleinKopf("Person", Modifier.padding(top = 6.dp))
        FeldReihe { breite ->
            Feld("vorname", "Vorname", breite(null), inhalt = ContentType.PersonFirstName, gross = KeyboardCapitalization.Words)
            Feld("nachname", "Nachname", breite(null), inhalt = ContentType.PersonLastName, gross = KeyboardCapitalization.Words)
        }
        Feld("titel", "Titel (freiwillig)", inhalt = ContentType.PersonNamePrefix)
        // Das Geburtsdatum (1900 bis heute); ohne Wert beginnt der Kalender 1970.
        DatumFeld(
            "Geburtsdatum",
            werte["geburtsdatum"] ?: "",
            { setzen("geburtsdatum", it) },
            modifier = Modifier.bringIntoViewRequester(felder.getValue("geburtsdatum")),
            rahmen = true,
            fehler = fehlerText("geburtsdatum"),
            vorschlag = LocalDate.of(1970, 1, 1),
            von = LocalDate.of(1900, 1, 1),
            bis = LocalDate.now(ZoneOffset.UTC),
        )
        Column(Modifier.bringIntoViewRequester(felder.getValue("geschlecht")), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
                "Geschlecht",
                style = Entwurf.caption,
                color = TcmTheme.farben.ink2,
                modifier = Modifier.padding(top = 4.dp).clearAndSetSemantics {},
            )
            WahlFelder(
                OnboardingLogik.geschlechter,
                werte["geschlecht"],
                { setzen("geschlecht", it) },
                Modifier.semantics { contentDescription = "Geschlecht" }.selectableGroup(),
            )
            fehlerText("geschlecht")?.let { Text(it, style = Entwurf.footnote, color = TcmTheme.farben.redInk) }
        }

        KleinKopf("Adresse", Modifier.padding(top = 10.dp))
        Feld("strasse", "Straße", inhalt = ContentType.AddressStreet, gross = KeyboardCapitalization.Words)
        FeldReihe { breite ->
            Feld("plz", "PLZ", breite(110.dp), inhalt = ContentType.PostalCode, tastatur = KeyboardType.Number)
            Feld("ort", "Ort", breite(null), inhalt = ContentType.AddressLocality, gross = KeyboardCapitalization.Words)
        }

        KleinKopf("Kontakt", Modifier.padding(top = 10.dp))
        Feld("telefon", "Telefon", hinweis = "Festnetz", inhalt = ContentType.PhoneNumber, tastatur = KeyboardType.Phone)
        Feld("mobil", "Mobil", inhalt = ContentType.PhoneNumber, tastatur = KeyboardType.Phone)
        RahmenFeld("E-Mail", k.zustand.profil.email ?: "", {}, gesperrt = true)
        Fuss("Telefon oder Mobil genügt. Die E-Mail-Adresse ist dein Login; ändern kann sie der Vorstand.")
    }
    OnboardingKnoepfe(k) knoepfe@{
        // Erst am Feld zeigen, was fehlt; das Geburtsdatum geht als JJJJ-MM-TT.
        val geburtstag = when (val p = OnboardingLogik.pruefeStammdaten(werte.toMap())) {
            is OnboardingLogik.Pruefung.Fehler -> {
                zeigeFehler(p.fehler)
                return@knoepfe Ergebnis.erfolg("")
            }
            is OnboardingLogik.Pruefung.Ok -> p.geburtstag
        }
        val r = k.aktionen.speichereStammdaten(werte.toMap() + ("geburtsdatum" to geburtstag))
        fehler = null
        val feld = r.feld
        when {
            r.ok -> k.weiter()
            feld != null && feld in felder -> {
                zeigeFehler(Profil.Fehler(feld, r.meldung))
                Ergebnis.erfolg("")
            }
            else -> r
        }
    }
}

// ---- Rechtliches ------------------------------------------------------------

@Composable
fun SchrittRechtliches(k: OnboardingKontext) {
    val f = TcmTheme.farben
    val dokumente = k.zustand.dokumente
    // Kommt eine neue Fassung herein, sind die Haken wieder leer.
    val haken = retain(dokumente.map { "${it.code}${it.fassung}" }) { mutableStateMapOf<String, Boolean>() }
    Column {
        Box(Modifier.fillMaxWidth().padding(vertical = 16.dp), contentAlignment = Alignment.Center) {
            Box(Modifier.size(68.dp).background(f.blueSoft, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Symbol.schild, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(28.dp))
            }
        }
        for (d in dokumente) {
            Trennlinie(einzug = 0.dp)
            HakenZeile(
                text = OnboardingLogik.zustimmungstext(d.code, d.titel ?: d.code),
                wort = d.titel ?: d.code,
                // Dieselben Adressen wie im Web; ein unbekannter Code hat dort keine Seite.
                link = OnboardingLogik.rechtstextPfad(d.code)?.let(k.webLink),
                fassung = OnboardingLogik.fassung(d),
                an = haken[d.code] ?: !d.offen,
                umschalten = { haken[d.code] = it },
                gesperrt = !d.offen,
            )
        }
    }
    OnboardingKnoepfe(k) {
        if (dokumente.any { !(haken[it.code] ?: !it.offen) }) {
            Ergebnis.fehler(OnboardingLogik.ALLE_ZUSTIMMEN)
        } else {
            val r = k.aktionen.akzeptiereDokumente(dokumente.filter { it.offen })
            if (r.ok) {
                k.weiter()
            } else {
                // Etwa eine neue Fassung inzwischen: neu lesen, die Haken sind dann leer.
                k.neuLaden()
                r
            }
        }
    }
}

/**
 * Kaestchen und Satz, darunter "<Titel> lesen": oeffnet die Fassung im Web
 * (/satzung, /beitragsordnung, /datenschutz), wie die Links im Web und in
 * iOS. Ein eigener Knopf statt eines Links im Satz (TCM-112): der war in der
 * schaltenden Zeile kaum zu treffen, fuer TalkBack nicht erreichbar und ohne
 * Webadresse gar nicht da. Lesen schaltet den Haken nicht.
 */
@Composable
private fun HakenZeile(
    text: String,
    wort: String,
    link: String?,
    fassung: String?,
    an: Boolean,
    umschalten: (Boolean) -> Unit,
    gesperrt: Boolean,
) {
    val f = TcmTheme.farben
    val links = LocalUriHandler.current
    val form = RoundedCornerShape(6.dp)
    Column(Modifier.fillMaxWidth().padding(vertical = 6.dp)) {
        Row(
            Modifier
                .fillMaxWidth()
                .toggleable(an, enabled = !gesperrt, role = Role.Checkbox, onValueChange = umschalten)
                .padding(top = 8.dp, bottom = if (link == null) 8.dp else 2.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                Modifier
                    .padding(top = 1.dp)
                    .size(22.dp)
                    .clip(form)
                    .background(if (an) f.blue else f.surf)
                    .then(if (an) Modifier else Modifier.border(1.5.dp, f.line2, form)),
                contentAlignment = Alignment.Center,
            ) {
                if (an) Icon(Icons.Filled.Check, contentDescription = null, tint = f.onBrand, modifier = Modifier.size(16.dp))
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(text, style = Entwurf.schrift(16.sp).copy(lineHeight = 22.sp), color = f.ink)
                if (fassung != null) Text(fassung, style = Entwurf.schrift(14.sp), color = f.ink2)
            }
        }
        if (link != null) {
            val lesen = OnboardingLogik.lesenText(wort)
            Row(
                Modifier
                    .padding(start = 30.dp)
                    .heightIn(min = 44.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .clickable { links.openUri(link) }
                    .clearAndSetSemantics {
                        contentDescription = lesen
                        role = Role.Button
                    }
                    .padding(horizontal = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                Text(lesen, style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = f.blueInk)
                Icon(
                    Icons.AutoMirrored.Outlined.KeyboardArrowRight,
                    contentDescription = null,
                    tint = f.blueInk,
                    modifier = Modifier.size(18.dp),
                )
            }
        }
    }
}

// ---- Notfallkontakt ---------------------------------------------------------

@Composable
fun SchrittNotfallkontakt(k: OnboardingKontext) {
    val vorbelegt = remember { OnboardingLogik.notfall(k.zustand.profil) }
    var name by retain { mutableStateOf(vorbelegt.name) }
    var telefon by retain { mutableStateOf(vorbelegt.telefon) }
    var beziehung by retain { mutableStateOf(vorbelegt.beziehung) }
    var fehler by remember { mutableStateOf<String?>(null) }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        RahmenFeld("Name", name, { fehler = null; name = it }, fehler = fehler, inhaltsTyp = ContentType.PersonFullName,
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next))
        RahmenFeld("Telefon", telefon, { telefon = it }, inhaltsTyp = ContentType.PhoneNumber,
            tastatur = KeyboardOptions(keyboardType = KeyboardType.Phone, imeAction = ImeAction.Next))
        RahmenFeld("Verhältnis", beziehung, { beziehung = it }, hinweis = "z. B. Mutter, Partner")
    }
    OnboardingKnoepfe(k) {
        val r = k.aktionen.speichereNotfallkontakt(name, telefon, beziehung)
        when {
            r.feld != null -> {
                fehler = r.meldung
                Ergebnis.erfolg("")
            }
            r.ok -> k.weiter()
            else -> r
        }
    }
}

// ---- Mandat -----------------------------------------------------------------

@Composable
fun SchrittMandat(k: OnboardingKontext) {
    val m = k.zustand.mandat
    when {
        k.zustand.erledigt(OnboardingSchrittKey.MANDAT) -> {
            SchrittHinweis("Für dich liegt ein SEPA-Mandat vor. Wechseln kannst du es später im Konto.", ok = true)
            OnboardingKnoepfe(k, speichern = k.weiter)
        }
        // Jede Person zahlt selbst, auch ein Kind (TCM-129); ohne Lastschrift des Vereins geht es nicht.
        !OnboardingLogik.mandatEinrichtbar(m) -> {
            SchrittHinweis(OnboardingLogik.LASTSCHRIFT_FEHLT, warnung = true)
            OnboardingKnoepfe(k, gesperrt = true, speichern = k.weiter)
        }
        else -> SepaFormular(k)
    }
}

@Composable
private fun SepaFormular(k: OnboardingKontext) {
    val m = k.zustand.mandat
    var kontoinhaber by retain { mutableStateOf("") }
    var iban by retain { mutableStateOf("") }
    var bestaetigt by retain { mutableStateOf(false) }

    MandatFelder(m, kontoinhaber, { kontoinhaber = it }, iban, { iban = it }, bestaetigt, { bestaetigt = it })
    // Der Kontoinhaber ist fuer jede Person Pflicht und beginnt leer.
    OnboardingKnoepfe(k, weiterText = "Mandat erteilen", gesperrt = kontoinhaber.isBlank()) {
        val r = k.aktionen.erteileMandat(iban, kontoinhaber, bestaetigt)
        if (r.ok) k.weiter() else r
    }
}

/** Kontoinhaber, IBAN, Mandatstext und Zustimmung: dieselben Felder im Onboarding und im Konto (TCM-123). */
@Composable
fun MandatFelder(
    m: MandatVorschau?,
    kontoinhaber: String,
    kontoinhaberAendern: (String) -> Unit,
    iban: String,
    ibanAendern: (String) -> Unit,
    bestaetigt: Boolean,
    bestaetigen: (Boolean) -> Unit,
    ibanFehler: String? = null,
    ibanModifier: Modifier = Modifier,
) {
    val f = TcmTheme.farben
    val haptik = LocalHapticFeedback.current
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(
            Modifier
                .fillMaxWidth()
                .border(1.5.dp, f.blue, RoundedCornerShape(16.dp))
                .padding(14.dp)
                .semantics(mergeDescendants = true) {},
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Icon(Icons.Outlined.Info, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(20.dp))
            Text(
                buildAnnotatedString {
                    withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append("Jetzt wird nichts abgebucht.") }
                    append(" Jeden Einzug kündigt der Verein vorher an.")
                },
                style = Entwurf.schrift(15.sp),
                color = f.blueInk,
            )
        }
        // Pflicht und leer fuer jede Person; kein Autofill, das schluege den
        // eigenen Namen vor, das Konto kann aber jemand anderem gehoeren.
        RahmenFeld("Kontoinhaber", kontoinhaber, kontoinhaberAendern,
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next))
        Fuss(Mandatregeln.INHABER_HINWEIS)
        RahmenFeld("IBAN", iban, ibanAendern, modifier = ibanModifier, fehler = ibanFehler,
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.Characters, keyboardType = KeyboardType.Ascii))

        KleinKopf("Mandat", Modifier.padding(top = 10.dp))
        SelectionContainer {
            Text(
                OnboardingLogik.mandatstext(m),
                style = Entwurf.footnote,
                color = f.ink2,
                modifier = Modifier.fillMaxWidth().background(f.chip, RoundedCornerShape(16.dp)).padding(14.dp),
            )
        }
        Row(
            Modifier
                .fillMaxWidth()
                .toggleable(bestaetigt, role = Role.Checkbox) {
                    bestaetigen(it)
                    haptik.performHapticFeedback(HapticFeedbackType.SegmentTick)
                }
                .padding(vertical = 6.dp)
                .clearAndSetSemantics {
                    contentDescription = "Ich erteile dieses Mandat. Als Kontoinhaber oder mit dessen Einverständnis."
                    role = Role.Checkbox
                    toggleableState = if (bestaetigt) ToggleableState.On else ToggleableState.Off
                },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            RundHaken(bestaetigt)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("Ich erteile dieses Mandat", style = Entwurf.body, color = f.ink)
                Text("Als Kontoinhaber oder mit dessen Einverständnis.", style = Entwurf.footnote, color = f.muted)
            }
        }
    }
}

// ---- Einwilligungen ---------------------------------------------------------

@Composable
fun SchrittEinwilligungen(k: OnboardingKontext) {
    val merkmale = k.zustand.merkmale
    val wahl = retain { mutableStateMapOf<String, Boolean>() }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (merkmale.isEmpty()) {
            Text("Der Verein fragt gerade keine Einwilligungen ab.", style = Entwurf.body, color = TcmTheme.farben.ink2)
        }
        for (m in merkmale) {
            OnboardingSchalter(
                label = m.name,
                beschreibung = m.beschreibung,
                an = wahl[m.code] ?: m.gesetzt,
                umschalten = { wahl[m.code] = it },
            )
        }
    }
    OnboardingKnoepfe(k) knoepfe@{
        // Nur was sich geaendert hat; ein boolesches Merkmal ist "ja", sobald die Zeile existiert.
        for (m in merkmale) {
            val neu = wahl[m.code] ?: m.gesetzt
            if (neu == m.gesetzt) continue
            val r = if (neu) k.aktionen.setzeMerkmal(m.code, "ja") else k.aktionen.entferneMerkmal(m.code)
            if (!r.ok) return@knoepfe r
        }
        k.weiter()
    }
}

// ---- Tennis -----------------------------------------------------------------

@Composable
fun SchrittTennis(k: OnboardingKontext) {
    val p = k.zustand.profil
    var lk by retain { mutableStateOf(p.lk ?: "") }
    var nuliga by retain { mutableStateOf(p.nuligaId ?: "") }
    var fehler by remember { mutableStateOf<String?>(null) }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        RahmenFeld(Lk.FELD_LABEL, lk, { fehler = null; lk = it }, hinweis = "z. B. 18,5", fehler = fehler,
            tastatur = KeyboardOptions(keyboardType = KeyboardType.Decimal, imeAction = ImeAction.Next))
        RahmenFeld("nuLiga-ID", nuliga, { fehler = null; nuliga = it }, hinweis = "Freiwillig",
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.None))
        if (fehler == null) Fuss(Lk.FELD_HINWEIS)
    }
    OnboardingKnoepfe(k) {
        when (val t = Profil.tennisEingabePruefen(lk, nuliga)) {
            is Profil.Tennis.Fehler -> {
                fehler = t.meldung
                Ergebnis.fehler(t.meldung)
            }
            is Profil.Tennis.Ok -> {
                val r = k.aktionen.speichereTennis(t.lk ?: "", t.nuligaId ?: "")
                if (r.ok) k.weiter() else r
            }
        }
    }
}

// ---- App-Einstellungen ------------------------------------------------------

@Composable
fun SchrittEinstellungen(k: OnboardingKontext) {
    val f = TcmTheme.farben
    val gespeichert = k.zustand.mail
    val optionen = k.zustand.mailOptionen
    var mails by retain { mutableStateOf(OnboardingLogik.mailWert(gespeichert, optionen.map { it.wert })) }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        // Einfachauswahl: eine Zeile je Wahl, die gewaehlte mit blauem Kreis.
        Karte {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(
                    "E-Mail-Benachrichtigungen",
                    style = Entwurf.schrift(17.sp, FontWeight.SemiBold),
                    color = f.ink,
                    modifier = Modifier.semantics { heading() },
                )
                Text("In der App stehen alle. Die Ankündigung einer Lastschrift kommt immer per E-Mail.", style = Entwurf.schrift(14.sp), color = f.ink2)
            }
            Column(Modifier.selectableGroup()) {
                for (o in optionen) {
                    val wert = o.wert
                    val label = o.bezeichnung ?: o.wert
                    val aktiv = wert == mails
                    Trennlinie()
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .heightIn(min = 48.dp)
                            .selectable(aktiv, role = Role.RadioButton) { mails = wert }
                            .padding(horizontal = 16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(label, style = Entwurf.body, color = f.ink, modifier = Modifier.weight(1f))
                        RundHaken(aktiv, 22.dp)
                    }
                }
            }
        }
        Karte { Box(Modifier.padding(16.dp)) { k.pushSchalter("Das Gerät fragt einmal nach deiner Erlaubnis.") } }
    }
    OnboardingKnoepfe(k, weiterText = if (k.letzter) "Fertig" else "Weiter") knoepfe@{
        if (optionen.isNotEmpty() && OnboardingLogik.mailSpeichern(mails, gespeichert)) {
            val r = k.aktionen.setzeMerkmal(OnboardingZustand.MAIL_MERKMAL, mails)
            if (!r.ok) return@knoepfe r
        }
        k.weiter()
    }
}
