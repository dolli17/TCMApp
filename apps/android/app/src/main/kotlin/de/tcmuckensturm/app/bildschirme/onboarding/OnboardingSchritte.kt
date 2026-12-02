/*
 * Die Schritte des Onboardings (die Schritt-Komponenten in onboarding.tsx,
 * Bildschirme/Onboarding/OnboardingSchritte.swift der iOS-App)
 *
 * Jeder Schritt haelt sein Formular selbst und ruft beim Weiter erst seine
 * RPC, dann `k.weiter`. Ein Fehler mit Feld steht rot am Feld; sobald man
 * dort tippt, verschwindet er (useFeldfehler).
 */

package de.tcmuckensturm.app.bildschirme.onboarding

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.text.input.rememberTextFieldState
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
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.DatumZeile
import de.tcmuckensturm.app.bildschirme.FeldFehler
import de.tcmuckensturm.app.bildschirme.FeldZeile
import de.tcmuckensturm.app.bildschirme.Gruppe
import de.tcmuckensturm.app.bildschirme.GruppenFuss
import de.tcmuckensturm.app.bildschirme.GruppenKopf
import de.tcmuckensturm.app.bildschirme.HakenZeile
import de.tcmuckensturm.app.bildschirme.Segment
import de.tcmuckensturm.app.bildschirme.Hinweis
import de.tcmuckensturm.app.bildschirme.Leise
import de.tcmuckensturm.app.bildschirme.anmeldung.AnmeldeFeld
import de.tcmuckensturm.app.bildschirme.karte
import de.tcmuckensturm.app.bildschirme.konto.KontoGruppe
import de.tcmuckensturm.app.bildschirme.konto.KontoLinie
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.start.PasswortRegeln
import de.tcmuckensturm.app.start.PasswortTexte
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.kern.OnboardingSchrittKey
import de.tcmuckensturm.kern.Profil
import java.time.LocalDate
import java.time.ZoneOffset

// ---- Passwort ---------------------------------------------------------------

