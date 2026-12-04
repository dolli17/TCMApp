/**
 * Die Blaetter des Kontos
 *
 * Meine Daten und Notfallkontakt (Stammdatenformular.tsx), Tennis (wie der
 * Onboarding-Schritt, TennisLogik; in einer Mannschaft dazu der Schalter
 * fuer die Telefonnummer), Einwilligungen (MerkmaleKarte.tsx),
 * Bankverbindung & Mandat (MandatAnsicht), Passwort aendern und die
 * Kuendigung (KontoloeschungFormular.tsx).
 *
 * Gestaltet nach dem Entwurf "hell und luftig": eigene Seiten mit rundem
 * Zurueck oben, Felder mit dem Etikett oben, unten gross "Speichern". Ein
 * Fehler mit Feld steht unter dem Feld, sonst oben. Wer etwas geaendert
 * hat, wird vor dem Verwerfen gefragt.
 */

import SwiftUI

struct KontoBlattInhalt: View {
    @Environment(Sitzung.self) private var sitzung
    let art: KontoBlatt
    let inhalt: KontoInhalt?
    let zu: () -> Void
    /// Gespeichert: Blatt zu, die Meldung steht auf der Seite.
    let gespeichert: (String) -> Void
    /// Etwas hat sich geaendert, das Blatt bleibt offen (Einwilligungen).
    let geaendert: () -> Void
    let erneut: () -> Void

    private var daten: Kontodaten { Kontodaten(client: sitzung.client) }
    /// Nach dem Speichern zeigt der Knopf kurz "Gespeichert", dann schliesst das Blatt.
    @State private var erledigt = false

    private var mitHaken: (String) -> Void {
        { text in
            Task {
                erledigt = true
                try? await Task.sleep(for: .seconds(0.8))
                gespeichert(text)
                erledigt = false
            }
        }
    }

    var body: some View {
        Group {
            switch art {
            case .daten, .notfall: formular
            case .tennis: tennis
            case .einwilligungen:
                FormBlatt(titel: titel, zu: zu) { einwilligungen }
            case .bank:
                FormBlatt(titel: titel, grosserTitel: true, zu: zu) { bank }
            case .passwort: PasswortAendern(zu: zu, gespeichert: mitHaken)
            case .loeschen: KuendigungFormular(daten: daten, zu: zu)
            }
        }
        .presentationDragIndicator(.visible)
        .environment(\.formErledigt, erledigt)
    }

    private var titel: String {
        switch art {
        case .daten: "Meine Daten"
        case .notfall: "Notfallkontakt"
        case .tennis: TennisLogik.titel
        case .einwilligungen: "Einwilligungen"
        case .bank: "Bankverbindung & Mandat"
        case .passwort: "Passwort ändern"
        case .loeschen: Kontoloeschung.titel
        }
    }

    // MARK: - Meine Daten und Notfallkontakt

    @ViewBuilder private var formular: some View {
        if let p = inhalt?.profil.wert ?? nil {
            if art == .daten {
                Stammdatenformular(
                    titel: titel,
                    erklaerung: "Änderungen sind sofort für den Verein sichtbar.",
                    kopf: .person(name: "\(p.firstName ?? "") \(p.lastName ?? "")", initialen: KontoLogik.initialen(vorname: p.firstName ?? "", nachname: p.lastName ?? "")),
                    reihen: [
                        [.init(name: "first_name", label: "Vorname", inhalt: .givenName, gross: .words),
                         .init(name: "last_name", label: "Nachname", inhalt: .familyName, gross: .words)],
                        [.init(name: "title", label: "Titel (freiwillig)", inhalt: .namePrefix)],
                        [.init(name: "phone", label: "Telefon", inhalt: .telephoneNumber, tastatur: .phonePad),
                         .init(name: "mobile", label: "Mobil", inhalt: .telephoneNumber, tastatur: .phonePad)],
                        [.init(name: "street", label: "Straße und Hausnummer", inhalt: .streetAddressLine1, gross: .words)],
                        [.init(name: "postcode", label: "PLZ", inhalt: .postalCode, tastatur: .numberPad, breite: 110),
                         .init(name: "city", label: "Ort", inhalt: .addressCity, gross: .words)],
                    ],
                    gesperrt: [("E-Mail", sitzung.client.auth.currentUser?.email ?? "")].filter { !$0.1.isEmpty },
                    werte: p.werte,
                    zu: zu,
                    speichern: { neu in await daten.speichereProfil(neu: neu, alt: p.werte) },
                    gespeichert: mitHaken
                )
            } else {
                Stammdatenformular(
                    titel: titel,
                    erklaerung: nil,
                    kopf: .einleitung(symbol: "phone", text: "Wen sollen wir anrufen, wenn auf der Anlage etwas passiert?"),
                    reihen: [
                        [.init(name: "emergency_contact_name", label: "Name", inhalt: .name, gross: .words)],
                        [.init(name: "emergency_contact_phone", label: "Telefon", inhalt: .telephoneNumber, tastatur: .phonePad)],
                        [.init(name: "emergency_contact_relation", label: "Verhältnis", platzhalter: "etwa Mutter, Partner")],
                    ],
                    gesperrt: [],
                    werte: p.werte,
                    zu: zu,
                    speichern: { neu in await daten.speichereNotfallkontakt(neu) },
                    gespeichert: mitHaken
                )
            }
        } else {
            FormBlatt(titel: titel, zu: zu) {
                FehlerZeile(
                    text: inhalt?.profil.fehler ?? "Deine Daten konnten nicht geladen werden.",
                    erneut: Erneut(laeuft: false, aktion: erneut)
                )
            }
        }
    }

