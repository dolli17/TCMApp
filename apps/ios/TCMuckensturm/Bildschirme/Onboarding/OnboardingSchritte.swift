/**
 * Die Schritte des Onboardings (die Schritt-Komponenten in onboarding.tsx)
 *
 * Jeder Schritt haelt sein Formular selbst und ruft beim Weiter erst seine
 * RPC, dann `k.weiter`. Beides steckt in `OnboardingAktionen`. Ein Fehler mit Feld steht rot am Feld; sobald man
 * dort tippt, verschwindet er (useFeldfehler). Jeder Schritt liefert
 * Sections; `.fuss(...)` macht daraus die Seite mit den Knoepfen in der festen
 * Leiste unten. Wechselt der Inhalt, bleibt sie dieselbe, sonst ginge ein
 * laufender Vorgang verloren.
 */

import SwiftUI

/// Hinweis als eigene Zeile: gruen erledigt, sonst neutral oder rot.
private struct SchrittHinweis: View {
    let text: String
    var ok = false
    var warnung = false

    var body: some View {
        Label(text, systemImage: ok ? "checkmark.circle.fill" : warnung ? "exclamationmark.triangle.fill" : "info.circle.fill")
            .font(.system(size: 15))
            .foregroundStyle(ok ? Farbe.greenInk : warnung ? Farbe.redInk : Farbe.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((ok ? Farbe.green : warnung ? Farbe.red : Farbe.blue).opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Feldfehler als rote Zeile unter dem Feld.
private struct FeldFehler: View {
    let text: String

    var body: some View {
        Text(text).font(.footnote).foregroundStyle(Farbe.redInk)
    }
}

/// Der Fehler steht an seinem Feld, bis genau dieses geaendert wird. "Beides oder keins" haengt an zwei Feldern und wird im Schritt geprueft.
private extension Profil.Fehler? {
    func an(_ feld: String) -> String? { self?.feld == feld ? self?.meldung : nil }
}

private extension Binding where Value == String {
    func nimmt(_ fehler: Binding<Profil.Fehler?>, an feld: String) -> Binding<String> {
        Binding(get: { wrappedValue }, set: {
            if let f = fehler.wrappedValue, f.feld == feld, f.meldung != Profil.notfallPaarText { fehler.wrappedValue = nil }
            wrappedValue = $0
        })
    }
}

// MARK: - Passwort

struct SchrittPasswort: View {
    @Environment(Sitzung.self) private var sitzung
    let k: OnboardingKontext

    @State private var passwort = ""
    @State private var wiederholung = ""
    @State private var fehler: Profil.Fehler?
    /// Alle, die ohne Antwort blieben: Jedes davon kann noch ankommen.
    @State private var unbeantwortet: Set<String> = []

    var body: some View {
        let erledigt = k.zustand.erledigt(.passwort)
        Group {
            if erledigt {
                SchrittHinweis(text: "Dein Passwort ist gesetzt.", ok: true)
            } else {
                Section {
                    FormFeld(label: "Neues Passwort", text: $passwort.nimmt($fehler, an: "passwort"), fehler: fehler.an("passwort"),
                             inhaltsTyp: .newPassword, gross: .never, geheim: true, bedienName: "Passwort").id("passwort")
                    FormFeld(label: "Passwort wiederholen", text: $wiederholung.nimmt($fehler, an: "wiederholung"), fehler: fehler.an("wiederholung"),
                             inhaltsTyp: .newPassword, gross: .never, geheim: true, bedienName: "Passwort wiederholen").id("wiederholung")
                } footer: {
                    Text(PasswortTexte.setzenUnterzeile).font(.footnote).foregroundStyle(Farbe.ink2)
                }
            }
        }
        .fuss(OnboardingAktionen(k: k, eingaben: [passwort, wiederholung]) { vorgang, lauf in
            if erledigt { return await k.weiter(vorgang, lauf) }
            let fehlschlag = await speichern(vorgang, lauf)
            fehler = fehlschlag.flatMap { f in f.feld.map { .init(feld: $0, meldung: f.text) } }
            return fehlschlag
        })
    }

    private func speichern(_ vorgang: Vorgang, _ lauf: Int) async -> Fehlschlag? {
        let neu = passwort
        // Dieselben Regeln wie "Passwort festlegen".
        if let text = PasswortRegeln.pruefen(passwort: neu, wiederholung: wiederholung) {
            return Fehlschlag(text: text, feld: text == PasswortTexte.zuKurz ? "passwort" : "wiederholung")
        }
        let offen = Fehlschlag(text: OnboardingLogik.passwortOffen, ohneAntwort: true)
        // Kam es ohne Antwort doch an, lehnte Auth dasselbe Passwort jetzt ab. Nach einem anderen dazwischen weiss die App
        // nicht, welches gilt.
        if !unbeantwortet.isEmpty {
            guard let stand = try? await k.daten.nachsehen(.passwort) else { return offen }
            if stand.erledigt(.passwort) {
                if unbeantwortet == [neu] { return await rest(vorgang, lauf) }
                k.zeige(stand)
                // Der Knopf fuehrt danach weiter: erst lesen lassen.
                return Fehlschlag(text: OnboardingLogik.passwortInzwischen, ohneAntwort: true, sofort: true)
            }
        }
        // Abgemeldet: Ab hier geht nichts mehr hinaus.
        guard vorgang.gilt(lauf), !Task.isCancelled else { return nil }
        guard let absage = await sitzung.passwortSpeichern(neu) else { return await rest(vorgang, lauf) }
        // Nach einem Nein bleiben die offenen Versuche: Es heisst oft, dass genau dieses Passwort schon gilt.
        guard absage.ohneAntwort else { return Fehlschlag(text: absage.text, feld: "passwort") }
        unbeantwortet.insert(neu)
        return offen
    }

    /// Das Passwort gilt. Scheitert der Rest, holt der naechste Tipp nur ihn nach: Noch einmal lehnte Auth es ab.
    private func rest(_ vorgang: Vorgang, _ lauf: Int) async -> Fehlschlag? {
        let fehlschlag = await k.weiter(vorgang, lauf)
        if fehlschlag != nil {
            var stand = k.zustand
            stand.erledige(.passwort)
            k.zeige(stand)
        }
        return fehlschlag
    }
}

// MARK: - Stammdaten

struct SchrittStammdaten: View {
    let k: OnboardingKontext
    @Environment(\.dynamicTypeSize) private var schrift

    @State private var werte: [String: String] = [:]
    @State private var fehler: Profil.Fehler?

    var body: some View {
        Group {
            Section {
                FeldReihe {
                    feld("vorname", "Vorname", inhalt: .givenName, gross: .words)
                    feld("nachname", "Nachname", inhalt: .familyName, gross: .words)
                }
                feld("titel", "Titel (freiwillig)", inhalt: .namePrefix)
                // Mit dem Fehler darunter, sonst rollte die Seite nur bis zum Feld.
                VStack(alignment: .leading, spacing: 12) { Geburtstag(text: wert("geburtsdatum"), fehler: fehlerText("geburtsdatum")) }
                    .id("geburtsdatum")
                Text("Geschlecht").font(.caption).foregroundStyle(Farbe.ink2).padding(.top, 4).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 12) {
                    WahlFelder(optionen: OnboardingLogik.geschlechter.map { ($0.wert, $0.label) }, auswahl: wert("geschlecht"))
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Geschlecht")
                    if let f = fehlerText("geschlecht") { FeldFehler(text: f) }
                }
                .id("geschlecht")
            } header: {
                KleinKopf(titel: "Person").padding(.top, 6)
            }
            Section {
                feld("strasse", "Straße", inhalt: .streetAddressLine1, gross: .words)
                FeldReihe {
                    feld("plz", "PLZ", inhalt: .postalCode, tastatur: .numberPad).frame(width: schrift.isAccessibilitySize ? nil : 110)
                    feld("ort", "Ort", inhalt: .addressCity, gross: .words)
                }
            } header: {
                KleinKopf(titel: "Adresse").padding(.top, 10)
            }
            Section {
                feld("telefon", "Telefon", hinweis: "Festnetz", inhalt: .telephoneNumber, tastatur: .phonePad)
                feld("mobil", "Mobil", inhalt: .telephoneNumber, tastatur: .phonePad)
                RahmenFeld(label: "E-Mail", text: .constant(k.zustand.profil.email ?? ""), gesperrt: true)
            } header: {
                KleinKopf(titel: "Kontakt").padding(.top, 10)
            } footer: {
                Text("Telefon oder Mobil genügt. Die E-Mail-Adresse ist dein Login; ändern kann sie der Vorstand.")
                    .font(.footnote)
                    .foregroundStyle(Farbe.ink2)
            }
        }
        .fuss(OnboardingAktionen(k: k, eingaben: werte) {
            // Erst am Feld pruefen, dann mit dem Geburtsdatum als JJJJ-MM-TT speichern.
            var senden = werte
            switch OnboardingLogik.pruefeStammdaten(werte) {
            case let .fehler(f):
                fehler = f
                return .fehler(f.meldung, feld: f.feld)
            case let .ok(geburtstag):
                senden["geburtsdatum"] = geburtstag
            }
            let r = await k.daten.speichereStammdaten(senden)
            fehler = r.feld.map { Profil.Fehler(feld: $0, meldung: r.meldung) }
            // Ein Feld, das es hier nicht gibt, gehoert an den Knopf.
            return r.feld.map(OnboardingLogik.stammdatenFelder.contains) == false ? .fehler(r.meldung) : r
        })
        .onAppear { if werte.isEmpty { werte = OnboardingLogik.stammdatenWerte(k.zustand.profil) } }
    }

    private func wert(_ name: String) -> Binding<String> {
        Binding(get: { werte[name] ?? "" }, set: {
            fehler = OnboardingLogik.restfehler(fehler, geaendert: name, wert: $0)
            werte[name] = $0
        })
    }

    private func fehlerText(_ name: String) -> String? {
        fehler.an(name)
    }

    private func feld(
        _ name: String, _ label: String, hinweis: String? = nil, inhalt: UITextContentType? = nil,
        tastatur: UIKeyboardType = .default, gross: TextInputAutocapitalization = .sentences
    ) -> some View {
        FormFeld(label: label, text: wert(name), fehler: fehlerText(name), inhaltsTyp: inhalt, tastatur: tastatur, gross: gross, hinweis: hinweis)
            .id(name)
    }
}

/**
 * Das Geburtsdatum mit Datumswaehler (FormDatum, 1900 bis heute). Der Wert
 * bleibt TT.MM.JJJJ wie in der Expo-App; ohne Wert beginnt die Auswahl 1970.
 */
private struct Geburtstag: View {
    @Binding var text: String
    let fehler: String?

    private static let von = OnboardingLogik.datum(ausDeutsch: "01.01.1900") ?? .distantPast

    var body: some View {
        // Wie im Entwurf ein Feld mit Rand; ein Tipp zeigt die Raeder des Systems (fuer weit zurueckliegende Jahre).
        WaehlerFeld(
            label: "Geburtsdatum", wert: text.isEmpty ? "Datum wählen" : text,
            datum: Binding(
                get: { OnboardingLogik.datum(ausDeutsch: text) ?? OnboardingLogik.datum(ausDeutsch: "01.01.1970") ?? Date() },
                set: { text = OnboardingLogik.deutsch($0) }
            ),
            art: .raeder, bereich: Self.von...Date()
        ) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Geburtsdatum").font(.caption).foregroundStyle(fehler != nil ? Farbe.redInk : Farbe.ink2)
                Text(text.isEmpty ? "Datum wählen" : text).font(.system(size: 17)).foregroundStyle(text.isEmpty ? Farbe.muted : Farbe.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .padding(.horizontal, 12)
            .background(Farbe.surf, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(fehler != nil ? Farbe.red : Farbe.rahmen, lineWidth: 1))
        }
        if let fehler { FeldFehler(text: fehler) }
    }
}

// MARK: - Rechtliches

struct SchrittRechtliches: View {
    @Environment(Sitzung.self) private var sitzung
    let k: OnboardingKontext

    /// Haken je Text und Fassung: Kommt nach einer Ablehnung eine neue Fassung,
    /// ist sie nicht angehakt; nach einem Netzfehler bleiben die Haken stehen.
    @State private var haken: [String: Bool] = [:]

    static func hakenSchluessel(_ d: Zustimmung) -> String { "\(d.code)#\(d.fassung.map(String.init) ?? "")" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: "shield")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(Farbe.blueInk)
                .frame(width: 68, height: 68)
                .background(Farbe.blueSoft, in: Circle())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .accessibilityHidden(true)
            ForEach(Array(k.zustand.dokumente.enumerated()), id: \.element.code) { i, d in
                Trenner(einzug: 0)
                HakenZeile(
                    text: OnboardingLogik.zustimmungstext(code: d.code, titel: d.titel ?? d.code),
                    wort: d.titel ?? d.code,
                    link: OnboardingLogik.rechtstextPfad(d.code).flatMap(sitzung.umgebung.webLink),
                    fassung: OnboardingLogik.fassung(d),
                    // Eine gespeicherte Zustimmung geht vor einem lokalen Haken.
                    an: Binding(get: { !d.offen || haken[Self.hakenSchluessel(d)] == true }, set: { haken[Self.hakenSchluessel(d)] = $0 }),
                    gesperrt: !d.offen
                )
            }
        }
        .fuss(OnboardingAktionen(k: k, eingaben: haken) {
            let dokumente = k.zustand.dokumente
            if dokumente.contains(where: { $0.offen && haken[Self.hakenSchluessel($0)] != true }) {
                return .fehler(OnboardingLogik.alleZustimmen)
            }
            let r = await k.daten.akzeptiereDokumente(dokumente.filter(\.offen))
            // Etwa eine neue Fassung seit dem Laden: Texte neu laden; eine neue
            // Fassung steht dann ohne Haken da (hakenSchluessel).
            if !r.ok, let stand = try? await k.daten.nachsehen(.rechtliches) { k.zeige(stand) }
            return r
        })
    }
}

// MARK: - Notfallkontakt

struct SchrittNotfallkontakt: View {
    let k: OnboardingKontext

