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
        if k.zustand.status[OnboardingSchrittKey.passwort.rawValue] == true {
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

    @State private var werte: [String: String] = [:]
    @State private var fehler: Profil.Fehler?

    var body: some View {
        Group {
            Section {
                HStack(alignment: .top, spacing: 10) {
                    feld("first_name", "Vorname", inhalt: .givenName, gross: .words)
                    feld("last_name", "Nachname", inhalt: .familyName, gross: .words)
                }
                feld("title", "Titel", platzhalter: "Optional", inhalt: .namePrefix)
                Geburtstag(text: wert("birthday"), fehler: fehlerText("birthday"))
                Text("Geschlecht").font(.caption).foregroundStyle(Farbe.ink2).padding(.top, 4).accessibilityHidden(true)
                WahlFelder(optionen: OnboardingLogik.geschlechter.map { ($0.wert, $0.label) }, auswahl: wert("gender"))
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Geschlecht")
                if let f = fehlerText("gender") { FeldFehler(text: f) }
            } header: {
                KleinKopf(titel: "Person").padding(.top, 6)
            }
            Section {
                feld("street", "Straße", inhalt: .streetAddressLine1, gross: .words)
                HStack(alignment: .top, spacing: 10) {
                    feld("postcode", "PLZ", inhalt: .postalCode, tastatur: .numberPad).frame(width: 110)
                    feld("city", "Ort", inhalt: .addressCity, gross: .words)
                }
            } header: {
                KleinKopf(titel: "Adresse").padding(.top, 10)
            }
            Section {
                feld("phone", "Telefon", platzhalter: "Festnetz", inhalt: .telephoneNumber, tastatur: .phonePad)
                feld("mobile", "Mobil", inhalt: .telephoneNumber, tastatur: .phonePad)
                RahmenFeld(label: "E-Mail", text: .constant(k.zustand.stammdaten.email ?? ""), gesperrt: true)
            } header: {
                KleinKopf(titel: "Kontakt").padding(.top, 10)
            } footer: {
                Text("Telefon oder Mobil genügt. Die E-Mail-Adresse ist dein Login; ändern kann sie der Vorstand.")
                    .font(.footnote)
                    .foregroundStyle(Farbe.ink2)
            }
        }
        .fuss(OnboardingAktionen(k: k) {
            let r = await k.daten.speichereStammdaten(werte)
            fehler = r.feld.map { Profil.Fehler(feld: $0, meldung: r.meldung) }
            if !r.ok { return fehler == nil ? r : .erfolg("") }
            return await k.weiter()
        })
        .onAppear { if werte.isEmpty { werte = OnboardingLogik.stammdatenWerte(k.zustand.stammdaten) } }
    }

    private func wert(_ name: String) -> Binding<String> {
        Binding(get: { werte[name] ?? "" }, set: {
            if fehler?.feld == name { fehler = nil }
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
        // Wie im Entwurf ein Feld mit Rand; der System-Waehler liegt darueber.
        VStack(alignment: .leading, spacing: 2) {
            Text("Geburtsdatum").font(.caption).foregroundStyle(fehler != nil ? Farbe.redInk : Farbe.ink2)
            Text(text.isEmpty ? "Datum wählen" : text).font(.system(size: 17)).foregroundStyle(text.isEmpty ? Farbe.muted : Farbe.ink)
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .padding(.horizontal, 12)
        .background(Farbe.surf, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(fehler != nil ? Farbe.red : Farbe.line2, lineWidth: 1))
        .overlay {
            DatePicker(
                "Geburtsdatum",
                selection: Binding(
                    get: { OnboardingLogik.datum(ausDeutsch: text) ?? OnboardingLogik.datum(ausDeutsch: "01.01.1970") ?? Date() },
                    set: { text = OnboardingLogik.deutsch($0) }
                ),
                in: Self.von...Date(),
                displayedComponents: .date
            )
            .labelsHidden()
            .environment(\.locale, Locale(identifier: "de_DE"))
            .environment(\.timeZone, Zeit.berlinZone)
            .scaleEffect(x: 3, y: 1.4)
            .colorMultiply(.clear)
            .opacity(0.011)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        if let fehler { FeldFehler(text: fehler) }
    }
}

// MARK: - Rechtliches

struct SchrittRechtliches: View {
    @Environment(Sitzung.self) private var sitzung
    let k: OnboardingKontext

    @State private var haken: [String: Bool] = [:]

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
                    text: OnboardingLogik.zustimmungstext(code: d.code, titel: d.title),
                    wort: d.title,
                    link: sitzung.umgebung.webLink("/\(d.code)"),
                    fassung: OnboardingLogik.fassung(d),
                    an: Binding(get: { haken[d.code] ?? (d.zugestimmtAm != nil) }, set: { haken[d.code] = $0 }),
                    gesperrt: d.zugestimmtAm != nil
                )
            }
        }
        .fuss(OnboardingAktionen(k: k) {
            let dokumente = k.zustand.dokumente
            if dokumente.contains(where: { !(haken[$0.code] ?? ($0.zugestimmtAm != nil)) }) {
                return .fehler(OnboardingLogik.alleZustimmen)
            }
            let r = await k.daten.akzeptiereDokumente(dokumente.filter { $0.zugestimmtAm == nil }.map(\.code))
            return r.ok ? await k.weiter() : r
        })
    }
}