    // MARK: - Tennis

    /// Erst wenn my_onboarding() geladen ist; sonst wuerde Speichern Leeres schicken.
    @ViewBuilder private var tennis: some View {
        if let f = inhalt?.tennis.fehler {
            FormBlatt(titel: TennisLogik.titel, zu: zu) {
                FehlerZeile(text: f, erneut: Erneut(laeuft: false, aktion: erneut))
            }
        } else {
            // Nur wer in einer Mannschaft ist, bekommt den Telefon-Schalter (set_team_phone_visible).
            let telefonVorher = (inhalt?.mannschaft.wert ?? nil)?.telefonSichtbar
            TennisFormular(
                stand: inhalt?.tennis.wert ?? nil,
                telefonSichtbar: telefonVorher,
                mannschaft: (inhalt?.profil.wert ?? nil)?.teamName,
                zu: zu,
                speichern: { lk, nuliga, interesse, telefon in
                    let r = await Onboardingdaten(client: sitzung.client)
                        .speichereTennis(lk: lk, nuligaId: nuliga, mannschaftInteresse: interesse)
                    guard r.ok, let telefon, telefon != telefonVorher else { return r }
                    return await Mannschaftsdaten(client: sitzung.client).setzeTelefonSichtbar(telefon)
                },
                gespeichert: mitHaken
            )
        }
    }

    // MARK: - Einwilligungen

    @ViewBuilder private var einwilligungen: some View {
        if let f = inhalt?.merkmale.fehler {
            FehlerZeile(text: f, erneut: Erneut(laeuft: false, aktion: erneut))
        } else {
            Einwilligungen(merkmale: KontoLogik.merkmale(inhalt?.merkmale.wert ?? []), daten: daten, geaendert: geaendert)
        }
    }

    // MARK: - Bankverbindung & Mandat

    /// Nur zum Lesen - geaendert wird es ueber den Vorstand.
    @ViewBuilder private var bank: some View {
        if let f = inhalt?.mandat.fehler {
            FehlerZeile(text: f, erneut: Erneut(laeuft: false, aktion: erneut))
        } else if let m = inhalt?.mandat.wert ?? nil {
            // Wie im Entwurf: oben die Karte mit IBAN und "Mandat aktiv", darunter die Angaben.
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Image(systemName: "building.columns").font(.system(size: 24)).foregroundStyle(Farbe.blueInk)
                    Spacer()
                    Pille(text: "Mandat aktiv", ton: .gruen)
                }
                Text(KontoLogik.ibanMaskiert(m))
                    .font(.system(size: 22, weight: .bold))
                    .tracking(1)
                    .monospacedDigit()
                    .foregroundStyle(Farbe.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let inhaber = m.holder, !inhaber.isEmpty {
                    Text(inhaber).font(.subheadline).foregroundStyle(Farbe.ink2)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [Farbe.blueSoft, Farbe.surf], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
            KleinKopf(titel: "SEPA-Lastschriftmandat").padding(.top, 10)
            Karte {
                let zeilen = KontoLogik.mandatZeilen(m).filter { $0.0 != "IBAN" }
                ForEach(Array(zeilen.enumerated()), id: \.offset) { i, zeile in
                    if i > 0 { Trenner() }
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(zeile.0).foregroundStyle(Farbe.ink2)
                        Spacer()
                        Text(zeile.1).fontWeight(.semibold).monospacedDigit().foregroundStyle(Farbe.ink).multilineTextAlignment(.trailing)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .accessibilityElement(children: .combine)
                }
            }
            Text("Die Bankverbindung ändert der Vorstand – schreib ihm, wenn sich etwas geändert hat.")
                .font(.footnote)
                .foregroundStyle(Farbe.ink2)
                .padding(.horizontal, 4)
        } else {
            GrauFlaeche {
                Label("Es liegt noch kein SEPA-Mandat vor. Bitte wende dich an den Vorstand.", systemImage: "info.circle")
                    .foregroundStyle(Farbe.ink)
            }
        }
    }
}

// MARK: - Geruest der Formulare

/**
 * Seite eines Formulars wie im Entwurf: oben rund Zurueck (als Blatt: ✕) und
 * mittig der Titel, darunter der Inhalt, unten fest der grosse Knopf
 * ("Speichern"). Mit Aenderungen fragt Zurueck erst nach.
 */
struct FormBlatt<Inhalt: View>: View {
    enum Art { case seite, blatt }
    let titel: String
    var art: Art = .seite
    /// Grosser Titel ueber dem Inhalt (Bankverbindung), sonst steht der Titel klein im Kopf.
    var grosserTitel = false
    var geaendert = false
    var laeuft = false
    /// nil: nichts zu speichern, kein Knopf unten.
    var speichern: (() -> Void)?
    var speichernLabel = "Speichern"
    var speichernGesperrt = false
    var fussHinweis: String?
    let zu: () -> Void
    @ViewBuilder var inhalt: Inhalt