    @State private var name = ""
    @State private var telefon = ""
    @State private var beziehung = ""
    @State private var fehler: Profil.Fehler?
    @State private var bereit = false

    var body: some View {
        Section {
            FormFeld(
                label: "Name",
                text: $name.nimmt($fehler, an: "notfall_name"),
                fehler: fehler.an("notfall_name"), inhaltsTyp: .name, gross: .words
            )
            .id("notfall_name")
            FormFeld(
                label: "Telefon",
                text: $telefon.nimmt($fehler, an: "notfall_telefon"),
                fehler: fehler.an("notfall_telefon"), inhaltsTyp: .telephoneNumber, tastatur: .phonePad
            )
            .id("notfall_telefon")
            FormFeld(
                label: "Verhältnis",
                text: $beziehung.nimmt($fehler, an: "notfall_beziehung"),
                fehler: fehler.an("notfall_beziehung"), hinweis: "z. B. Mutter, Partner"
            )
            .id("notfall_beziehung")
        }
        .fuss(OnboardingAktionen(k: k, eingaben: [name, telefon, beziehung]) {
            let r = await k.daten.speichereNotfallkontakt(name: name, telefon: telefon, beziehung: beziehung)
            fehler = r.feld.map { Profil.Fehler(feld: $0, meldung: r.meldung) }
            return r
        })
        .onChange(of: [name, telefon]) {
            if fehler?.meldung == Profil.notfallPaarText, Profil.notfallPaar(["notfall_name": name, "notfall_telefon": telefon]) == nil { fehler = nil }
        }
        .onAppear {
            guard !bereit else { return }
            bereit = true
            (name, telefon, beziehung) = OnboardingLogik.notfall(k.zustand.profil)
        }
    }
}

// MARK: - Mandat

/**
 * `mandat_erteilen` legt jedes Mal ein neues Mandat an und widerruft das alte.
 * Vor jedem Senden und nach fehlender Antwort sagt deshalb der neue Stand, ob
 * es schon eins gibt. Steht es, holt ein weiterer Tipp nur den Rest nach.
 */
struct SchrittMandat: View {
    let k: OnboardingKontext

