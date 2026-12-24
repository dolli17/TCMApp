/**
 * Die Schritte des Onboardings (die Schritt-Komponenten in onboarding.tsx)
 *
 * Jeder Schritt haelt sein Formular selbst und ruft beim Weiter erst seine
 * RPC, dann `k.weiter`. Ein Fehler mit Feld steht rot am Feld; sobald man
 * dort tippt, verschwindet er (useFeldfehler). Jeder Schritt liefert
 * Sections fuer die gruppierte Liste des Rahmens; die Knoepfe legt er mit
 * `.fuss(...)` in die feste Leiste unten.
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

// MARK: - Passwort

struct SchrittPasswort: View {
    @Environment(Sitzung.self) private var sitzung
    let k: OnboardingKontext

    @State private var passwort = ""
    @State private var wiederholung = ""
    @State private var fehler: Profil.Fehler?

    var body: some View {
        if k.zustand.erledigt(.passwort) {
            SchrittHinweis(text: "Dein Passwort ist gesetzt.", ok: true)
                .fuss(OnboardingAktionen(k: k, speichern: k.weiter))
        } else {
            Section {
                FormFeld(label: "Neues Passwort", text: feld("passwort", $passwort), fehler: fehler?.feld == "passwort" ? fehler?.meldung : nil,
                         inhaltsTyp: .newPassword, gross: .never, geheim: true, bedienName: "Passwort")
                FormFeld(label: "Passwort wiederholen", text: feld("wiederholung", $wiederholung),
                         fehler: fehler?.feld == "wiederholung" ? fehler?.meldung : nil,
                         inhaltsTyp: .newPassword, gross: .never, geheim: true, bedienName: "Passwort wiederholen")
            } footer: {
                Text(PasswortTexte.setzenUnterzeile).font(.footnote).foregroundStyle(Farbe.ink2)
            }
            .fuss(OnboardingAktionen(k: k, speichern: speichern))
        }
    }

    private func feld(_ name: String, _ wert: Binding<String>) -> Binding<String> {
        Binding(get: { wert.wrappedValue }, set: {
            if fehler?.feld == name { fehler = nil }
            wert.wrappedValue = $0
        })
    }

    private func speichern() async -> Ergebnis {
        // Dieselben Regeln wie "Passwort festlegen".
        if let text = PasswortRegeln.pruefen(passwort: passwort, wiederholung: wiederholung) {
            fehler = .init(feld: text == PasswortTexte.zuKurz ? "passwort" : "wiederholung", meldung: text)
            return .erfolg("")
        }
        if let text = await sitzung.passwortSpeichern(passwort) {
            fehler = .init(feld: "passwort", meldung: text)
            return .erfolg("")
        }
        return await k.weiter()
    }
}

// MARK: - Stammdaten

struct SchrittStammdaten: View {
    let k: OnboardingKontext
    let zeigeFeld: (String) -> Void

    @State private var werte: [String: String] = [:]
    @State private var fehler: Profil.Fehler?

    var body: some View {
        Group {
            Section {
                HStack(alignment: .top, spacing: 10) {
                    feld("vorname", "Vorname", inhalt: .givenName, gross: .words)
                    feld("nachname", "Nachname", inhalt: .familyName, gross: .words)
                }
                feld("titel", "Titel", platzhalter: "Optional", inhalt: .namePrefix)
                Geburtstag(text: wert("geburtsdatum"), fehler: fehlerText("geburtsdatum"))
                    .id("geburtsdatum")
                Text("Geschlecht").font(.caption).foregroundStyle(Farbe.ink2).padding(.top, 4).accessibilityHidden(true)
                WahlFelder(optionen: OnboardingLogik.geschlechter.map { ($0.wert, $0.label) }, auswahl: wert("geschlecht"))
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Geschlecht")
                    .id("geschlecht")
                if let f = fehlerText("geschlecht") { FeldFehler(text: f) }
            } header: {
                KleinKopf(titel: "Person").padding(.top, 6)
            }
            Section {
                feld("strasse", "Straße", inhalt: .streetAddressLine1, gross: .words)
                HStack(alignment: .top, spacing: 10) {
                    feld("plz", "PLZ", inhalt: .postalCode, tastatur: .numberPad).frame(width: 110)
                    feld("ort", "Ort", inhalt: .addressCity, gross: .words)
                }
            } header: {
                KleinKopf(titel: "Adresse").padding(.top, 10)
            }
            Section {
                feld("telefon", "Telefon", platzhalter: "Festnetz", inhalt: .telephoneNumber, tastatur: .phonePad)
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
        .fuss(OnboardingAktionen(k: k) {
            // Erst am Feld pruefen, dann mit dem Geburtsdatum als JJJJ-MM-TT speichern.
            var senden = werte
            switch OnboardingLogik.pruefeStammdaten(werte) {
            case let .fehler(f):
                fehler = f
                zeigeFeld(f.feld)
                return .erfolg("")
            case let .ok(geburtstag):
                senden["geburtsdatum"] = geburtstag
            }
            let r = await k.daten.speichereStammdaten(senden)
            fehler = r.feld.map { Profil.Fehler(feld: $0, meldung: r.meldung) }
            if !r.ok {
                guard let feld = r.feld, OnboardingLogik.stammdatenFelder.contains(feld) else { return r }
                zeigeFeld(feld)
                return .erfolg("")
            }
            return await k.weiter()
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
        fehler?.feld == name ? fehler?.meldung : nil
    }

    private func feld(
        _ name: String, _ label: String, platzhalter: String? = nil, inhalt: UITextContentType? = nil,
        tastatur: UIKeyboardType = .default, gross: TextInputAutocapitalization = .sentences
    ) -> some View {
        FormFeld(label: label, text: wert(name), platzhalter: platzhalter, fehler: fehlerText(name), inhaltsTyp: inhalt, tastatur: tastatur, gross: gross)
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
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(fehler != nil ? Farbe.red : Farbe.line2, lineWidth: 1))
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
        .fuss(OnboardingAktionen(k: k) {
            let dokumente = k.zustand.dokumente
            if dokumente.contains(where: { $0.offen && haken[Self.hakenSchluessel($0)] != true }) {
                return .fehler(OnboardingLogik.alleZustimmen)
            }
            let r = await k.daten.akzeptiereDokumente(dokumente.filter(\.offen))
            if r.ok { return await k.weiter() }
            // Etwa eine neue Fassung seit dem Laden: Texte neu laden; eine neue
            // Fassung steht dann ohne Haken da (hakenSchluessel).
            await k.neuLaden()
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
    @State private var fehler: String?
    @State private var bereit = false

    var body: some View {
        Section {
            FormFeld(
                label: "Name",
                text: Binding(get: { name }, set: { fehler = nil; name = $0 }),
                fehler: fehler, inhaltsTyp: .name, gross: .words
            )
            FormFeld(label: "Telefon", text: $telefon, inhaltsTyp: .telephoneNumber, tastatur: .phonePad)
            FormFeld(label: "Beziehung", text: $beziehung, platzhalter: "etwa Mutter, Partner")
        }
        .fuss(OnboardingAktionen(k: k) {
            let r = await k.daten.speichereNotfallkontakt(name: name, telefon: telefon, beziehung: beziehung)
            if r.feld != nil { fehler = r.meldung; return .erfolg("") }
            return r.ok ? await k.weiter() : r
        })
        .onAppear {
            guard !bereit else { return }
            bereit = true
            (name, telefon, beziehung) = OnboardingLogik.notfall(k.zustand.profil)
        }
    }
}

// MARK: - Mandat

struct SchrittMandat: View {
    let k: OnboardingKontext

    @State private var kontoinhaber = ""
    @State private var iban = ""
    @State private var bestaetigt = false

    var body: some View {
        let m = k.zustand.mandat
        switch OnboardingLogik.mandatSchritt(erledigt: k.zustand.erledigt(.mandat), vorschau: m) {
        case .liegtVor:
            SchrittHinweis(text: "Für dich liegt ein SEPA-Mandat vor. Wechseln kannst du es später im Konto.", ok: true)
                .fuss(OnboardingAktionen(k: k, speichern: k.weiter))
        case .gesperrt:
            // Ohne Mandatstext, ohne Glaeubigerdaten oder ohne Vorschau kein Mandat (Teil 21, W10).
            SchrittHinweis(text: OnboardingLogik.mandatFehlt, warnung: true)
                .fuss(OnboardingAktionen(k: k, gesperrt: true, speichern: k.weiter))
        case let .formular(mandatstext):
            // Jede Person zahlt selbst (TCM-129). Der Kontoinhaber ist fuer alle Pflicht und beginnt leer.
            MandatFelder(mandatstext: mandatstext, kontoinhaber: $kontoinhaber, iban: $iban, bestaetigt: $bestaetigt)
            .fuss(OnboardingAktionen(
                k: k, weiterText: "Mandat erteilen",
                gesperrt: kontoinhaber.trimmingCharacters(in: .whitespaces).isEmpty
            ) {
                let r = await k.daten.erteileMandat(iban: iban, kontoinhaber: kontoinhaber, bestaetigt: bestaetigt)
                return r.ok ? await k.weiter() : r
            })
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
                FormFeld(label: "IBAN", text: $iban, platzhalter: "DE…", tastatur: .asciiCapable, gross: .characters)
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
                Button { bestaetigt.toggle() } label: {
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
                .sensoryFeedback(.selection, trigger: bestaetigt)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Ich erteile dieses Mandat. Als Kontoinhaber oder mit dessen Einverständnis.")
                .accessibilityAddTraits(bestaetigt ? [.isButton, .isSelected] : .isButton)
                // Mit children: .ignore ausdruecklich: Doppeltipp mit VoiceOver setzt den Haken.
                .accessibilityAction { bestaetigt.toggle() }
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

    @State private var wahl: [String: Bool] = [:]

    var body: some View {
        let merkmale = k.zustand.merkmale
        Section {
            Text("Freiwillig. Nichts ist vorausgewählt, und du kannst alles später im Konto ändern.")
                .font(.system(size: 16)).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 6)
            if merkmale.isEmpty {
                Text("Der Verein fragt gerade keine Einwilligungen ab.").foregroundStyle(Farbe.ink2)
            }
            ForEach(merkmale, id: \.code) { m in
                OnboardingSchalter(
                    label: m.name,
                    beschreibung: m.beschreibung,
                    an: Binding(get: { wahl[m.code] ?? m.gesetzt }, set: { wahl[m.code] = $0 })
                )
            }
        }
        .fuss(OnboardingAktionen(k: k) {
            // Nur was sich geaendert hat; ein boolesches Merkmal ist "ja", sobald die Zeile existiert.
            for m in merkmale {
                let neu = wahl[m.code] ?? m.gesetzt
                if neu == m.gesetzt { continue }
                let r = neu ? await k.daten.setzeMerkmal(code: m.code, option: "ja") : await k.daten.entferneMerkmal(code: m.code)
                if !r.ok { return r }
            }
            return await k.weiter()
        })
    }
}

// MARK: - Tennis

struct SchrittTennis: View {
    let k: OnboardingKontext

    @State private var lk = ""
    @State private var nuliga = ""
    @State private var bereit = false
    @State private var fehler: String?

    var body: some View {
        Section {
            FormFeld(
                label: "LK", text: Binding(get: { lk }, set: { fehler = nil; lk = $0 }), platzhalter: "etwa 18,5", fehler: fehler,
                tastatur: .numbersAndPunctuation, gross: .characters, bedienName: LkEingabe.beschriftung
            )
            FormFeld(label: "nuLiga-ID", text: Binding(get: { nuliga }, set: { fehler = nil; nuliga = $0 }), platzhalter: "Optional", gross: .never)
        } footer: {
            if fehler == nil { Text(LkEingabe.hinweis).font(.footnote).foregroundStyle(Farbe.ink2) }
        }
        .fuss(OnboardingAktionen(k: k) {
            switch Profil.tennisEingabePruefen(lk: lk, nuligaId: nuliga) {
            case let .fehler(m):
                fehler = m
                return .fehler(m)
            case let .ok(l, n):
                let r = await k.daten.speichereTennis(lk: l ?? "", nuligaId: n ?? "")
                return r.ok ? await k.weiter() : r
            }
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

    @State private var mails: String?

    var body: some View {
        let gespeichert = k.zustand.mail
        let optionen = k.zustand.mailOptionen
        let gewaehlt = mails ?? OnboardingLogik.mailWert(gespeichert, optionen: optionen.map(\.wert))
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
                    Button { mails = o.wert } label: {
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
            .sensoryFeedback(.selection, trigger: mails)
            Karte {
                PushSchalter(symbol: "bell.badge.fill", beschreibung: "Das Gerät fragt einmal nach deiner Erlaubnis.", inListe: true)
                    .padding(16)
            }
        }
        .fuss(OnboardingAktionen(k: k, weiterText: k.letzter ? "Fertig" : "Weiter") {
            let gewaehlt = mails ?? OnboardingLogik.mailWert(gespeichert, optionen: optionen.map(\.wert))
            if !optionen.isEmpty, OnboardingLogik.mailSpeichern(gewaehlt: gewaehlt, gespeichert: gespeichert) {
                let r = await k.daten.setzeMerkmal(code: OnboardingZustand.mailMerkmal, option: gewaehlt)
                if !r.ok { return r }
            }
            return await k.weiter()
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

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { if !gesperrt { an.toggle() } } label: {
                Image(systemName: an ? "checkmark.square.fill" : "square")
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
        .sensoryFeedback(.selection, trigger: an)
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