    @State private var verwerfen = false
    @Environment(\.formErledigt) private var erledigt

    var body: some View {
        let seite = VStack(spacing: 0) {
            ZurueckKopf(
                titel: grosserTitel ? "" : titel,
                symbol: art == .blatt ? "xmark" : "chevron.left",
                label: art == .blatt ? "Schließen" : "Zurück",
                aktion: { geaendert ? (verwerfen = true) : zu() }
            )
            .confirmationDialog("Änderungen verwerfen?", isPresented: $verwerfen, titleVisibility: .visible) {
                Button("Verwerfen", role: .destructive, action: zu)
                Button("Weiter bearbeiten", role: .cancel) {}
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if grosserTitel {
                        Text(titel)
                            .font(.system(size: 32, weight: .heavy))
                            .tracking(-0.8)
                            .foregroundStyle(Farbe.ink)
                            .padding(.horizontal, 4)
                            .padding(.bottom, 10)
                            .accessibilityAddTraits(.isHeader)
                    }
                    inhalt
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Farbe.bg.ignoresSafeArea())
        .tint(Farbe.blue)
        .toolbar(.hidden, for: .navigationBar)
        .navigationTitle(titel)
        .modifier(FussKnopf(
            titel: speichernLabel, laeuft: laeuft, gesperrt: speichernGesperrt, hinweis: fussHinweis,
            erledigt: erledigt ? Erledigt(text: "Gespeichert") : nil, aktion: speichern
        ))

        if art == .blatt {
            NavigationStack { seite.zurueckWischen() }
                .interactiveDismissDisabled(geaendert || laeuft)
        } else {
            seite.navigationBarBackButtonHidden(true)
                // Mit Aenderungen fragt erst "Änderungen verwerfen?"; Wischen ginge daran vorbei.
                .zurueckWischenSperren(geaendert)
        }
    }
}

/// Unten fest der grosse Knopf, wenn es etwas zu tun gibt.
private struct FussKnopf: ViewModifier {
    let titel: String
    let laeuft: Bool
    let gesperrt: Bool
    let hinweis: String?
    var erledigt: Erledigt?
    let aktion: (() -> Void)?

    func body(content: Content) -> some View {
        if let aktion {
            content.fussLeiste {
                GrossKnopf(titel: titel, laeuft: laeuft, gesperrt: gesperrt, erledigt: erledigt, aktion: aktion)
                if let hinweis { Text(hinweis).font(.footnote).foregroundStyle(Farbe.ink2) }
            }
        } else {
            content
        }
    }
}

/// Ein Formularfeld wie im Entwurf: Etikett oben, weiss mit Rand, darunter rot ein Fehler.
struct FormFeld: View {
    let label: String
    @Binding var text: String
    var platzhalter: String?
    var fehler: String?
    var inhaltsTyp: UITextContentType?
    var tastatur: UIKeyboardType = .default
    var gross: TextInputAutocapitalization = .sentences
    var geheim = false
    /// Was VoiceOver und UI-Tests als Namen des Felds hoeren, wenn es vom Etikett abweicht.
    var bedienName: String?

