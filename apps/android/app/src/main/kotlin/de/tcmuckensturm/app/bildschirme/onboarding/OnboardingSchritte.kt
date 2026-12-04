/*
 * Die Schritte des Onboardings (die Schritt-Komponenten in onboarding.tsx,
 * Bildschirme/Onboarding/OnboardingSchritte.swift der iOS-App)
 *
 * Jeder Schritt haelt sein Formular selbst und ruft beim Weiter erst seine
 * RPC, dann `k.weiter`. Ein Fehler mit Feld steht rot am Feld; sobald man
 * dort tippt, verschwindet er (useFeldfehler).
 */

package de.tcmuckensturm.app.bildschirme.onboarding

import de.tcmuckensturm.app.bildschirme.WahlFelder
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.RahmenFeld
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.DatumFeld
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.draw.clip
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
import androidx.compose.foundation.layout.width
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
import de.tcmuckensturm.app.start.PasswortRegeln
import de.tcmuckensturm.app.start.PasswortTexte
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.OnboardingSchrittKey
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
    if (k.zustand.status[OnboardingSchrittKey.PASSWORT.wert] == true) {
        SchrittHinweis("Dein Passwort ist gesetzt.", ok = true)
        OnboardingKnoepfe(k, speichern = k.weiter)
        return
    }
    var passwort by remember { mutableStateOf("") }
    var wiederholung by remember { mutableStateOf("") }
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
            geheim = true, bedienName = "Passwort", inhaltsTyp = ContentType.NewPassword,
            fehler = fehler?.takeIf { it.feld == "passwort" }?.meldung,
            tastatur = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Next),
        )
        RahmenFeld(
            "Passwort wiederholen", wiederholung, { if (fehler?.feld == "wiederholung") fehler = null; wiederholung = it },
            geheim = true, bedienName = "Passwort wiederholen", inhaltsTyp = ContentType.NewPassword,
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
    val werte = remember { mutableStateMapOf<String, String>().apply { putAll(OnboardingLogik.stammdatenWerte(k.zustand.stammdaten)) } }
    var fehler by remember { mutableStateOf<Profil.Fehler?>(null) }

    val setzen: (String, String) -> Unit = { name, wert ->
        if (fehler?.feld == name) fehler = null
        werte[name] = wert
    }
    val fehlerText = { name: String -> fehler?.takeIf { it.feld == name }?.meldung }

    @Composable
    fun Feld(
        name: String,
        label: String,
        modifier: Modifier = Modifier,
        platzhalter: String? = null,
        inhalt: ContentType? = null,
        tastatur: KeyboardType = KeyboardType.Text,
        gross: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    ) = RahmenFeld(
        label = label,
        wert = werte[name] ?: "",
        aendern = { setzen(name, it) },
        modifier = modifier,
        platzhalter = platzhalter,
        fehler = fehlerText(name),
        inhaltsTyp = inhalt,
        tastatur = KeyboardOptions(capitalization = gross, keyboardType = tastatur, imeAction = ImeAction.Next),
    )

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        KleinKopf("Person", Modifier.padding(top = 6.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Feld("first_name", "Vorname", Modifier.weight(1f), inhalt = ContentType.PersonFirstName, gross = KeyboardCapitalization.Words)
            Feld("last_name", "Nachname", Modifier.weight(1f), inhalt = ContentType.PersonLastName, gross = KeyboardCapitalization.Words)
        }
        Feld("title", "Titel", platzhalter = "Optional", inhalt = ContentType.PersonNamePrefix)
        // Das Geburtsdatum (1900 bis heute); ohne Wert beginnt der Kalender 1970.
        DatumFeld(
            "Geburtsdatum",
            werte["birthday"] ?: "",
            { setzen("birthday", it) },
            rahmen = true,
            fehler = fehlerText("birthday"),
            vorschlag = LocalDate.of(1970, 1, 1),
            von = LocalDate.of(1900, 1, 1),
            bis = LocalDate.now(ZoneOffset.UTC),
        )
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
                "Geschlecht",
                style = Entwurf.caption,
                color = TcmTheme.farben.ink2,
                modifier = Modifier.padding(top = 4.dp).clearAndSetSemantics {},
            )
            WahlFelder(
                OnboardingLogik.geschlechter,
                werte["gender"],
                { setzen("gender", it) },
                Modifier.semantics { contentDescription = "Geschlecht" }.selectableGroup(),
            )
            fehlerText("gender")?.let { Text(it, style = Entwurf.footnote, color = TcmTheme.farben.redInk) }
        }

        KleinKopf("Adresse", Modifier.padding(top = 10.dp))
        Feld("street", "Straße", inhalt = ContentType.AddressStreet, gross = KeyboardCapitalization.Words)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Feld("postcode", "PLZ", Modifier.width(110.dp), inhalt = ContentType.PostalCode, tastatur = KeyboardType.Number)
            Feld("city", "Ort", Modifier.weight(1f), inhalt = ContentType.AddressLocality, gross = KeyboardCapitalization.Words)
        }

        KleinKopf("Kontakt", Modifier.padding(top = 10.dp))
        Feld("phone", "Telefon", platzhalter = "Festnetz", inhalt = ContentType.PhoneNumber, tastatur = KeyboardType.Phone)
        Feld("mobile", "Mobil", inhalt = ContentType.PhoneNumber, tastatur = KeyboardType.Phone)
        RahmenFeld("E-Mail", k.zustand.stammdaten.email ?: "", {}, gesperrt = true)
        Fuss("Telefon oder Mobil genügt. Die E-Mail-Adresse ist dein Login; ändern kann sie der Vorstand.")
    }
    OnboardingKnoepfe(k) {
        val r = k.aktionen.speichereStammdaten(werte.toMap())
        fehler = r.feld?.let { Profil.Fehler(it, r.meldung) }
        when {
            r.ok -> k.weiter()
            // Ein Fehler mit Feld steht am Feld, nicht noch einmal am Knopf.
            fehler != null -> Ergebnis.erfolg("")
            else -> r
        }
    }
}

