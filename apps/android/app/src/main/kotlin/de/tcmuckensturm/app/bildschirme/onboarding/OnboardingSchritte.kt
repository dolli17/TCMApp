/*
 * Die Schritte des Onboardings (die Schritt-Komponenten in onboarding.tsx,
 * Bildschirme/Onboarding/OnboardingSchritte.swift der iOS-App)
 *
 * Jeder Schritt haelt sein Formular selbst und speichert beim Weiter ueber
 * seine RPC; den Rest erledigt das OnboardingModell. Ein Fehler mit Feld steht
 * rot am Feld, jeder andere am Knopf; sobald man tippt, verschwindet er.
 *
 * Eingaben mit `retain`: Sie ueberstehen eine neu gebaute Activity, kommen aber
 * nie in deren gespeicherten Zustand - den koennte schon das naechste Konto lesen.
 */

package de.tcmuckensturm.app.bildschirme.onboarding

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
import androidx.compose.runtime.key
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
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.konto.KontoLogik
import de.tcmuckensturm.app.bildschirme.zeigtFehler
import de.tcmuckensturm.app.daten.Kontodaten
import de.tcmuckensturm.app.daten.OnboardingZustand
import de.tcmuckensturm.app.start.PasswortRegeln
import de.tcmuckensturm.app.start.PasswortTexte
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Iban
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

/** Es gilt inzwischen etwas anderes als eben eingegeben, und der Knopf tut danach etwas anderes: erst lesen lassen. */
private fun inzwischen(text: String) = Knopffehler(text, ohneAntwort = true, sofort = true)

// ---- Passwort ---------------------------------------------------------------

@Composable
fun SchrittPasswort(k: OnboardingKontext) {
    if (k.erledigt) {
        SchrittHinweis("Dein Passwort ist gesetzt.", ok = true)
        OnboardingKnoepfe(k) { null }
        return
    }
    val vorgang = k.vorgang
    var passwort by retain { mutableStateOf("") }
    var wiederholung by retain { mutableStateOf("") }
    /** Alle, die ohne Antwort blieben: Jedes davon kann noch ankommen. */
    var unbeantwortet by retain { mutableStateOf(emptySet<String>()) }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        RahmenFeld(
            "Neues Passwort", passwort, vorgang.eingabe { passwort = it },
            modifier = Modifier.zeigtFehler(vorgang, "passwort"),
            geheim = true, inhaltsTyp = ContentType.NewPassword,
            fehler = vorgang.feldfehler("passwort"),
            tastatur = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Next),
        )
        RahmenFeld(
            // "Zu kurz" haengt nicht an der Wiederholung.
            "Passwort wiederholen", wiederholung, vorgang.eingabe("wiederholung") { wiederholung = it },
            modifier = Modifier.zeigtFehler(vorgang, "wiederholung"),
            geheim = true, inhaltsTyp = ContentType.NewPassword,
            fehler = vorgang.feldfehler("wiederholung"),
            tastatur = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Done),
        )
        Fuss(PasswortTexte.SETZEN_UNTERZEILE)
    }
    OnboardingKnoepfe(k) knoepfe@{
        // Dieselben Regeln wie "Passwort festlegen".
        PasswortRegeln.pruefen(passwort, wiederholung)?.let { text ->
            return@knoepfe Knopffehler(text, feld = if (text == PasswortTexte.ZU_KURZ) "passwort" else "wiederholung")
        }
        // Kam es ohne Antwort doch an, lehnte der Server dasselbe Passwort jetzt ab. Nach einem anderen dazwischen
        // weiss die App nicht, welches gilt.
        if (unbeantwortet.isNotEmpty()) {
            val stand = k.neuLaden() ?: return@knoepfe Knopffehler(OnboardingLogik.PASSWORT_OFFEN, ohneAntwort = true)
            if (stand.erledigt(OnboardingSchrittKey.PASSWORT)) {
                return@knoepfe if (unbeantwortet == setOf(passwort)) null else inzwischen(OnboardingLogik.PASSWORT_INZWISCHEN)
            }
        }
        val r = k.aktionen.passwortSpeichern(passwort)
        if (r.ohneAntwort) unbeantwortet += passwort
        r.fehler(offen = OnboardingLogik.PASSWORT_OFFEN)
    }
}

// ---- Stammdaten -------------------------------------------------------------