    var body: some View {
        RahmenFeld(
            label: label, text: $text, platzhalter: platzhalter, geheim: geheim, fehler: fehler,
            inhaltsTyp: inhaltsTyp, tastatur: tastatur, gross: gross, bedienName: bedienName
        )
    }
}

/// Meldung oben im Formular: gruen bei Erfolg, rot bei Fehler.
private struct FormMeldung: View {
    let text: String
    var ok = false

    var body: some View {
        Label(text, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .font(.subheadline)
            .foregroundStyle(ok ? Farbe.greenInk : Farbe.redInk)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((ok ? Farbe.green : Farbe.red).opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onAppear { UIAccessibility.post(notification: .announcement, argument: text) }
    }
}

/// Oben auf einer Formularseite: Symbol im hellblauen Kreis und ein Satz darunter.
struct FormEinleitung: View {
    let symbol: String
    let text: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 26))
                .foregroundStyle(Farbe.blueInk)
                .frame(width: 64, height: 64)
                .background(Farbe.blueSoft, in: Circle())
                .accessibilityHidden(true)
            Text(text).font(.body).foregroundStyle(Farbe.ink2).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 12)
    }
}

/// Weisse Karte mit Titel, grauem Text darunter und rechts einem Schalter.
struct SchalterKarte: View {
    let titel: String
    var text: String?
    @Binding var an: Bool
    var gesperrt = false

    var body: some View {
        Karte(innen: 16) {
            Toggle(isOn: $an) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(titel).font(.body.weight(.semibold)).foregroundStyle(Farbe.ink)
                    if let text, !text.isEmpty {
                        Text(text).font(.subheadline).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .tint(Farbe.blue)
            .disabled(gesperrt)
            .padding(.vertical, 6)
        }
    }
}

// MARK: - Formular

private struct Stammdatenformular: View {
    struct Feld {
        let name: String
        let label: String
        var inhalt: UITextContentType?
        var tastatur: UIKeyboardType = .default
        var gross: TextInputAutocapitalization = .sentences
        var platzhalter: String?
        /// Feste Breite in der Reihe (PLZ), sonst teilen sich die Felder die Reihe.
        var breite: CGFloat?
    }

    enum Kopf {
        case person(name: String, initialen: String)
        case einleitung(symbol: String, text: String)
    }

    let titel: String
    let erklaerung: String?
    let kopf: Kopf
    let reihen: [[Feld]]
    /// Was der Vorstand aendert: grau mit Schloss.
    let gesperrt: [(String, String)]
    let werte: [String: String]
    let zu: () -> Void
    let speichern: ([String: String]) async -> Ergebnis
    let gespeichert: (String) -> Void

    @State private var entwurf: [String: String] = [:]
    @State private var fehlerFeld: String?
    @State private var meldung: Ergebnis?
    @State private var laeuft = false
    @State private var bereit = false

    private var geaendert: Bool {
        bereit && reihen.flatMap { $0 }.contains { (entwurf[$0.name] ?? "") != (werte[$0.name] ?? "") }
    }

    var body: some View {
        FormBlatt(titel: titel, geaendert: geaendert, laeuft: laeuft, speichern: absenden, zu: zu) {
            switch kopf {
            case let .person(name, initialen):
                VStack(spacing: 10) {
                    Text(initialen)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Farbe.blueInk)
                        .frame(width: 84, height: 84)
                        .background(Farbe.blueSoft, in: Circle())
                        .accessibilityHidden(true)
                    Text(name).font(.system(size: 20, weight: .bold)).foregroundStyle(Farbe.ink)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 10)
            case let .einleitung(symbol, text):
                FormEinleitung(symbol: symbol, text: text)
            }
            if let meldung, fehlerFeld == nil {
                FormMeldung(text: meldung.meldung, ok: meldung.ok)
            }
            ForEach(Array(reihen.enumerated()), id: \.offset) { _, reihe in
                HStack(alignment: .top, spacing: 10) {
                    ForEach(reihe, id: \.name) { f in
                        if let b = f.breite { feld(f).frame(width: b) } else { feld(f) }
                    }
                }
            }
            if !gesperrt.isEmpty {
                KleinKopf(titel: "Ändert der Vorstand").padding(.top, 14)
                ForEach(gesperrt, id: \.0) { g in
                    RahmenFeld(label: g.0, text: .constant(g.1), gesperrt: true)
                }
            }
            if let erklaerung {
                Text(erklaerung).font(.footnote).foregroundStyle(Farbe.ink2).padding(.horizontal, 4).padding(.top, 2)
            }
        }
        .sensoryFeedback(.error, trigger: meldung) { _, neu in neu?.ok == false }
        // Der Entwurf startet beim gespeicherten Stand.
        .onAppear {
            guard !bereit else { return }
            entwurf = werte
            bereit = true
        }
    }