    /// Womit ein Auftrag hinausging.
    private struct Angaben: Hashable {
        let iban: String
        let inhaber: String
        let text: String
    }

    @State private var vorgang = Vorgang()
    @State private var kontoinhaber = ""
    @State private var iban = ""
    /// Der Text (mit dem Glaeubiger), dem jemand zugestimmt hat. Steht ein anderer da, gilt es nicht mehr.
    @State private var zugestimmt: String?
    @State private var unbeantwortet: Set<Angaben> = []
    /// Hier gerade erteilt, nur die Freischaltung fehlt noch. Dann gibt es dafuer noch den Haken.
    @State private var erteilt = false

    private var schritt: OnboardingLogik.MandatSchritt {
        OnboardingLogik.mandatSchritt(erledigt: erteilt || k.zustand.erledigt(.mandat), vorschau: k.zustand.mandat)
    }

    var body: some View {
        Group {
            switch schritt {
            case .liegtVor:
                SchrittHinweis(text: "Für dich liegt ein SEPA-Mandat vor. Wechseln kannst du es später im Konto.", ok: true)
            case .gesperrt:
                // Ohne Mandatstext, ohne Glaeubigerdaten oder ohne Vorschau kein Mandat (Teil 21, W10). Kam es erst beim
                // Absenden heraus, steht es schon am Knopf.
                if vorgang.fehler?.text != OnboardingLogik.mandatFehlt { SchrittHinweis(text: OnboardingLogik.mandatFehlt, warnung: true) }
            case let .formular(mandatstext):
                // Jede Person zahlt selbst (TCM-129). Der Kontoinhaber ist fuer alle Pflicht und beginnt leer.
                MandatFelder(
                    mandatstext: mandatstext,
                    kontoinhaber: Binding(get: { kontoinhaber }, set: { kontoinhaber = $0; vorgang.eingabeGeaendert("kontoinhaber") }),
                    iban: Binding(get: { iban }, set: { iban = $0; vorgang.eingabeGeaendert("iban") }),
                    bestaetigt: Binding(
                        get: { zugestimmt == mandatstext },
                        set: { zugestimmt = $0 ? mandatstext : nil; vorgang.eingabeGeaendert("bestaetigt") }
                    ),
                    ibanFehler: vorgang.feldfehler("iban")
                )
            }
        }
        .fuss(aktionen)
    }