@Composable
fun SchrittStammdaten(k: OnboardingKontext) {
    val werte = retain { mutableStateMapOf<String, String>().apply { putAll(OnboardingLogik.stammdatenWerte(k.zustand.profil)) } }
    val vorgang = k.vorgang
    val setzen: (String, String) -> Unit = { name, wert ->
        if (!vorgang.gesperrt) {
            val fehler = vorgang.grund?.let { g -> g.feld?.let { Profil.Fehler(it, g.text) } }
            if (OnboardingLogik.restfehler(fehler, name, wert) == null) vorgang.fehlerVerwerfen()
            werte[name] = wert
        }
    }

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
        modifier = modifier.zeigtFehler(vorgang, name),
        hinweis = hinweis,
        fehler = vorgang.feldfehler(name),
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
            modifier = Modifier.zeigtFehler(vorgang, "geburtsdatum"),
            rahmen = true,
            fehler = vorgang.feldfehler("geburtsdatum"),
            vorschlag = LocalDate.of(1970, 1, 1),
            von = LocalDate.of(1900, 1, 1),
            bis = LocalDate.now(ZoneOffset.UTC),
            vorgang = vorgang,
        )
        Column(Modifier.zeigtFehler(vorgang, "geschlecht"), verticalArrangement = Arrangement.spacedBy(6.dp)) {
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
            vorgang.feldfehler("geschlecht")?.let { Text(it, style = Entwurf.footnote, color = TcmTheme.farben.redInk) }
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
            is OnboardingLogik.Pruefung.Fehler -> return@knoepfe Knopffehler(p.fehler.meldung, feld = p.fehler.feld)
            is OnboardingLogik.Pruefung.Ok -> p.geburtstag
        }
        k.aktionen.speichereStammdaten(werte.toMap() + ("geburtsdatum" to geburtstag)).fehler()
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
                umschalten = k.vorgang.eingabe { haken[d.code] = it },
                gesperrt = !d.offen,
            )
        }
    }
    OnboardingKnoepfe(k) {
        if (dokumente.any { !(haken[it.code] ?: !it.offen) }) {
            Knopffehler(OnboardingLogik.ALLE_ZUSTIMMEN)
        } else {
            // Etwa eine neue Fassung inzwischen: neu lesen, die Haken sind dann leer.
            k.aktionen.akzeptiereDokumente(dokumente.filter { it.offen }).fehler()?.also { k.neuLaden() }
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
    val vorgang = k.vorgang

    // "Beides oder keins" haengt an Name und Telefon: Jede Eingabe nimmt den Fehler weg.
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        RahmenFeld("Name", name, vorgang.eingabe { name = it }, Modifier.zeigtFehler(vorgang, "notfall_name"),
            fehler = vorgang.feldfehler("notfall_name"), inhaltsTyp = ContentType.PersonFullName,
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next))
        RahmenFeld("Telefon", telefon, vorgang.eingabe { telefon = it }, Modifier.zeigtFehler(vorgang, "notfall_telefon"),
            fehler = vorgang.feldfehler("notfall_telefon"), inhaltsTyp = ContentType.PhoneNumber,
            tastatur = KeyboardOptions(keyboardType = KeyboardType.Phone, imeAction = ImeAction.Next))
        RahmenFeld("Verhältnis", beziehung, vorgang.eingabe { beziehung = it }, Modifier.zeigtFehler(vorgang, "notfall_beziehung"),
            hinweis = "z. B. Mutter, Partner", fehler = vorgang.feldfehler("notfall_beziehung"))
    }
    OnboardingKnoepfe(k) { k.aktionen.speichereNotfallkontakt(name, telefon, beziehung).fehler() }
}

// ---- Mandat -----------------------------------------------------------------

@Composable
fun SchrittMandat(k: OnboardingKontext) {
    val m = k.zustand.mandat
    when {
        k.erledigt -> {
            SchrittHinweis("Für dich liegt ein SEPA-Mandat vor. Wechseln kannst du es später im Konto.", ok = true)
            // Mit Haken, wenn hier gerade ein Mandat erteilt wurde und nur noch die Freischaltung fehlt.
            OnboardingKnoepfe(k, haken = k.knoepfe.hakenOffen) { null }
        }
        // Jede Person zahlt selbst, auch ein Kind (TCM-129); ohne Lastschrift des Vereins geht es nicht.
        !OnboardingLogik.mandatEinrichtbar(m) -> {
            // Kam es erst beim Absenden heraus, steht es schon am Knopf.
            if (k.vorgang.grund?.text != OnboardingLogik.LASTSCHRIFT_FEHLT) SchrittHinweis(OnboardingLogik.LASTSCHRIFT_FEHLT, warnung = true)
            OnboardingKnoepfe(k, gesperrt = true) { null }
        }
        else -> SepaFormular(k)
    }
}