    private func feld(_ f: Feld) -> some View {
        FormFeld(
            label: f.label,
            text: Binding(
                get: { entwurf[f.name] ?? "" },
                set: {
                    if fehlerFeld == f.name { fehlerFeld = nil }
                    entwurf[f.name] = $0
                }
            ),
            platzhalter: f.platzhalter,
            fehler: fehlerFeld == f.name ? meldung?.meldung : nil,
            inhaltsTyp: f.inhalt,
            tastatur: f.tastatur,
            gross: f.gross
        )
    }

    private func absenden() {
        guard !laeuft else { return }
        laeuft = true
        Task {
            let r = await speichern(entwurf)
            laeuft = false
            if r.ok {
                gespeichert(r.meldung)
            } else {
                meldung = r
                fehlerFeld = r.feld
            }
        }
    }
}

// MARK: - Tennis

/// Dieselben Felder wie der Onboarding-Schritt (SchrittTennis); der Fehler steht am Feld.
private struct TennisFormular: View {
    let stand: OnboardingZustand.Tennis?
    /// nil ohne Mannschaft: dann fehlt der Schalter fuer die Telefonnummer.
    let telefonSichtbar: Bool?
    var mannschaft: String?
    let zu: () -> Void
    let speichern: (String, String, Bool, Bool?) async -> Ergebnis
    let gespeichert: (String) -> Void

    @State private var lk = ""
    @State private var nuliga = ""
    @State private var interesse = false
    @State private var telefon = false
    @State private var bereit = false
    @State private var meldung: Ergebnis?
    @State private var laeuft = false

    @Environment(\.zuMannschaft) private var zuMannschaft

    private var geaendert: Bool {
        guard bereit else { return false }
        let (l, n, i) = TennisLogik.entwurf(stand)
        return lk != l || nuliga != n || interesse != i || (telefonSichtbar != nil && telefon != telefonSichtbar)
    }

    var body: some View {
        let gespeicherteLk = TennisLogik.entwurf(stand).0
        FormBlatt(titel: TennisLogik.titel, geaendert: geaendert, laeuft: laeuft, speichern: absenden, zu: zu) {
            if let meldung, meldung.feld == nil {
                FormMeldung(text: meldung.meldung, ok: meldung.ok)
            }
            // Der gespeicherte Stand gross auf der blauen Karte, wie im Entwurf.
            if !gespeicherteLk.isEmpty {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Aktuell").font(.subheadline.weight(.semibold))
                        Text("Leistungsklasse").font(.subheadline)
                    }
                    .opacity(0.9)
                    Spacer()
                    Text(gespeicherteLk.uppercased().hasPrefix("LK") ? gespeicherteLk : "LK \(gespeicherteLk)")
                        .font(.system(size: 44, weight: .heavy))
                        .tracking(-1)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .foregroundStyle(Farbe.onBrand)
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
                .background(
                    Entwurf.verlauf,
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                )
                .padding(.bottom, 6)
                .accessibilityElement(children: .combine)
            }
            KleinKopf(titel: "Spielstärke").padding(.top, 8)
            FormFeld(
                label: "LK oder geschätzte LK",
                text: Binding(get: { lk }, set: { lk = $0; feldGeaendert(TennisLogik.feldLk) }),
                platzhalter: "etwa 14,5",
                fehler: fehler(TennisLogik.feldLk),
                tastatur: .numbersAndPunctuation,
                gross: .characters,
                bedienName: LkEingabe.beschriftung
            )
            FormFeld(
                label: TennisLogik.nuligaLabel,
                text: Binding(get: { nuliga }, set: { nuliga = $0; feldGeaendert(TennisLogik.feldNuliga) }),
                platzhalter: "freiwillig",
                fehler: fehler(TennisLogik.feldNuliga),
                gross: .never
            )
            Text("\(TennisLogik.lkWarum) \(LkEingabe.hinweis)").font(.footnote).foregroundStyle(Farbe.ink2).padding(.horizontal, 4)
            SchalterKarte(titel: TennisLogik.interesseLabel, an: $interesse, gesperrt: laeuft).padding(.top, 8)
            if telefonSichtbar != nil {
                KleinKopf(titel: MannschaftLogik.titel).padding(.top, 14)
                Karte {
                    Button {
                        zu()
                        zuMannschaft()
                    } label: {
                        SymbolZeile(symbol: "person.3", titel: mannschaft ?? MannschaftLogik.titel, neben: "Zur Mannschaft")
                    }
                    .buttonStyle(.plain)
                    Trenner()
                    Toggle(MannschaftLogik.telefonLabel, isOn: $telefon)
                        .tint(Farbe.blue)
                        .disabled(laeuft)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
                Text(MannschaftLogik.telefonBeschreibung).font(.footnote).foregroundStyle(Farbe.ink2).padding(.horizontal, 4)
            }
        }
        // Der Entwurf startet beim gespeicherten Stand.
        .onAppear {
            guard !bereit else { return }
            (lk, nuliga, interesse) = TennisLogik.entwurf(stand)
            telefon = telefonSichtbar ?? false
            bereit = true
        }
    }