    private var inhaber: String { kontoinhaber.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var aktionen: OnboardingAktionen {
        let ueberspringen: OnboardingAktionen.Senden = { await rest($0, $1) }
        guard case let .formular(text) = schritt else {
            return OnboardingAktionen(k: k, gesperrt: schritt == .gesperrt, vorgang: vorgang, ueberspringen: ueberspringen) {
                await rest($0, $1, eigenes: erteilt)
            }
        }
        return OnboardingAktionen(
            k: k, weiterText: "Mandat erteilen", gesperrt: inhaber.isEmpty, vorgang: vorgang, ueberspringen: ueberspringen
        ) { _, lauf in
            // Die Felder erst hier lesen: Direkt nach dem Tippen ist die Leiste noch nicht neu gezeichnet.
            if let f = Kontodaten.mandatFehler(iban: iban, bestaetigt: zugestimmt == text) { return Fehlschlag(text: f.meldung, feld: f.feld) }
            return await erteile(Angaben(iban: Iban.normalisiert(iban), inhaber: inhaber, text: text), lauf)
        }
    }

    private func erteile(_ angaben: Angaben, _ lauf: Int) async -> Fehlschlag? {
        // Ob ein frueherer Versuch ankam, weiss auch der naechste nicht, solange die App nicht nachsehen konnte.
        let offen = Fehlschlag(text: OnboardingLogik.mandatOffen, ohneAntwort: true)
        let stand: OnboardingZustand
        do {
            stand = try await k.daten.nachsehen(.mandat)
        } catch {
            return unbeantwortet.isEmpty ? Fehlschlag(text: Meldung.aus(error).text) : offen
        }
        // Abgemeldet: Ab hier geht nichts mehr hinaus.
        guard vorgang.gilt(lauf), !Task.isCancelled else { return nil }
        if stand.erledigt(.mandat) { return await vorhanden(stand, angaben, lauf) }
        k.zeige(stand)
        switch OnboardingLogik.mandatSchritt(erledigt: false, vorschau: stand.mandat) {
        case .formular(angaben.text): break
        case .formular: return Fehlschlag(text: KontoLogik.mandatstextNeu)
        default: return Fehlschlag(text: OnboardingLogik.mandatFehlt, sofort: true)
        }

        let r = await k.daten.erteileMandat(iban: angaben.iban, kontoinhaber: angaben.inhaber, bestaetigt: true)
        if r.ok { return await rest(vorgang, lauf, eigenes: true, neu: true) }
        guard r.ohneAntwort else {
            // Abgelehnt: Steht spaeter ein Mandat da, ist es nicht dieses.
            unbeantwortet.remove(angaben)
            return Fehlschlag(text: r.meldung, feld: r.feld)
        }
        unbeantwortet.insert(angaben)
        guard let neu = try? await k.daten.nachsehen(.mandat) else { return offen }
        if neu.erledigt(.mandat) { return await vorhanden(neu, angaben, lauf) }
        k.zeige(neu)
        return offen
    }

    /// Es liegt schon ein Mandat vor. Das eigene ist es nur, wenn nichts anderes hinausging als genau diese Angaben.
    private func vorhanden(_ stand: OnboardingZustand, _ angaben: Angaben, _ lauf: Int) async -> Fehlschlag? {
        if unbeantwortet == [angaben] { return await rest(vorgang, lauf, eigenes: true, neu: true) }
        k.zeige(stand)
        // Der Knopf fuehrt danach weiter: erst lesen lassen.
        return Fehlschlag(text: OnboardingLogik.mandatInzwischen, ohneAntwort: true, sofort: true)
    }

    /// Neu laden und freischalten, auch beim Ueberspringen. `eigenes`: Der Haken bestaetigt das Mandat von hier. `neu`: Es
    /// steht erst seit diesem Versuch.
    private func rest(_ knopf: Vorgang, _ lauf: Int, eigenes: Bool = false, neu: Bool = false) async -> Fehlschlag? {
        let danach = await k.naechstes()
        if Task.isCancelled { return nil }
        switch danach {
        case let .geschafft(stand, freigeschaltet, _):
            return k.wechsle(danach, knopf, lauf, freigeschaltet && eigenes && stand?.erledigt(.mandat) == true)
        case let .gescheitert(grund, stand):
            let gabEs = eigenes || schritt == .liegtVor
            let widerrufen = gabEs && stand?.erledigt(.mandat) == false
            erteilt = (erteilt || eigenes) && !widerrufen
            // Das Ja und die Versuche davor gehoerten zum widerrufenen.
            if widerrufen { (zugestimmt, unbeantwortet) = (nil, []) }
            if let stand { k.zeige(stand) }
            // Nach einem Widerruf steht wieder das Formular da, und der Knopf erteilt ein neues: erst lesen lassen.
            return Fehlschlag(text: grund.meldung, wiederholbar: grund.ohneAntwort && !widerrufen, ohneAntwort: widerrufen, sofort: neu)
        }
    }
}

/// Kontoinhaber, IBAN, Mandatstext und Zustimmung: dieselben Felder im Onboarding und im Konto (TCM-123).
/// Erst die Angaben, dann der Mandatstext, darunter die Zustimmung.
struct MandatFelder: View {
    let mandatstext: String
    @Binding var kontoinhaber: String
    @Binding var iban: String
    @Binding var bestaetigt: Bool
    var ibanFehler: String?
    /// Faellt der Haken mit einem neuen Text von selbst weg, ist davon nichts zu spueren.
    @State private var getippt = 0