@Composable
private fun SepaFormular(k: OnboardingKontext) {
    val m = k.zustand.mandat
    var kontoinhaber by retain { mutableStateOf("") }
    var iban by retain { mutableStateOf("") }
    // Der Text (mit dem Glaeubiger), dem jemand zugestimmt hat: Steht ein anderer da, gilt die Zustimmung nicht mehr.
    var zugestimmt by retain { mutableStateOf<String?>(null) }
    var unbeantwortet by retain { mutableStateOf(emptySet<Triple<String, String, String?>>()) }
    val vorgang = k.vorgang
    val bestaetigt = zugestimmt != null && zugestimmt == m?.mandatstext

    MandatFelder(
        m,
        kontoinhaber, vorgang.eingabe("kontoinhaber") { kontoinhaber = it },
        iban, vorgang.eingabe("iban") { iban = it },
        bestaetigt, vorgang.eingabe("bestaetigt") { zugestimmt = if (it) m?.mandatstext else null },
        ibanFehler = vorgang.feldfehler("iban"),
        ibanModifier = Modifier.zeigtFehler(vorgang, "iban"),
    )
    // Der Kontoinhaber ist fuer jede Person Pflicht und beginnt leer. `mandat_erteilen` legt jedes Mal ein neues Mandat
    // an und ersetzt das alte: Vor jedem Senden und nach fehlender Antwort sagt der neue Stand, ob es schon eins gibt.
    OnboardingKnoepfe(k, weiterText = "Mandat erteilen", gesperrt = kontoinhaber.isBlank(), haken = true) knoepfe@{
        Kontodaten.mandatFehler(iban, bestaetigt)?.let { return@knoepfe it.fehler() }
        val angaben = Triple(Iban.normalisiert(iban), kontoinhaber.trim(), zugestimmt)
        // Solange ein Versuch offen ist, bleibt er es auch, wenn das Nachsehen scheitert.
        val stand = if (unbeantwortet.isEmpty()) {
            k.nachsehen()
        } else {
            k.neuLaden() ?: return@knoepfe Knopffehler(OnboardingLogik.MANDAT_OFFEN, ohneAntwort = true)
        }
        when {
            stand.erledigt(OnboardingSchrittKey.MANDAT) ->
                return@knoepfe if (unbeantwortet == setOf(angaben)) null else inzwischen(OnboardingLogik.MANDAT_INZWISCHEN)
            !OnboardingLogik.mandatEinrichtbar(stand.mandat) -> return@knoepfe Knopffehler(OnboardingLogik.LASTSCHRIFT_FEHLT)
            stand.mandat?.mandatstext != zugestimmt -> return@knoepfe Knopffehler(KontoLogik.MANDATSTEXT_NEU)
        }
        val r = k.aktionen.erteileMandat(iban, kontoinhaber, bestaetigt)
        if (r.ohneAntwort) {
            unbeantwortet += angaben
            if (k.neuLaden()?.erledigt(OnboardingSchrittKey.MANDAT) == true) {
                return@knoepfe if (unbeantwortet.size == 1) null else inzwischen(OnboardingLogik.MANDAT_INZWISCHEN)
            }
        } else if (!r.ok) {
            // Abgelehnt: Steht spaeter ein Mandat da, ist es nicht dieses.
            unbeantwortet -= angaben
        }
        r.fehler(offen = OnboardingLogik.MANDAT_OFFEN)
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
    /** Einmal nicht bestaetigt: Der Auftrag kann noch ankommen. Dann zaehlt die Wahl auch, wenn sie dem Gezeigten gleicht. */
    val unklar = retain { mutableSetOf<String>() }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (merkmale.isEmpty()) {
            Text("Der Verein fragt gerade keine Einwilligungen ab.", style = Entwurf.body, color = TcmTheme.farben.ink2)
        }
        for (m in merkmale) {
            key(m.code) {
                OnboardingSchalter(
                    label = m.name,
                    beschreibung = m.beschreibung,
                    an = wahl[m.code] ?: m.gesetzt,
                    umschalten = k.vorgang.eingabe { wahl[m.code] = it },
                )
            }
        }
    }
    OnboardingKnoepfe(k) knoepfe@{
        // Was schon so dasteht, ist keine eigene Wahl: hin und zurueck gelegt oder mit dem Versuch davor gespeichert.
        for (m in merkmale) if (wahl[m.code] == m.gesetzt && m.code !in unklar) wahl -= m.code
        var stand = k.nachsehen()
        // Ein boolesches Merkmal ist "ja", sobald die Zeile existiert. Denselben Wert lehnt die Datenbank ein zweites Mal ab
        // (TCM-185): Ein neuer Versuch schickt deshalb nur, was wirklich noch fehlt.
        val (gespeichert, offen) = stand.merkmale.filter { it.code in wahl }.partition { wahl[it.code] == it.gesetzt }
        unklar -= gespeichert.map { it.code }
        // Eine Wahl gilt nur fuer den Text, der dabei zu lesen war.
        val anders = wahl.keys.filter { OnboardingLogik.gefragt(it, stand) != OnboardingLogik.gefragt(it, k.zustand) }
        if (anders.isNotEmpty()) {
            wahl -= anders
            unklar -= anders
            return@knoepfe inzwischen(OnboardingLogik.AUSWAHL_INZWISCHEN)
        }
        for (m in offen) {
            val neu = !m.gesetzt
            val r = if (neu) k.aktionen.setzeMerkmal(m.code, "ja") else k.aktionen.entferneMerkmal(m.code)
            if (!r.ok) {
                unklar += m.code
                return@knoepfe r.fehler()
            }
            unklar -= m.code
            stand = stand.copy(merkmale = stand.merkmale.map { if (it.code == m.code) it.copy(gesetzt = neu) else it })
            k.zeigen(stand)
        }
        null
    }
}