    private func fehler(_ feld: String) -> String? {
        meldung?.feld == feld ? meldung?.meldung : nil
    }

    private func feldGeaendert(_ feld: String) {
        if meldung?.feld == feld { meldung = nil }
    }

    private func absenden() {
        guard !laeuft else { return }
        laeuft = true
        Task {
            let r = await speichern(lk, nuliga, interesse, telefonSichtbar == nil ? nil : telefon)
            laeuft = false
            if r.ok {
                gespeichert(r.meldung)
            } else {
                meldung = r
            }
        }
    }
}

// MARK: - Einwilligungen

/**
 * Nur Merkmale, die das Mitglied selbst setzen darf. Ob es sie aendern darf,
 * entscheidet die Datenbank - darf_ich kommt fertig aus der RPC. Jede
 * Aenderung gilt sofort, wie ein Schalter in Einstellungen.
 */
private struct Einwilligungen: View {
    let merkmale: [Merkmal]
    let daten: Kontodaten
    let geaendert: () -> Void

    @State private var laeuft = false
    @State private var meldung: Ergebnis?
    @State private var texte: [String: String] = [:]

    var body: some View {
        if let meldung, !meldung.ok {
            FormMeldung(text: meldung.meldung)
        }
        // Wie im Entwurf: jede Einwilligung als eigene Karte.
        ForEach(merkmale) { m in
            if m.darstellung == .jaNein {
                SchalterKarte(
                    titel: m.name,
                    text: [m.beschreibung, m.gesetzt ? m.werte.first?.seit.map { "Erteilt am \(KontoLogik.tagDatum($0))." } : nil]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " "),
                    an: Binding(get: { m.gesetzt }, set: { ja in
                        guard ja != m.gesetzt else { return }
                        ausfuehren { ja ? await daten.setzeMerkmal(code: m.code, option: "true") : await daten.entferneMerkmal(code: m.code) }
                    }),
                    gesperrt: laeuft
                )
            } else {
                Karte(innen: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.name).font(.body.weight(.semibold)).foregroundStyle(Farbe.ink)
                        if !m.beschreibung.isEmpty {
                            Text(m.beschreibung).font(.subheadline).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.bottom, 6)
                    bedienung(m)
                }
            }
        }
        .sensoryFeedback(trigger: meldung) { _, neu in
            guard let neu else { return nil }
            return neu.ok ? .success : .error
        }
        Text("Was du hier setzt, kannst du jederzeit wieder zurücknehmen.").font(.footnote).foregroundStyle(Farbe.ink2).padding(.horizontal, 4)
    }

    @ViewBuilder private func bedienung(_ m: Merkmal) -> some View {
        switch m.darstellung {
        case .nurLesen:
            Text(KontoLogik.nurLesenText(m)).foregroundStyle(Farbe.ink2)
        case .jaNein:
            EmptyView()
        case .einzelwahl:
            ForEach(Array(m.optionen.enumerated()), id: \.element.value) { i, o in
                if i > 0 { Rectangle().fill(Farbe.line).frame(height: 1) }
                wahlZeile(o.label ?? o.value, an: m.werte.first?.option == o.value) {
                    guard o.value != m.werte.first?.option else { return }
                    ausfuehren { await daten.setzeMerkmal(code: m.code, option: o.value) }
                }
            }
        case .liste:
            ForEach(Array(m.optionen.enumerated()), id: \.element.value) { i, o in
                let an = m.werte.contains { $0.option == o.value }
                if i > 0 { Rectangle().fill(Farbe.line).frame(height: 1) }
                wahlZeile(o.label ?? o.value, an: an) {
                    ausfuehren {
                        an ? await daten.entferneMerkmal(code: m.code, option: o.value)
                            : await daten.setzeMerkmal(code: m.code, option: o.value)
                    }
                }
            }
        case .eingabe:
            HStack {
                TextField(
                    "", text: Binding(get: { texte[m.code] ?? m.werte.first?.text ?? "" }, set: { texte[m.code] = $0 }),
                    prompt: Text(m.name).foregroundStyle(Farbe.muted)
                )
                .keyboardType(m.art == "number" ? .decimalPad : .default)
                .accessibilityLabel(m.name)
                if let t = texte[m.code], t != (m.werte.first?.text ?? "") {
                    Button("Sichern") { ausfuehren { await daten.setzeMerkmal(code: m.code, text: t) } }
                        .buttonStyle(.borderless)
                        .font(.body.weight(.semibold))
                        .disabled(laeuft)
                }
            }
            .padding(.vertical, 8)
        }
    }

    /// Wie im Entwurf: rechts ein runder Haken, gewaehlt blau gefuellt.
    private func wahlZeile(_ text: String, an: Bool, aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            HStack(spacing: 12) {
                Text(text).font(.body).foregroundStyle(Farbe.ink).frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    if an {
                        Circle().fill(Farbe.blue)
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(Farbe.onBrand)
                    } else {
                        Circle().strokeBorder(Farbe.line2, lineWidth: 2)
                    }
                }
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(laeuft)
        .accessibilityAddTraits(an ? .isSelected : [])
    }

    private func ausfuehren(_ tun: @escaping () async -> Ergebnis) {
        guard !laeuft else { return }
        laeuft = true
        Task {
            let r = await tun()
            laeuft = false
            meldung = r
            if r.ok {
                texte = [:]
                geaendert()
            }
        }
    }
}