    private func tippe() {
        bestaetigt.toggle()
        getippt += 1
    }

    var body: some View {
        Group {
            // Wie im Entwurf: die Sorge zuerst nehmen.
            Label {
                (Text("Jetzt wird nichts abgebucht.").bold() + Text(" Jeden Einzug kündigt der Verein vorher an."))
                    .foregroundStyle(Farbe.blueInk)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "info.circle").foregroundStyle(Farbe.blueInk)
            }
            .font(.system(size: 15))
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Farbe.blue, lineWidth: 1.5))
            Section {
                FormFeld(
                    label: "Kontoinhaber",
                    text: $kontoinhaber,
                    // Pflicht und leer fuer jede Person; kein Autofill, das schluege den
                    // eigenen Namen vor, das Konto kann aber jemand anderem gehoeren.
                    inhaltsTyp: nil,
                    gross: .words,
                    // Direkt unter dem Feld, wie im Web (MandatFelder.tsx) und in Android.
                    hinweis: Mandatregeln.inhaberHinweis,
                    // Keine Autokorrektur: ein ungewoehnlicher Nachname bliebe sonst nicht, wie getippt.
                    ohneAutokorrektur: true
                )
                FormFeld(label: "IBAN", text: $iban, fehler: ibanFehler, tastatur: .asciiCapable, gross: .characters).id("iban")
            }
            Section {
                Text(mandatstext)
                    .font(.footnote)
                    .foregroundStyle(Farbe.ink2)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                // Zustimmung als Haken vor dem Satz
                Button(action: tippe) {
                    HStack(spacing: 12) {
                        Image(systemName: bestaetigt ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .foregroundStyle(bestaetigt ? Farbe.blue : Farbe.line2)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ich erteile dieses Mandat").foregroundStyle(Farbe.ink)
                            Text("Als Kontoinhaber oder mit dessen Einverständnis.").font(.footnote).foregroundStyle(Farbe.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 6)
                .sensoryFeedback(.selection, trigger: getippt)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Ich erteile dieses Mandat. Als Kontoinhaber oder mit dessen Einverständnis.")
                .accessibilityAddTraits(bestaetigt ? [.isButton, .isSelected] : .isButton)
                // Mit children: .ignore ausdruecklich: Doppeltipp mit VoiceOver setzt den Haken.
                .accessibilityAction(.default, tippe)
            } header: {
                KleinKopf(titel: "Mandat").padding(.top, 10)
            }
        }
    }
}

// MARK: - Einwilligungen

struct SchrittEinwilligungen: View {
    @Environment(Sitzung.self) private var sitzung
    let k: OnboardingKontext