// ---- Tennis -----------------------------------------------------------------

@Composable
fun SchrittTennis(k: OnboardingKontext) {
    val p = k.zustand.profil
    var lk by retain { mutableStateOf(p.lk ?: "") }
    var nuliga by retain { mutableStateOf(p.nuligaId ?: "") }
    val vorgang = k.vorgang

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        RahmenFeld(Lk.FELD_LABEL, lk, vorgang.eingabe("lk") { lk = it }, Modifier.zeigtFehler(vorgang, "lk"),
            hinweis = "z. B. 18,5", fehler = vorgang.feldfehler("lk"),
            tastatur = KeyboardOptions(keyboardType = KeyboardType.Decimal, imeAction = ImeAction.Next))
        RahmenFeld("nuLiga-ID", nuliga, vorgang.eingabe("nuliga_id") { nuliga = it }, Modifier.zeigtFehler(vorgang, "nuliga_id"),
            hinweis = "Freiwillig", fehler = vorgang.feldfehler("nuliga_id"),
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.None))
        if (vorgang.grund?.feld == null) Fuss(Lk.FELD_HINWEIS)
    }
    OnboardingKnoepfe(k) {
        when (val t = Profil.tennisEingabePruefen(lk, nuliga)) {
            is Profil.Tennis.Fehler -> Knopffehler(t.meldung, feld = if (t.meldung == Profil.NULIGA_ID_FEHLER) "nuliga_id" else "lk")
            is Profil.Tennis.Ok -> k.aktionen.speichereTennis(t.lk ?: "", t.nuligaId ?: "").fehler()
        }
    }
}

// ---- App-Einstellungen ------------------------------------------------------

@Composable
fun SchrittEinstellungen(k: OnboardingKontext) {
    val f = TcmTheme.farben
    val optionen = k.zustand.mailOptionen
    // Nur was hier jemand antippt; sonst gilt, was gespeichert ist, auch wenn es sich inzwischen im Web geaendert hat.
    var gewaehlt by retain { mutableStateOf<String?>(null) }
    /** Bestaetigt, es fehlt nur der Rest: Bis zum naechsten Tipp auf eine Zeile geht nichts mehr hinaus. */
    var gespeichert by retain { mutableStateOf(false) }
    val mails = gewaehlt ?: OnboardingLogik.mailWert(k.zustand.mail)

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
                            .selectable(aktiv, role = Role.RadioButton, onClick = k.vorgang.tipp {
                                gewaehlt = wert
                                gespeichert = false
                            })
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
    OnboardingKnoepfe(k, weiterText = if (k.letzter) "Fertig" else "Weiter", haken = k.letzter) knoepfe@{
        if (gespeichert) return@knoepfe null
        val stand = k.nachsehen()
        val wert = gewaehlt ?: OnboardingLogik.mailWert(stand.mail)
        // Wie bei den Einwilligungen: Denselben Wert nimmt die Datenbank nicht noch einmal.
        if (OnboardingLogik.mailSpeichern(wert, stand.mail)) {
            if (listOf(optionen, stand.mailOptionen).any { angebot -> angebot.none { it.wert == wert } }) {
                // Ohne eigene Wahl gilt die Vorgabe auch ungespeichert.
                if (gewaehlt == null) return@knoepfe null
                gewaehlt = null
                return@knoepfe inzwischen(OnboardingLogik.AUSWAHL_INZWISCHEN)
            }
            k.aktionen.setzeMerkmal(OnboardingZustand.MAIL_MERKMAL, wert).fehler()?.let { return@knoepfe it }
        }
        gespeichert = true
        null
    }
}