// MARK: - Passwort aendern

/// Neues Passwort fuer das angemeldete Konto, ohne Link aus der E-Mail.
private struct PasswortAendern: View {
    @Environment(Sitzung.self) private var sitzung
    let zu: () -> Void
    let gespeichert: (String) -> Void

    @State private var passwort = ""
    @State private var wiederholung = ""
    @State private var fehler: String?
    @State private var laeuft = false

    var body: some View {
        FormBlatt(
            titel: "Passwort ändern", geaendert: !passwort.isEmpty || !wiederholung.isEmpty, laeuft: laeuft,
            speichern: speichern, speichernGesperrt: passwort.isEmpty || wiederholung.isEmpty, zu: zu
        ) {
            if let email = sitzung.client.auth.currentUser?.email {
                FormEinleitung(symbol: "lock", text: "Für \(email)")
            }
            if let fehler { FormMeldung(text: fehler) }
            FormFeld(label: "Neues Passwort", text: $passwort, inhaltsTyp: .newPassword, gross: .never, geheim: true)
            FormFeld(
                label: "Passwort wiederholen", text: $wiederholung, platzhalter: "Erforderlich", inhaltsTyp: .newPassword, gross: .never, geheim: true
            )
                .onSubmit(speichern)
            Text(PasswortTexte.setzenUnterzeile).font(.footnote).foregroundStyle(Farbe.ink2).padding(.horizontal, 4)
        }
        .sensoryFeedback(.error, trigger: fehler) { _, neu in neu != nil }
    }

    private func speichern() {
        guard !laeuft else { return }
        fehler = PasswortRegeln.pruefen(passwort: passwort, wiederholung: wiederholung)
        guard fehler == nil else { return }
        laeuft = true
        Task {
            let meldung = await sitzung.passwortSpeichern(passwort, imKonto: true)
            laeuft = false
            if let meldung {
                fehler = meldung
            } else {
                gespeichert("Passwort gespeichert.")
            }
        }
    }
}

// MARK: - Kuendigung

/**
 * Erklaerung, freiwillige Nachricht und unten rot "Kündigung beantragen";
 * die Rueckfrage kommt als Action Sheet, das Destruktive oben.
 */
private struct KuendigungFormular: View {
    let daten: Kontodaten
    let zu: () -> Void

    @State private var nachricht = ""
    @State private var rueckfrage = false
    @State private var laeuft = false
    @State private var meldung: Ergebnis?
    @State private var verwerfen = false