    /// Umgelegt und noch nicht gespeichert.
    @State private var wahl: [String: Bool] = [:]
    /// Einmal nicht bestaetigt: Der Auftrag kann auch spaeter noch ankommen, darum zaehlt hier jeder Tipp.
    @State private var unklar: Set<String> = []
    @State private var getippt = 0

    var body: some View {
        let merkmale = k.zustand.merkmale
        Section {
            if merkmale.isEmpty {
                Text("Der Verein fragt gerade keine Einwilligungen ab.").foregroundStyle(Farbe.ink2)
            }
            ForEach(merkmale, id: \.code) { m in
                OnboardingSchalter(
                    label: m.name,
                    beschreibung: m.beschreibung,
                    an: Binding(get: { wahl[m.code] ?? m.gesetzt }, set: {
                        // Wieder wie geladen ist keine eigene Wahl mehr.
                        wahl[m.code] = $0 == m.gesetzt && !unklar.contains(m.code) ? nil : $0
                        getippt += 1
                    })
                )
            }
        }
        .fuss(OnboardingAktionen(k: k, eingaben: getippt) {
            if wahl.isEmpty { return .erfolg("") }
            do {
                // Nur was wirklich noch fehlt: Denselben Wert lehnt die Datenbank ein zweites Mal ab (TCM-185). Ein boolesches
                // Merkmal ist "ja", sobald die Zeile existiert.
                var stand = try await k.daten.nachsehen(.einwilligungen)
                // Eine Wahl gilt nur fuer den Text, der dabei zu lesen war.
                let anders = wahl.keys.filter { OnboardingLogik.gefragt($0, in: stand) != OnboardingLogik.gefragt($0, in: k.zustand) }
                if !anders.isEmpty {
                    vergiss(anders + gespeichert(in: stand))
                    k.zeige(stand)
                    return OnboardingLogik.auswahlInzwischen
                }
                var r = Ergebnis.erfolg("")
                for (i, m) in stand.merkmale.enumerated() {
                    guard r.ok, let neu = wahl[m.code], neu != m.gesetzt else { continue }
                    r = neu ? await k.daten.setzeMerkmal(code: m.code, option: "ja") : await k.daten.entferneMerkmal(code: m.code)
                    if r.ok { stand.merkmale[i].gesetzt = neu } else { unklar.insert(m.code) }
                }
                vergiss(gespeichert(in: stand))
                k.zeige(stand)
                return r
            } catch {
                return .fehler(Meldung.aus(error))
            }
        })
    }