// ---- Rechtliches ------------------------------------------------------------

@Composable
fun SchrittRechtliches(k: OnboardingKontext) {
    val f = TcmTheme.farben
    val haken = remember { mutableStateMapOf<String, Boolean>() }
    val dokumente = k.zustand.dokumente
    Column {
        Box(Modifier.fillMaxWidth().padding(vertical = 16.dp), contentAlignment = Alignment.Center) {
            Box(Modifier.size(68.dp).background(f.blueSoft, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Symbol.schild, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(28.dp))
            }
        }
        for (d in dokumente) {
            Trennlinie(einzug = 0.dp)
            HakenZeile(
                text = OnboardingLogik.zustimmungstext(d.code, d.title),
                wort = d.title,
                // Dieselben Adressen wie im Web: /satzung, /beitragsordnung, /datenschutz.
                link = k.webLink("/${d.code}"),
                fassung = OnboardingLogik.fassung(d),
                an = haken[d.code] ?: (d.zugestimmtAm != null),
                umschalten = { haken[d.code] = it },
                gesperrt = d.zugestimmtAm != null,
            )
        }
    }
    OnboardingKnoepfe(k) {
        if (dokumente.any { !(haken[it.code] ?: (it.zugestimmtAm != null)) }) {
            Ergebnis.fehler(OnboardingLogik.ALLE_ZUSTIMMEN)
        } else {
            val r = k.aktionen.akzeptiereDokumente(dokumente.filter { it.zugestimmtAm == null }.map { it.code })
            if (r.ok) k.weiter() else r
        }
    }
}

/** Kaestchen und Satz; das Wort des Dokuments ist ein Link zur Fassung im Web. */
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
    val satz = buildAnnotatedString {
        val i = if (link != null) text.indexOf(wort) else -1
        if (i < 0) {
            append(text)
        } else {
            append(text.substring(0, i))
            withLink(LinkAnnotation.Url(link!!, TextLinkStyles(SpanStyle(color = f.blueInk, fontWeight = FontWeight.SemiBold)))) {
                append(wort)
            }
            append(text.substring(i + wort.length))
        }
    }
    // Die ganze Zeile schaltet; der Link im Satz oeffnet die Fassung im Web.
    val form = RoundedCornerShape(6.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .toggleable(an, enabled = !gesperrt, role = Role.Checkbox, onValueChange = umschalten)
            .padding(vertical = 14.dp),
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
            Text(satz, style = Entwurf.schrift(16.sp).copy(lineHeight = 22.sp), color = f.ink)
            if (fassung != null) Text(fassung, style = Entwurf.schrift(14.sp), color = f.ink2)
        }
    }
}

// ---- Erziehungsberechtigte --------------------------------------------------