    var body: some View {
        // Wie im Entwurf: Blatt mit rotem Kicker, grossem Titel, Erklaerung, Hinweis und unten rot der Knopf.
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Kündigen")
                                .font(.footnote.weight(.bold))
                                .tracking(0.6)
                                .textCase(.uppercase)
                                .foregroundStyle(Farbe.redInk)
                            Text(Kontoloeschung.titel)
                                .font(.system(size: 28, weight: .heavy))
                                .tracking(-0.6)
                                .foregroundStyle(Farbe.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityAddTraits(.isHeader)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        RunderKnopf(symbol: "xmark", label: "Schließen", groesse: 36, farbe: Farbe.ink2) {
                            nachricht.isEmpty || meldung?.ok == true ? zu() : (verwerfen = true)
                        }
                        .confirmationDialog("Änderungen verwerfen?", isPresented: $verwerfen, titleVisibility: .visible) {
                            Button("Verwerfen", role: .destructive, action: zu)
                            Button("Weiter bearbeiten", role: .cancel) {}
                        }
                    }
                    if let meldung {
                        FormMeldung(text: meldung.meldung, ok: meldung.ok)
                    }
                    if let erster = Kontoloeschung.erklaerung.first {
                        Text(erster).font(.body).foregroundStyle(Farbe.ink).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(Kontoloeschung.erklaerung.dropFirst(), id: \.self) { satz in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "info.circle").foregroundStyle(Farbe.ink2).accessibilityHidden(true)
                            Text(satz).font(.subheadline).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    if meldung?.ok != true {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Nachricht an den Vorstand").font(.headline).foregroundStyle(Farbe.ink)
                            TextField(
                                "", text: Binding(
                                    get: { nachricht },
                                    set: { nachricht = $0.utf16.count > Kontoloeschung.nachrichtMax ? String($0.prefix(Kontoloeschung.nachrichtMax)) : $0 }
                                ),
                                prompt: Text("Freiwillig").foregroundStyle(Farbe.muted),
                                axis: .vertical
                            )
                            .lineLimit(4...8)
                            .disabled(laeuft)
                            .accessibilityLabel(Kontoloeschung.nachrichtLabel)
                            .padding(14)
                            .frame(minHeight: 110, alignment: .topLeading)
                            .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
            if meldung?.ok != true {
                VStack {
                    GrossKnopf(titel: Kontoloeschung.absenden, stil: .rot, laeuft: laeuft) { rueckfrage = true }
                        .confirmationDialog(Kontoloeschung.bestaetigungFrage, isPresented: $rueckfrage, titleVisibility: .visible) {
                            Button(Kontoloeschung.bestaetigen, role: .destructive, action: senden)
                            Button(Kontoloeschung.abbrechen, role: .cancel) {}
                        }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .overlay(alignment: .top) { Rectangle().fill(Farbe.line).frame(height: 1) }
            }
        }
        .background(Farbe.bg.ignoresSafeArea())
        .interactiveDismissDisabled(!nachricht.isEmpty && meldung?.ok != true)
        .sensoryFeedback(trigger: meldung) { _, neu in
            guard let neu else { return nil }
            return neu.ok ? .success : .error
        }
    }

    private func senden() {
        guard !laeuft else { return }
        laeuft = true
        Task {
            let r = await daten.beantrageKontoloeschung(nachricht)
            laeuft = false
            meldung = r
        }
    }
}

// MARK: - Geruest

/**
 * Aufbau aller Konto-Blaetter wie bei den Buchungsblaettern: Titel und X fest
 * oben, der Inhalt rollt, die Aktion steht abgesetzt unten.
 */
struct KontoBlattGeruest<Inhalt: View, Fuss: View>: View {
    let titel: String
    var unterzeile: String?
    let zu: () -> Void
    @ViewBuilder var inhalt: Inhalt
    @ViewBuilder var fuss: Fuss

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(titel)
                        .font(Schrift.display(.fett, 26, relativeTo: .title))
                        .tracking(Tokens.Schrift.laufweiteTitel)
                        .foregroundStyle(Farbe.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let unterzeile {
                        Text(unterzeile)
                            .font(Schrift.text(.normal, 15))
                            .foregroundStyle(Farbe.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
                SchliessenKnopf(aktion: zu)
            }
            .padding(.horizontal, Tokens.Abstand.rand)
            .padding(.top, 24)
            .padding(.bottom, 16)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) { inhalt }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Tokens.Abstand.rand)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
            if Fuss.self != EmptyView.self {
                Farbe.line.frame(height: 1)
                VStack(spacing: 10) { fuss }
                    .padding(.horizontal, Tokens.Abstand.rand)
                    .padding(.top, 14)
                    .padding(.bottom, 10)
            }
        }
        .background(Farbe.bg)
    }
}

extension KontoBlattGeruest where Fuss == EmptyView {
    init(titel: String, unterzeile: String? = nil, zu: @escaping () -> Void, @ViewBuilder inhalt: () -> Inhalt) {
        self.init(titel: titel, unterzeile: unterzeile, zu: zu, inhalt: inhalt) { EmptyView() }
    }
}

private struct FormErledigtSchluessel: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Gespeichert: der Knopf unten zeigt kurz "Gespeichert" (Animationen).
    var formErledigt: Bool {
        get { self[FormErledigtSchluessel.self] }
        set { self[FormErledigtSchluessel.self] = newValue }
    }
}