// MARK: - Erziehungsberechtigte

struct SchrittErziehungsberechtigte: View {
    let k: OnboardingKontext

    @State private var name = ""
    @State private var email = ""
    @State private var telefon = ""
    @State private var zustimmung = false
    @State private var fehler: Profil.Fehler?
    @State private var bereit = false

    var body: some View {
        Group {
            Section {
                FormFeld(label: "Name", text: feld("name", $name), fehler: fehlerText("name"), inhaltsTyp: .name, gross: .words)
                FormFeld(label: "E-Mail", text: feld("email", $email), fehler: fehlerText("email"), inhaltsTyp: .emailAddress,
                         tastatur: .emailAddress, gross: .never)
                FormFeld(label: "Telefon", text: feld("email", $telefon), inhaltsTyp: .telephoneNumber, tastatur: .phonePad)
            } footer: {
                Text("E-Mail oder Telefon genügt.").font(.footnote).foregroundStyle(Farbe.ink2)
            }
            Section {
                OnboardingSchalter(
                    label: "Zustimmung zur Mitgliedschaft",
                    beschreibung: "Die erziehungsberechtigte Person ist damit einverstanden, dass \(k.zustand.stammdaten.firstName ?? "") Mitglied im Verein ist.",
                    an: $zustimmung
                )
            }
        }
        .fuss(OnboardingAktionen(k: k) {
            let r = await k.daten.speichereErziehungsberechtigte(name: name, email: email, telefon: telefon, zustimmung: zustimmung)
            fehler = r.feld.map { Profil.Fehler(feld: $0, meldung: r.meldung) }
            if !r.ok { return fehler == nil ? r : .erfolg("") }
            return await k.weiter()
        })
        .onAppear {
            guard !bereit else { return }
            bereit = true
            let e = k.zustand.erziehungsberechtigte
            (name, email, telefon, zustimmung) = (e.name ?? "", e.email ?? "", e.phone ?? "", e.zustimmungAm != nil)
        }
    }

    private func feld(_ name: String, _ wert: Binding<String>) -> Binding<String> {
        Binding(get: { wert.wrappedValue }, set: {
            if fehler?.feld == name { fehler = nil }
            wert.wrappedValue = $0
        })
    }

    private func fehlerText(_ name: String) -> String? {
        fehler?.feld == name ? fehler?.meldung : nil
    }
}

// MARK: - Notfallkontakt

struct SchrittNotfallkontakt: View {
    let k: OnboardingKontext

    @State private var name = ""
    @State private var telefon = ""
    @State private var verhaeltnis = ""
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
            FormFeld(label: "Verhältnis", text: $verhaeltnis, platzhalter: "etwa Mutter, Partner")
        }
        .fuss(OnboardingAktionen(k: k) {
            let r = await k.daten.speichereNotfallkontakt(name: name, telefon: telefon, verhaeltnis: verhaeltnis)
            if r.feld != nil { fehler = r.meldung; return .erfolg("") }
            return r.ok ? await k.weiter() : r
        })
        .onAppear {
            guard !bereit else { return }
            bereit = true
            (name, telefon, verhaeltnis) = OnboardingLogik.notfallVorbelegung(k.zustand)
        }
    }
}

// MARK: - SEPA

struct SchrittSepa: View {
    let k: OnboardingKontext

    @State private var kontoinhaber: String?
    @State private var iban = ""
    @State private var bestaetigt = false