    /// Was gespeichert ist, geht nicht noch einmal hinaus: Bis zum naechsten Tipp ist es vielleicht im Web widerrufen.
    private func gespeichert(in stand: OnboardingZustand) -> [String] {
        stand.merkmale.filter { wahl[$0.code] == $0.gesetzt }.map(\.code)
    }

    private func vergiss(_ codes: [String]) {
        for code in codes {
            wahl[code] = nil
            unklar.remove(code)
        }
    }
}

// MARK: - Tennis

struct SchrittTennis: View {
    let k: OnboardingKontext

    @State private var lk = ""
    @State private var nuliga = ""
    @State private var bereit = false
    @State private var fehler: Profil.Fehler?

    var body: some View {
        Section {
            FormFeld(
                label: LkEingabe.beschriftung,
                text: $lk.nimmt($fehler, an: TennisLogik.feldLk), fehler: fehler.an(TennisLogik.feldLk),
                tastatur: .numbersAndPunctuation, gross: .characters, hinweis: TennisLogik.lkBeispiel
            )
            .id(TennisLogik.feldLk)
            FormFeld(
                label: TennisLogik.nuligaLabel,
                text: $nuliga.nimmt($fehler, an: TennisLogik.feldNuliga), fehler: fehler.an(TennisLogik.feldNuliga),
                gross: .never, hinweis: "Freiwillig"
            )
            .id(TennisLogik.feldNuliga)
        } footer: {
            if fehler == nil { Text(LkEingabe.hinweis).font(.footnote).foregroundStyle(Farbe.ink2) }
        }
        .fuss(OnboardingAktionen(k: k, eingaben: [lk, nuliga]) {
            let r = await k.daten.speichereTennis(lk: lk, nuligaId: nuliga)
            fehler = r.feld.map { Profil.Fehler(feld: $0, meldung: r.meldung) }
            return r
        })
        .onAppear {
            guard !bereit else { return }
            bereit = true
            (lk, nuliga) = (k.zustand.profil.lk ?? "", k.zustand.profil.nuligaId ?? "")
        }
    }
}

// MARK: - App-Einstellungen

struct SchrittEinstellungen: View {
    @Environment(Sitzung.self) private var sitzung
    let k: OnboardingKontext