@Composable
fun SchrittErziehungsberechtigte(k: OnboardingKontext) {
    val e = k.zustand.erziehungsberechtigte
    var name by remember { mutableStateOf(e.name ?: "") }
    var email by remember { mutableStateOf(e.email ?: "") }
    var telefon by remember { mutableStateOf(e.phone ?: "") }
    var zustimmung by remember { mutableStateOf(e.zustimmungAm != null) }
    var fehler by remember { mutableStateOf<Profil.Fehler?>(null) }
    val fehlerText = { feld: String -> fehler?.takeIf { it.feld == feld }?.meldung }
    val weg = { feld: String -> if (fehler?.feld == feld) fehler = null }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        RahmenFeld("Name", name, { weg("name"); name = it }, fehler = fehlerText("name"), inhaltsTyp = ContentType.PersonFullName,
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next))
        RahmenFeld("E-Mail", email, { weg("email"); email = it }, fehler = fehlerText("email"), inhaltsTyp = ContentType.EmailAddress,
            tastatur = KeyboardOptions(keyboardType = KeyboardType.Email, imeAction = ImeAction.Next))
        // Der Fehler "E-Mail oder Telefon" steht an der E-Mail; Tippen hier nimmt ihn auch weg.
        RahmenFeld("Telefon", telefon, { weg("email"); telefon = it }, inhaltsTyp = ContentType.PhoneNumber,
            tastatur = KeyboardOptions(keyboardType = KeyboardType.Phone))
        Fuss("E-Mail oder Telefon genügt.")
        OnboardingSchalter(
            label = "Zustimmung zur Mitgliedschaft",
            beschreibung = "Die erziehungsberechtigte Person ist damit einverstanden, dass ${k.zustand.stammdaten.firstName ?: ""} Mitglied im Verein ist.",
            an = zustimmung,
            umschalten = { zustimmung = it },
        )
    }
    OnboardingKnoepfe(k) {
        val r = k.aktionen.speichereErziehungsberechtigte(name, email, telefon, zustimmung)
        fehler = r.feld?.let { Profil.Fehler(it, r.meldung) }
        when {
            r.ok -> k.weiter()
            fehler != null -> Ergebnis.erfolg("")
            else -> r
        }
    }
}

// ---- Notfallkontakt ---------------------------------------------------------

@Composable
fun SchrittNotfallkontakt(k: OnboardingKontext) {
    val vorbelegt = remember { OnboardingLogik.notfallVorbelegung(k.zustand) }
    var name by remember { mutableStateOf(vorbelegt.name) }
    var telefon by remember { mutableStateOf(vorbelegt.telefon) }
    var verhaeltnis by remember { mutableStateOf(vorbelegt.verhaeltnis) }
    var fehler by remember { mutableStateOf<String?>(null) }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        RahmenFeld("Name", name, { fehler = null; name = it }, fehler = fehler, inhaltsTyp = ContentType.PersonFullName,
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next))
        RahmenFeld("Telefon", telefon, { telefon = it }, inhaltsTyp = ContentType.PhoneNumber,
            tastatur = KeyboardOptions(keyboardType = KeyboardType.Phone, imeAction = ImeAction.Next))
        RahmenFeld("Verhältnis", verhaeltnis, { verhaeltnis = it }, platzhalter = "etwa Mutter, Partner")
    }
    OnboardingKnoepfe(k) {
        val r = k.aktionen.speichereNotfallkontakt(name, telefon, verhaeltnis)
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

// ---- SEPA -------------------------------------------------------------------

@Composable
fun SchrittSepa(k: OnboardingKontext) {
    val m = k.zustand.mandat
    when {
        m.vorhanden -> {
            SchrittHinweis("Für dich liegt ein SEPA-Mandat vor (Mandatsreferenz ${m.referenz ?: "–"}). Ändern kann es der Vorstand.", ok = true)
            OnboardingKnoepfe(k, weiterText = "Konto freischalten", speichern = k.weiter)
        }
        !m.moeglich -> {
            SchrittHinweis(
                "Die Gläubigerdaten des Vereins fehlen noch, deshalb lässt sich das Mandat gerade nicht erteilen. Bitte wende dich an den Vorstand.",
                warnung = true,
            )
            OnboardingKnoepfe(k, gesperrt = true, speichern = k.weiter)
        }
        else -> SepaFormular(k)
    }
}

@Composable
private fun SepaFormular(k: OnboardingKontext) {
    val f = TcmTheme.farben
    val m = k.zustand.mandat
    val haptik = LocalHapticFeedback.current
    var kontoinhaber by remember { mutableStateOf(m.kontoinhaberVorschlag ?: "") }
    var iban by remember { mutableStateOf("") }
    var bestaetigt by remember { mutableStateOf(false) }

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
        RahmenFeld("Kontoinhaber", kontoinhaber, { kontoinhaber = it }, inhaltsTyp = ContentType.PersonFullName,
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next))
        RahmenFeld("IBAN", iban, { iban = it }, platzhalter = "DE…",
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.Characters, keyboardType = KeyboardType.Ascii))
        if (k.zustand.minderjaehrig) Fuss("Bei Kindern ist der Kontoinhaber ein Elternteil.")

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
                    bestaetigt = it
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
    OnboardingKnoepfe(k, weiterText = "Mandat erteilen") {
        val r = k.aktionen.erteileMandat(iban, kontoinhaber, bestaetigt)
        if (r.ok) k.weiter() else r
    }
}