@Composable
fun SchrittPasswort(k: OnboardingKontext) {
    if (k.zustand.status[OnboardingSchrittKey.PASSWORT.wert] == true) {
        Hinweis("Dein Passwort ist gesetzt.", ok = true)
        OnboardingKnoepfe(k, speichern = k.weiter)
        return
    }
    val passwort = rememberTextFieldState()
    val wiederholung = rememberTextFieldState()
    var fehler by remember { mutableStateOf<Profil.Fehler?>(null) }

    val speichern: suspend () -> Ergebnis = speichern@{
        // Dieselben Regeln wie "Passwort festlegen".
        val p = passwort.text.toString()
        PasswortRegeln.pruefen(p, wiederholung.text.toString())?.let { text ->
            fehler = Profil.Fehler(if (text == PasswortTexte.ZU_KURZ) "passwort" else "wiederholung", text)
            return@speichern Ergebnis.erfolg("")
        }
        k.aktionen.passwortSpeichern(p)?.let { text ->
            fehler = Profil.Fehler("passwort", text)
            return@speichern Ergebnis.erfolg("")
        }
        k.weiter()
    }

    Gruppe {
        AnmeldeFeld(
            beschriftung = "Passwort",
            zustand = passwort,
            inhaltsTyp = ContentType.NewPassword,
            passwort = true,
            erste = true,
            fehler = fehler?.takeIf { it.feld == "passwort" }?.meldung,
        )
        AnmeldeFeld(
            beschriftung = "Noch einmal",
            bedienName = "Passwort wiederholen",
            zustand = wiederholung,
            inhaltsTyp = ContentType.NewPassword,
            passwort = true,
            absenden = ImeAction.Done,
            fehler = fehler?.takeIf { it.feld == "wiederholung" }?.meldung,
        )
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
        inhalt: ContentType? = null,
        tastatur: KeyboardType = KeyboardType.Text,
        gross: KeyboardCapitalization = KeyboardCapitalization.Sentences,
        erste: Boolean = false,
    ) = FeldZeile(
        label = label,
        wert = werte[name] ?: "",
        aendern = { setzen(name, it) },
        erste = erste,
        fehler = fehlerText(name),
        inhaltsTyp = inhalt,
        tastatur = tastatur,
        gross = gross,
    )

    Abschnitt("Person") {
        Feld("first_name", "Vorname", ContentType.PersonFirstName, gross = KeyboardCapitalization.Words, erste = true)
        Feld("last_name", "Nachname", ContentType.PersonLastName, gross = KeyboardCapitalization.Words)
        Feld("title", "Titel", ContentType.PersonNamePrefix)
        Geburtstag(werte["birthday"] ?: "", fehlerText("birthday")) { setzen("birthday", it) }
    }
    // Drei Werte: der Segment-Schalter, der Fehler als roter Fusstext darunter.
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        GruppenKopf("Geschlecht")
        Segment(
            OnboardingLogik.geschlechter,
            werte["gender"],
            beschriftung = "Geschlecht",
            rolle = Role.RadioButton,
        ) { setzen("gender", it) }
        fehlerText("gender")?.let { FeldFehler(it, Modifier.padding(horizontal = Abstand.gruppenRand)) }
    }
    Abschnitt("Adresse") {
        Feld("street", "Straße", ContentType.AddressStreet, gross = KeyboardCapitalization.Words, erste = true)
        Feld("postcode", "PLZ", ContentType.PostalCode, KeyboardType.Number)
        Feld("city", "Ort", ContentType.AddressLocality, gross = KeyboardCapitalization.Words)
    }
    Abschnitt("Kontakt", fuss = "Telefon oder Mobil genügt. Die E-Mail-Adresse ist dein Login; ändern kann sie der Vorstand.") {
        Feld("phone", "Telefon", ContentType.PhoneNumber, KeyboardType.Phone, erste = true)
        Feld("mobile", "Mobil", ContentType.PhoneNumber, KeyboardType.Phone)
        FeldZeile(label = "E-Mail", wert = k.zustand.stammdaten.email ?: "", aendern = {}, gesperrt = true)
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

/** Abschnitt mit Kopf, die Zeilen in einer Gruppe, darunter optional ein Fusstext (Section in iOS). */
@Composable
private fun Abschnitt(titel: String, fuss: String? = null, inhalt: @Composable ColumnScope.() -> Unit) {
    Column {
        GruppenKopf(titel)
        Gruppe(inhalt = inhalt)
        if (fuss != null) GruppenFuss(fuss)
    }
}

/**
 * Das Geburtsdatum als Datumszeile (1900 bis heute). Der Wert bleibt TT.MM.JJJJ;
 * ohne Wert beginnt der Kalender 1970.
 */
@Composable
private fun Geburtstag(text: String, fehler: String?, setzen: (String) -> Unit) {
    DatumZeile(
        "Geburtsdatum",
        text,
        setzen,
        fehler = fehler,
        vorschlag = LocalDate.of(1970, 1, 1),
        von = LocalDate.of(1900, 1, 1),
        bis = LocalDate.now(ZoneOffset.UTC),
    )
}

// ---- Rechtliches ------------------------------------------------------------

@Composable
fun SchrittRechtliches(k: OnboardingKontext) {
    val links = LocalUriHandler.current
    val haken = remember { mutableStateMapOf<String, Boolean>() }
    val dokumente = k.zustand.dokumente
    KontoGruppe {
        dokumente.forEachIndexed { i, d ->
            if (i > 0) KontoLinie()
            Column {
                OnboardingSchalter(
                    label = OnboardingLogik.zustimmungstext(d.code, d.title),
                    beschreibung = OnboardingLogik.fassung(d),
                    an = haken[d.code] ?: (d.zugestimmtAm != null),
                    umschalten = { haken[d.code] = it },
                    gesperrt = d.zugestimmtAm != null,
                )
                // Dieselben Adressen wie im Web: /satzung, /beitragsordnung, /datenschutz.
                k.webLink("/${d.code}")?.let { link ->
                    Box(
                        Modifier
                            .padding(start = 8.dp, bottom = 6.dp)
                            .heightIn(min = 40.dp)
                            .clickable(role = Role.Button) { links.openUri(link) }
                            .padding(horizontal = 8.dp),
                        contentAlignment = Alignment.CenterStart,
                    ) {
                        Text("${d.title} lesen ›", style = TcmSchrift.display(Schrift.gewichtHalbfett, 14.sp), color = TcmTheme.farben.blueInk)
                    }
                }
            }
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

    Abschnitt("Erziehungsberechtigte Person", fuss = "E-Mail oder Telefon genügt.") {
        FeldZeile("Name", name, { weg("name"); name = it }, erste = true, fehler = fehlerText("name"),
            inhaltsTyp = ContentType.PersonFullName, gross = KeyboardCapitalization.Words)
        FeldZeile("E-Mail", email, { weg("email"); email = it }, fehler = fehlerText("email"),
            inhaltsTyp = ContentType.EmailAddress, tastatur = KeyboardType.Email, gross = KeyboardCapitalization.None)
        // Der Fehler "E-Mail oder Telefon" steht an der E-Mail; Tippen hier nimmt ihn auch weg.
        FeldZeile("Telefon", telefon, { weg("email"); telefon = it }, inhaltsTyp = ContentType.PhoneNumber, tastatur = KeyboardType.Phone)
    }
    KontoGruppe {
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

    Gruppe {
        FeldZeile("Name", name, { fehler = null; name = it }, erste = true, fehler = fehler,
            inhaltsTyp = ContentType.PersonFullName, gross = KeyboardCapitalization.Words)
        FeldZeile("Telefon", telefon, { telefon = it }, inhaltsTyp = ContentType.PhoneNumber, tastatur = KeyboardType.Phone)
        FeldZeile("Verhältnis", verhaeltnis, { verhaeltnis = it }, platzhalter = "etwa Mutter, Partner")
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
            Hinweis("Für dich liegt ein SEPA-Mandat vor (Mandatsreferenz ${m.referenz ?: "–"}). Ändern kann es der Vorstand.", ok = true)
            OnboardingKnoepfe(k, weiterText = "Konto freischalten", speichern = k.weiter)
        }
        !m.moeglich -> {
            Hinweis(
                "Die Gläubigerdaten des Vereins fehlen noch, deshalb lässt sich das Mandat gerade nicht erteilen. Bitte wende dich an den Vorstand.",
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
    var kontoinhaber by remember { mutableStateOf(m.kontoinhaberVorschlag ?: "") }
    var iban by remember { mutableStateOf("") }
    var bestaetigt by remember { mutableStateOf(false) }

    SelectionContainer {
        Text(
            OnboardingLogik.mandatstext(m),
            style = TcmSchrift.text(Schrift.gewichtNormal, 14.sp).copy(lineHeight = 20.sp),
            color = f.ink,
            modifier = Modifier
                .fillMaxWidth()
                .karte(padding = 18.dp),
        )
    }
    Column {
        Gruppe {
            FeldZeile("Kontoinhaber", kontoinhaber, { kontoinhaber = it }, erste = true,
                inhaltsTyp = ContentType.PersonFullName, gross = KeyboardCapitalization.Words)
            FeldZeile("IBAN", iban, { iban = it }, platzhalter = "DE…", tastatur = KeyboardType.Ascii, gross = KeyboardCapitalization.Characters)
        }
        if (k.zustand.minderjaehrig) GruppenFuss("Bei Kindern ist der Kontoinhaber ein Elternteil.")
    }
    KontoGruppe {
        OnboardingSchalter(
            label = "Ich erteile dieses Mandat",
            beschreibung = "Als Kontoinhaber oder mit dessen Einverständnis.",
            an = bestaetigt,
            umschalten = { bestaetigt = it },
        )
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
    if (merkmale.isEmpty()) {
        Leise("Der Verein fragt gerade keine Einwilligungen ab.")
    } else {
        KontoGruppe {
            merkmale.forEachIndexed { i, m ->
                if (i > 0) KontoLinie()
                OnboardingSchalter(
                    label = m.name,
                    beschreibung = m.description,
                    an = wahl[m.code] ?: m.gesetzt,
                    umschalten = { wahl[m.code] = it },
                )
            }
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

    Column {
        Gruppe {
            FeldZeile("LK", lk, { lk = it }, erste = true, platzhalter = "z. B. 14,5", fehler = lkFehler,
                tastatur = KeyboardType.Decimal, bedienName = OnboardingLogik.LK_LABEL)
            FeldZeile("nuLiga-ID", nuliga, { nuliga = it }, platzhalter = "Freiwillig", gross = KeyboardCapitalization.None)
        }
        if (lkFehler == null) GruppenFuss(OnboardingLogik.LK_HINWEIS)
    }
    KontoGruppe {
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
    val gespeichert = k.zustand.einstellungen.bookingMail
    var mails by remember { mutableStateOf(OnboardingLogik.buchungsmail(gespeichert)) }

    // Einfachauswahl: eine Zeile je Wahl, die gewaehlte mit blauem Haken.
    Column {
        GruppenKopf("E-Mails zu deinen Buchungen")
        Gruppe(Modifier.semantics { contentDescription = "E-Mails zu deinen Buchungen" }.selectableGroup()) {
            OnboardingLogik.buchungsmails.forEachIndexed { i, (wert, label) ->
                HakenZeile(label, wert == mails, { mails = wert }, erste = i == 0)
            }
        }
        GruppenFuss("In der App siehst du Änderungen an deinen Buchungen in jedem Fall.")
    }
    KontoGruppe { k.pushSchalter("Das Gerät fragt einmal nach deiner Erlaubnis.") }
    OnboardingKnoepfe(k, weiterText = if (k.letzter) "Fertig" else "Weiter") knoepfe@{
        if (OnboardingLogik.buchungsmailSpeichern(mails, gespeichert)) {
            val r = k.aktionen.setzeMerkmal("booking_mail", mails)
            if (!r.ok) return@knoepfe r
        }
        k.weiter()
    }
}