    /// Angetippt und noch nicht gespeichert.
    @State private var mails: String?
    @State private var getippt = 0

    var body: some View {
        let gespeichert = k.zustand.mail
        let optionen = k.zustand.mailOptionen
        let gewaehlt = mails ?? OnboardingLogik.mailWert(gespeichert)
        Group {
            Karte {
                VStack(alignment: .leading, spacing: 3) {
                    Text("E-Mail-Benachrichtigungen").font(.system(size: 17, weight: .semibold)).foregroundStyle(Farbe.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("In der App stehen alle. Die Ankündigung einer Lastschrift kommt immer per E-Mail.")
                        .font(.system(size: 14)).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                ForEach(optionen, id: \.wert) { o in
                    let aktiv = o.wert == gewaehlt
                    Trenner()
                    Button { if mails != o.wert { (mails, getippt) = (o.wert, getippt + 1) } } label: {
                        HStack {
                            Text(o.bezeichnung ?? o.wert).font(.system(size: 17)).foregroundStyle(Farbe.ink)
                            Spacer()
                            Image(systemName: aktiv ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 22))
                                .foregroundStyle(aktiv ? Farbe.blue : Farbe.line2)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(aktiv ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: getippt)
            Karte {
                PushSchalter(symbol: "bell.badge.fill", beschreibung: "Das Gerät fragt einmal nach deiner Erlaubnis.", inListe: true)
                    .padding(16)
            }
        }
        .fuss(OnboardingAktionen(k: k, weiterText: k.letzter ? "Fertig" : "Weiter", eingaben: getippt, haken: k.letzter) {
            do {
                // Wer hier nichts antippt, laesst stehen, was inzwischen im Web gewaehlt ist.
                var stand = try await k.daten.nachsehen(.einstellungen)
                // Wie bei den Einwilligungen: Einmal gespeichert, geht sie nicht noch einmal hinaus.
                if mails == stand.mail { mails = nil }
                k.zeige(stand)
                let gewaehlt = mails ?? OnboardingLogik.mailWert(stand.mail)
                guard stand.mailOptionen.contains(where: { $0.wert == gewaehlt }) else {
                    // Ohne eigene Wahl gilt weiter, was gespeichert ist, oder die Vorgabe.
                    if mails == nil { return .erfolg("") }
                    mails = nil
                    return OnboardingLogik.auswahlInzwischen
                }
                guard OnboardingLogik.mailSpeichern(gewaehlt: gewaehlt, gespeichert: stand.mail) else { return .erfolg("") }
                let r = await k.daten.setzeMerkmal(code: OnboardingZustand.mailMerkmal, option: gewaehlt)
                if r.ok {
                    (mails, stand.onboarding.mailbenachrichtigung) = (nil, gewaehlt)
                    k.zeige(stand)
                }
                return r
            } catch {
                return .fehler(Meldung.aus(error))
            }
        })
    }
}

/// Zustimmung wie im Entwurf: runder blauer Haken, der Satz mit dem Dokument als Verweis, darunter die Fassung.
private struct HakenZeile: View {
    let text: String
    let wort: String
    let link: URL?
    let fassung: String?
    @Binding var an: Bool
    var gesperrt = false
    /// Wie in `MandatFelder`.
    @State private var getippt = 0

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                if gesperrt { return }
                an.toggle()
                getippt += 1
            } label: {
                Image(systemName: an ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundStyle(an ? Farbe.blue : Farbe.line2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(text)
            .accessibilityAddTraits(an ? [.isButton, .isSelected] : .isButton)
            VStack(alignment: .leading, spacing: 3) {
                satz.font(.system(size: 16)).foregroundStyle(Farbe.ink).fixedSize(horizontal: false, vertical: true)
                if let fassung { Text(fassung).font(.system(size: 14)).foregroundStyle(Farbe.ink2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 14)
        .sensoryFeedback(.selection, trigger: getippt)
    }

    /// Das Dokument im Satz als Verweis ins Web, wenn es eine Adresse gibt.
    private var satz: Text {
        guard let link, let r = text.range(of: wort) else { return Text(text) }
        var a = AttributedString(text)
        if let ar = a.range(of: String(text[r])) {
            a[ar].link = link
            a[ar].foregroundColor = Farbe.blueInk
            a[ar].font = .system(size: 16, weight: .semibold)
        }
        return Text(a)
    }
}