// ---- Einwilligungen ---------------------------------------------------------

@Composable
fun SchrittEinwilligungen(k: OnboardingKontext) {
    val merkmale = k.zustand.merkmale
    val wahl = remember { mutableStateMapOf<String, Boolean>() }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (merkmale.isEmpty()) {
            Text("Der Verein fragt gerade keine Einwilligungen ab.", style = Entwurf.body, color = TcmTheme.farben.ink2)
        }
        for (m in merkmale) {
            OnboardingSchalter(
                label = m.name,
                beschreibung = m.description,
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
            val r = if (neu) k.aktionen.setzeMerkmal(m.code, "true") else k.aktionen.entferneMerkmal(m.code)
            if (!r.ok) return@knoepfe r
        }
        k.weiter()
    }
}

// ---- Tennis -----------------------------------------------------------------

@Composable
fun SchrittTennis(k: OnboardingKontext) {
    val t = k.zustand.tennis
    var lk by remember { mutableStateOf(t.tennisLk ?: "") }
    var nuliga by remember { mutableStateOf(t.nuligaId ?: "") }
    var interesse by remember { mutableStateOf(t.mannschaftInteresse) }
    var lkGeprueft by remember { mutableStateOf(false) }
    val lkEingabe = OnboardingLogik.lkNormalisieren(lk)
    val lkFehler = if (lkGeprueft && lkEingabe is OnboardingLogik.LkEingabe.Fehler) OnboardingLogik.LK_FEHLER else null

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        RahmenFeld("LK", lk, { lk = it }, platzhalter = "etwa 18,5", fehler = lkFehler, bedienName = OnboardingLogik.LK_LABEL,
            tastatur = KeyboardOptions(keyboardType = KeyboardType.Decimal, imeAction = ImeAction.Next))
        RahmenFeld("nuLiga-ID", nuliga, { nuliga = it }, platzhalter = "Optional",
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.None))
        if (lkFehler == null) Fuss(OnboardingLogik.LK_HINWEIS)
        OnboardingSchalter(label = "Interesse an einer Mannschaft", an = interesse, umschalten = { interesse = it })
    }
    OnboardingKnoepfe(k) {
        when (lkEingabe) {
            OnboardingLogik.LkEingabe.Fehler -> {
                lkGeprueft = true
                Ergebnis.fehler(OnboardingLogik.LK_FEHLER)
            }
            is OnboardingLogik.LkEingabe.Ok -> {
                val r = k.aktionen.speichereTennis(lkEingabe.wert ?: "", nuliga, interesse)
                if (r.ok) k.weiter() else r
            }
        }
    }
}

// ---- App-Einstellungen ------------------------------------------------------

@Composable
fun SchrittEinstellungen(k: OnboardingKontext) {
    val f = TcmTheme.farben
    val gespeichert = k.zustand.einstellungen.bookingMail
    var mails by remember { mutableStateOf(OnboardingLogik.buchungsmail(gespeichert)) }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        // Einfachauswahl: eine Zeile je Wahl, die gewaehlte mit blauem Kreis.
        Karte {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(
                    "E-Mails zu deinen Buchungen",
                    style = Entwurf.schrift(17.sp, FontWeight.SemiBold),
                    color = f.ink,
                    modifier = Modifier.semantics { heading() },
                )
                Text("In der App siehst du Änderungen an deinen Buchungen in jedem Fall.", style = Entwurf.schrift(14.sp), color = f.ink2)
            }
            Column(Modifier.selectableGroup()) {
                for ((wert, label) in OnboardingLogik.buchungsmails) {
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
        if (OnboardingLogik.buchungsmailSpeichern(mails, gespeichert)) {
            val r = k.aktionen.setzeMerkmal("booking_mail", mails)
            if (!r.ok) return@knoepfe r
        }
        k.weiter()
    }
}