    var body: some View {
        let m = k.zustand.mandat
        if m.vorhanden {
            SchrittHinweis(text: "Für dich liegt ein SEPA-Mandat vor (Mandatsreferenz \(m.referenz ?? "–")). Ändern kann es der Vorstand.", ok: true)
                .fuss(OnboardingAktionen(k: k, weiterText: "Konto freischalten", speichern: k.weiter))
        } else if !m.moeglich {
            SchrittHinweis(
                text: "Die Gläubigerdaten des Vereins fehlen noch, deshalb lässt sich das Mandat gerade nicht erteilen. Bitte wende dich an den Vorstand.",
                warnung: true
            )
            .fuss(OnboardingAktionen(k: k, gesperrt: true, speichern: k.weiter))
        } else {
            // Erst die Angaben, dann der Mandatstext, darunter die Zustimmung.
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
                        text: Binding(get: { kontoinhaber ?? m.kontoinhaberVorschlag ?? "" }, set: { kontoinhaber = $0 }),
                        inhaltsTyp: .name,
                        gross: .words
                    )
                    FormFeld(label: "IBAN", text: $iban, platzhalter: "DE…", tastatur: .asciiCapable, gross: .characters)
                } footer: {
                    if k.zustand.minderjaehrig {
                        Text("Bei Kindern ist der Kontoinhaber ein Elternteil.").font(.footnote).foregroundStyle(Farbe.ink2)
                    }
                }
                Section {
                    Text(OnboardingLogik.mandatstext(m))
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
                } header: {
                    KleinKopf(titel: "Mandat").padding(.top, 10)
                }
            }
            .fuss(OnboardingAktionen(k: k, weiterText: "Mandat erteilen") {
                let r = await k.daten.erteileMandat(
                    iban: iban, kontoinhaber: kontoinhaber ?? m.kontoinhaberVorschlag ?? "", bestaetigt: bestaetigt
                )
                return r.ok ? await k.weiter() : r
            })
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
                    beschreibung: m.description,
                    an: Binding(get: { wahl[m.code] ?? m.gesetzt }, set: { wahl[m.code] = $0 })
                )
            }
        }
        .fuss(OnboardingAktionen(k: k) {
            // Nur was sich geaendert hat; ein boolesches Merkmal ist "ja", sobald die Zeile existiert.
            let konto = Kontodaten(client: sitzung.client)
            for m in merkmale {
                let neu = wahl[m.code] ?? m.gesetzt
                if neu == m.gesetzt { continue }
                let r = neu ? await konto.setzeMerkmal(code: m.code, option: "true") : await konto.entferneMerkmal(code: m.code)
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
    @State private var interesse = false
    @State private var bereit = false
    /// Erst nach dem ersten Speichern pruefen - nicht schon beim Tippen meckern.
    @State private var geprueft = false

    var body: some View {
        Group {
            Section {
                FormFeld(
                    label: "LK", text: $lk, platzhalter: "etwa 18,5", fehler: geprueft ? LkEingabe.fehler(lk) : nil,
                    tastatur: .numbersAndPunctuation, gross: .characters, bedienName: LkEingabe.beschriftung
                )
                FormFeld(label: "nuLiga-ID", text: $nuliga, platzhalter: "Optional", gross: .never)
            } footer: {
                Text(LkEingabe.hinweis).font(.footnote).foregroundStyle(Farbe.ink2)
            }
            Section {
                OnboardingSchalter(label: "Interesse an einer Mannschaft", an: $interesse)
            }
        }
        .fuss(OnboardingAktionen(k: k) {
            geprueft = true
            let r = await k.daten.speichereTennis(lk: lk, nuligaId: nuliga, mannschaftInteresse: interesse)
            return r.ok ? await k.weiter() : r
        })
        .onAppear {
            guard !bereit else { return }
            bereit = true
            let t = k.zustand.tennis
            (lk, nuliga, interesse) = (t.tennisLk ?? "", t.nuligaId ?? "", t.mannschaftInteresse)
        }
    }
}

// MARK: - App-Einstellungen

struct SchrittEinstellungen: View {
    @Environment(Sitzung.self) private var sitzung
    let k: OnboardingKontext

    @State private var mails: String?

    var body: some View {
        let gespeichert = k.zustand.einstellungen.bookingMail
        let gewaehlt = mails ?? OnboardingLogik.buchungsmail(gespeichert)
        Group {
            Karte {
                VStack(alignment: .leading, spacing: 3) {
                    Text("E-Mails zu deinen Buchungen").font(.system(size: 17, weight: .semibold)).foregroundStyle(Farbe.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("In der App siehst du Änderungen an deinen Buchungen in jedem Fall.")
                        .font(.system(size: 14)).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                ForEach(OnboardingLogik.buchungsmails, id: \.wert) { o in
                    let aktiv = o.wert == gewaehlt
                    Trenner()
                    Button { mails = o.wert } label: {
                        HStack {
                            Text(o.label).font(.system(size: 17)).foregroundStyle(Farbe.ink)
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
            let gewaehlt = mails ?? OnboardingLogik.buchungsmail(gespeichert)
            if OnboardingLogik.buchungsmailSpeichern(gewaehlt: gewaehlt, gespeichert: gespeichert) {
                let r = await Kontodaten(client: sitzung.client).setzeMerkmal(code: "booking_mail", option: gewaehlt)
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
