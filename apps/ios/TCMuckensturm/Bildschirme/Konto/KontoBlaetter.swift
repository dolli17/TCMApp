/**
 * Die Blaetter des Kontos
 *
 * Meine Daten und Notfallkontakt (person_aendern), Tennis (LK und
 * nuLiga-ID, TennisLogik), Einwilligungen (meine_merkmale),
 * Bankverbindung & Mandat (mein_mandat), das Mandat hinzufuegen oder
 * wechseln (mandat_erteilen, TCM-123), Passwort aendern und am Ende
 * Kuendigen (Mitglied) bzw. Konto loeschen (ohne Mitgliedschaft), wie
 * KontoBlaetter.kt der Android-App. Alles fuer die Person der Seite (kontoHandeln, Konto „Familie“).
 *
 * Gestaltet nach dem Entwurf "hell und luftig": eigene Seiten mit rundem
 * Zurueck oben, Felder mit dem Etikett oben, unten gross "Speichern". Ein
 * Fehler mit Feld steht unter dem Feld, sonst oben. Wer etwas geaendert
 * hat, wird vor dem Verwerfen gefragt.
 */

import SwiftUI

struct KontoBlattInhalt: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.kontoHandeln) private var kontoHandeln
    let art: KontoBlatt
    let inhalt: KontoInhalt?
    /// Von der Bankseite zum Formular des Mandats; nil, wo es das nicht gibt.
    var zuMandat: (() -> Void)?
    let zu: () -> Void
    /// Gespeichert: Blatt zu, die Meldung steht auf der Seite.
    let gespeichert: (String) -> Void
    /// Etwas hat sich geaendert, das Blatt bleibt offen (Einwilligungen).
    let geaendert: () -> Void
    let erneut: () -> Void

    private var handeln: Handeln { kontoHandeln ?? sitzung.handeln }
    private var daten: Kontodaten { Kontodaten(Rpc(client: sitzung.client, wahl: handeln.stand)) }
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
                let knopf = eigeneAbrechnung && inhalt?.mandat.fehler == nil ? mandatAktion?.knopf : nil
                FormBlatt(titel: titel, grosserTitel: true, speichern: knopf == nil ? nil : zuMandat, speichernLabel: knopf ?? "", zu: zu) { bank }
            case .mandat: mandat
            case .passwort: PasswortAendern(zu: zu, gespeichert: mitHaken)
            case .loeschen: EndeFormular(profil: inhalt?.profil.wert ?? nil, daten: daten, zu: zu, geaendert: geaendert)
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
        case .mandat: "Mandat"
        case .passwort: "Passwort ändern"
        case .loeschen: (inhalt?.profil.wert ?? nil)?.mitglied == false ? KontoLoeschen.titel : Kuendigung.titel
        }
    }

    // MARK: - Meine Daten und Notfallkontakt

    @ViewBuilder private var formular: some View {
        if let p = inhalt?.profil.wert ?? nil {
            if art == .daten {
                Stammdatenformular(
                    titel: titel,
                    erklaerung: "Änderungen sind sofort für den Verein sichtbar.",
                    kopf: .person(name: "\(p.vorname) \(p.nachname)", initialen: KontoLogik.initialen(vorname: p.vorname, nachname: p.nachname)),
                    reihen: [
                        [.init(name: "vorname", label: "Vorname", inhalt: .givenName, gross: .words),
                         .init(name: "nachname", label: "Nachname", inhalt: .familyName, gross: .words)],
                        [.init(name: "titel", label: "Titel (freiwillig)", inhalt: .namePrefix)],
                        [.init(name: "telefon", label: "Telefon", inhalt: .telephoneNumber, tastatur: .phonePad),
                         .init(name: "mobil", label: "Mobil", inhalt: .telephoneNumber, tastatur: .phonePad)],
                        [.init(name: "strasse", label: "Straße und Hausnummer", inhalt: .streetAddressLine1, gross: .words)],
                        [.init(name: "plz", label: "PLZ", inhalt: .postalCode, tastatur: .numberPad, breite: 110),
                         .init(name: "ort", label: "Ort", inhalt: .addressCity, gross: .words)],
                    ],
                    gesperrt: [("E-Mail", p.email ?? "")].filter { !$0.1.isEmpty },
                    werte: p.formWerte,
                    zu: zu,
                    speichern: { neu in await daten.speichereProfil(neu: neu.mapValues { Optional($0) }, alt: p.felder) },
                    gespeichert: mitHaken
                )
            } else {
                Stammdatenformular(
                    titel: titel,
                    erklaerung: nil,
                    kopf: .einleitung(symbol: "phone", text: "Wen sollen wir anrufen, wenn auf der Anlage etwas passiert?"),
                    reihen: [
                        [.init(name: "notfall_name", label: "Name", inhalt: .name, gross: .words)],
                        [.init(name: "notfall_telefon", label: "Telefon", inhalt: .telephoneNumber, tastatur: .phonePad)],
                        [.init(name: "notfall_beziehung", label: "Verhältnis", platzhalter: "etwa Mutter, Partner")],
                    ],
                    gesperrt: [],
                    werte: p.formWerte,
                    zu: zu,
                    speichern: { neu in await daten.speichereProfil(neu: neu.mapValues { Optional($0) }, alt: p.felder) },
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

    /// Erst wenn mein_profil() geladen ist; sonst wuerde Speichern Leeres schicken.
    @ViewBuilder private var tennis: some View {
        if let f = inhalt?.profil.fehler {
            FormBlatt(titel: TennisLogik.titel, zu: zu) {
                FehlerZeile(text: f, erneut: Erneut(laeuft: false, aktion: erneut))
            }
        } else {
            TennisFormular(
                profil: inhalt?.profil.wert ?? nil,
                zu: zu,
                speichern: { lk, nuliga in await daten.speichereTennis(lk: lk, nuligaId: nuliga) },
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

    private var eigeneAbrechnung: Bool {
        let h = handeln
        return h.abrechnungsPerson == nil || h.abrechnungsPerson?.id == h.ich?.person?.id
    }

    private var mandatAktion: MandatAktion? { inhalt.map(KontoLogik.mandatAktion) }

    /// Das eigene Mandat hinzufuegen oder wechseln; geht es nicht, steht hier, warum.
    @ViewBuilder private var mandat: some View {
        if let inhalt, inhalt.mandat.fehler == nil, inhalt.vorschau.fehler == nil {
            if let knopf = mandatAktion?.knopf, let vorschau = inhalt.vorschau.wert ?? nil {
                MandatFormular(
                    titel: knopf, vorschau: vorschau, hinweise: KontoLogik.mandatHinweise(inhalt),
                    daten: daten, zu: zu, gespeichert: mitHaken
                )
            } else {
                FormBlatt(titel: titel, zu: zu) { FormMeldung(text: mandatAktion?.text ?? "") }
            }
        } else {
            FormBlatt(titel: titel, zu: zu) {
                if let f = inhalt?.mandat.fehler ?? inhalt?.vorschau.fehler {
                    FehlerZeile(text: f, erneut: Erneut(laeuft: false, aktion: erneut))
                } else {
                    ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
                }
            }
        }
    }

    /// Das eigene Mandat; hinzufuegen und wechseln geht ueber den Knopf unten (TCM-123).
    /// Fuer eine andere Person nur ihr Zahler (mein_beitrag.zahler), ohne Bankdaten (Teil 21, W10).
    @ViewBuilder private var bank: some View {
        switch KontoLogik.bankAnzeige(eigene: eigeneAbrechnung, mandat: inhalt?.mandat, beitrag: inhalt?.beitrag) {
        case let .fehler(f):
            FehlerZeile(text: f, erneut: Erneut(laeuft: false, aktion: erneut))
        case let .mandat(alles):
            bankMandat(alles)
        case let .satz(text):
            GrauFlaeche {
                Label(text, systemImage: "info.circle")
                    .foregroundStyle(Farbe.ink)
            }
            bankSatz
        }
    }

    @ViewBuilder private func bankMandat(_ alles: MeinMandat) -> some View {
        if let m = alles.mandat {
            // Wie im Entwurf: oben die Karte mit IBAN und der Marke ("Mandat aktiv", "Mandat widerrufen"), darunter die Angaben.
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Image(systemName: "building.columns").font(.system(size: 24)).foregroundStyle(Farbe.blueInk)
                    Spacer()
                    Pille(text: KontoLogik.mandatMarke(m), ton: m.stand == "aktiv" ? .gruen : .grau)
                }
                Text(KontoLogik.ibanMaskiert(alles))
                    .font(.system(size: 22, weight: .bold))
                    .tracking(1)
                    .monospacedDigit()
                    .foregroundStyle(Farbe.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let inhaber = m.inhaber, !inhaber.isEmpty {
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
                let zeilen = KontoLogik.mandatZeilen(alles).filter { $0.0 != "IBAN" }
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
            if let auch = KontoLogik.zahltFuerText(alles) {
                Text(auch).font(.footnote).foregroundStyle(Farbe.ink2).padding(.horizontal, 4)
            }
            if let text = Mandatregeln.laufendeEinzuegeText(alles, vorWechsel: false) { HinweisKasten(text: text) }
            bankSatz
        }
    }

    /// Warum es hier keinen Knopf gibt.
    @ViewBuilder private var bankSatz: some View {
        if let text = eigeneAbrechnung ? mandatAktion?.text : KontoLogik.mandatEigenes {
            Text(text).font(.footnote).foregroundStyle(Farbe.ink2).padding(.horizontal, 4)
        }
    }
}

/// Ein Satz, den man vor oder nach dem Wechsel des Mandats wissen muss.
private struct HinweisKasten: View {
    let text: String

    var body: some View {
        GrauFlaeche {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "info.circle").foregroundStyle(Farbe.blueInk).accessibilityHidden(true)
                Text(text).foregroundStyle(Farbe.ink).fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline)
        }
    }
}

/// Das eigene Mandat hinzufuegen oder wechseln, mit den Feldern des Onboardings (TCM-123).
private struct MandatFormular: View {
    let titel: String
    let vorschau: MandatVorschau
    let hinweise: [String]
    let daten: Kontodaten
    let zu: () -> Void
    let gespeichert: (String) -> Void

    @State private var kontoinhaber: String
    @State private var iban = ""
    @State private var bestaetigt = false
    @State private var fehler: String?
    @State private var laeuft = false

    init(titel: String, vorschau: MandatVorschau, hinweise: [String], daten: Kontodaten, zu: @escaping () -> Void, gespeichert: @escaping (String) -> Void) {
        self.titel = titel
        self.vorschau = vorschau
        self.hinweise = hinweise
        self.daten = daten
        self.zu = zu
        self.gespeichert = gespeichert
        _kontoinhaber = State(initialValue: vorschau.inhaber)
    }

    private func leer(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        FormBlatt(
            titel: titel, geaendert: !leer(iban) || bestaetigt, laeuft: laeuft,
            speichern: absenden, speichernLabel: titel,
            speichernGesperrt: leer(iban) || leer(kontoinhaber) || !bestaetigt, zu: zu
        ) {
            if let fehler { FormMeldung(text: fehler) }
            ForEach(hinweise, id: \.self) { HinweisKasten(text: $0) }
            MandatFelder(
                mandatstext: OnboardingLogik.mandatstext(vorschau) ?? "", volljaehrig: vorschau.volljaehrig,
                kontoinhaber: $kontoinhaber, iban: $iban, bestaetigt: $bestaetigt
            )
        }
        .onChange(of: iban) { fehler = nil }
    }

    private func absenden() {
        guard !laeuft else { return }
        laeuft = true
        Task {
            let r = await daten.erteileMandat(iban: iban, kontoinhaber: kontoinhaber, bestaetigt: bestaetigt)
            laeuft = false
            if r.ok { gespeichert(r.meldung) } else { fehler = r.meldung }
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
    let profil: MeinProfil?
    let zu: () -> Void
    let speichern: (String, String) async -> Ergebnis
    let gespeichert: (String) -> Void

    @State private var lk = ""
    @State private var nuliga = ""
    @State private var bereit = false
    @State private var meldung: Ergebnis?
    @State private var laeuft = false

    private var geaendert: Bool {
        guard bereit else { return false }
        let (l, n) = TennisLogik.entwurf(profil)
        return lk != l || nuliga != n
    }

    var body: some View {
        let gespeicherteLk = TennisLogik.entwurf(profil).lk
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
        }
        // Der Entwurf startet beim gespeicherten Stand.
        .onAppear {
            guard !bereit else { return }
            (lk, nuliga) = TennisLogik.entwurf(profil)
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
            let r = await speichern(lk, nuliga)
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
            ForEach(Array(m.optionen.enumerated()), id: \.element.wert) { i, o in
                if i > 0 { Rectangle().fill(Farbe.line).frame(height: 1) }
                wahlZeile(o.bezeichnung ?? o.wert, an: m.werte.first?.option == o.wert) {
                    guard o.wert != m.werte.first?.option else { return }
                    ausfuehren { await daten.setzeMerkmal(code: m.code, option: o.wert) }
                }
            }
        case .liste:
            ForEach(Array(m.optionen.enumerated()), id: \.element.wert) { i, o in
                let an = m.werte.contains { $0.option == o.wert }
                if i > 0 { Rectangle().fill(Farbe.line).frame(height: 1) }
                wahlZeile(o.bezeichnung ?? o.wert, an: an) {
                    ausfuehren {
                        an ? await daten.entferneMerkmal(code: m.code, option: o.wert)
                            : await daten.setzeMerkmal(code: m.code, option: o.wert)
                    }
                }
            }
        case .eingabe:
            HStack {
                TextField(
                    "", text: Binding(get: { texte[m.code] ?? m.werte.first?.text ?? "" }, set: { texte[m.code] = $0 }),
                    prompt: Text(m.name).foregroundStyle(Farbe.muted)
                )
                .keyboardType(m.art == "zahl" ? .decimalPad : .default)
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

// MARK: - Kuendigen und Konto loeschen

extension MeinProfil {
    /// Die Werte fuer die Formulare; aus nil wird der leere Text.
    var formWerte: [String: String] { felder.mapValues { $0 ?? "" } }
}

/**
 * Am Ende des Kontos, wie EndeFormular in KontoBlaetter.kt: Wer Mitglied ist,
 * kuendigt (immer zum 31.12.; solange der Vorstand nicht bestaetigt hat,
 * laesst sie sich zuruecknehmen). Wer kein Mitglied ist, loescht das Konto
 * und bestaetigt mit dem Nachnamen; was dagegen spricht, sagt
 * konto_loeschen_pruefen. Die Rueckfrage kommt als Action Sheet.
 */
private struct EndeFormular: View {
    let profil: MeinProfil?
    let daten: Kontodaten
    let zu: () -> Void
    let geaendert: () -> Void

    @State private var text = ""
    @State private var rueckfrage = false
    @State private var laeuft = false
    @State private var meldung: Ergebnis?
    @State private var verwerfen = false
    @State private var hindernisse: [String] = []

    private var mitglied: Bool { profil?.mitglied ?? true }
    private var stand: Kuendigung.Stand? { Kuendigung.stand(profil?.mitgliedschaft) }
    private var zuruecknehmen: Bool { mitglied && stand?.zuruecknehmbar == true }
    private var nurStand: Bool { mitglied && stand != nil && stand?.kuendbar == false && stand?.zuruecknehmbar == false }
    private var fertig: Bool { meldung?.ok == true }

    private var titel: String { mitglied ? Kuendigung.titel : KontoLoeschen.titel }
    private var erklaerung: [String] { mitglied ? Kuendigung.erklaerung : KontoLoeschen.erklaerung }
    private var aktion: String {
        if !mitglied { return KontoLoeschen.absenden }
        return zuruecknehmen ? Kuendigung.zuruecknehmen : Kuendigung.absenden
    }
    private var frage: String {
        if !mitglied { return KontoLoeschen.bestaetigungFrage }
        return zuruecknehmen ? Kuendigung.zuruecknehmenFrage : Kuendigung.bestaetigungFrage
    }
    private var bestaetigen: String {
        if !mitglied { return KontoLoeschen.bestaetigen }
        return zuruecknehmen ? Kuendigung.zuruecknehmenBestaetigen : Kuendigung.bestaetigen
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(mitglied ? "Kündigen" : "Löschen")
                                .font(.footnote.weight(.bold))
                                .tracking(0.6)
                                .textCase(.uppercase)
                                .foregroundStyle(Farbe.redInk)
                            Text(titel)
                                .font(.system(size: 28, weight: .heavy))
                                .tracking(-0.6)
                                .foregroundStyle(Farbe.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityAddTraits(.isHeader)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        RunderKnopf(symbol: "xmark", label: "Schließen", groesse: 36, farbe: Farbe.ink2) {
                            text.isEmpty || fertig ? zu() : (verwerfen = true)
                        }
                        .confirmationDialog("Änderungen verwerfen?", isPresented: $verwerfen, titleVisibility: .visible) {
                            Button("Verwerfen", role: .destructive, action: zu)
                            Button("Weiter bearbeiten", role: .cancel) {}
                        }
                    }
                    if let meldung {
                        FormMeldung(text: meldung.meldung, ok: meldung.ok)
                    }
                    if mitglied, let stand, stand.stand != .laeuft, !fertig {
                        Text(stand.text).font(.headline).foregroundStyle(Farbe.ink)
                    }
                    if let erster = erklaerung.first {
                        Text(erster).font(.body).foregroundStyle(Farbe.ink).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(Array(erklaerung.dropFirst()) + hindernisse, id: \.self) { satz in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "info.circle").foregroundStyle(Farbe.ink2).accessibilityHidden(true)
                            Text(satz).font(.subheadline).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    if !fertig && !zuruecknehmen && !nurStand {
                        let label = mitglied ? Kuendigung.grundLabel : KontoLoeschen.bestaetigungLabel
                        VStack(alignment: .leading, spacing: 8) {
                            Text(label).font(.headline).foregroundStyle(Farbe.ink)
                            TextField(
                                "", text: Binding(
                                    get: { text },
                                    set: { text = mitglied && $0.count > Kuendigung.grundMax ? String($0.prefix(Kuendigung.grundMax)) : $0 }
                                ),
                                prompt: Text(mitglied ? "Freiwillig" : "Nachname").foregroundStyle(Farbe.muted),
                                axis: mitglied ? .vertical : .horizontal
                            )
                            .lineLimit(mitglied ? 4...8 : 1...1)
                            .disabled(laeuft)
                            .accessibilityLabel(label)
                            .padding(14)
                            .frame(minHeight: mitglied ? 110 : 52, alignment: .topLeading)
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
            if !fertig && !nurStand && (mitglied || hindernisse.isEmpty) {
                VStack {
                    GrossKnopf(titel: aktion, stil: .rot, laeuft: laeuft) { rueckfrage = true }
                        .confirmationDialog(frage, isPresented: $rueckfrage, titleVisibility: .visible) {
                            Button(bestaetigen, role: .destructive, action: senden)
                            Button(Kuendigung.abbrechen, role: .cancel) {}
                        }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .overlay(alignment: .top) { Rectangle().fill(Farbe.line).frame(height: 1) }
            }
        }
        .background(Farbe.bg.ignoresSafeArea())
        .interactiveDismissDisabled(!text.isEmpty && !fertig)
        .sensoryFeedback(trigger: meldung) { _, neu in
            guard let neu else { return nil }
            return neu.ok ? .success : .error
        }
        .task {
            guard !mitglied else { return }
            hindernisse = (try? await daten.loeschHindernisse()) ?? []
        }
    }

    private func senden() {
        guard !laeuft else { return }
        laeuft = true
        Task {
            let r: Ergebnis
            if !mitglied {
                r = await daten.kontoLoeschen(bestaetigung: text, nachname: profil?.nachname ?? "")
            } else if zuruecknehmen {
                r = await daten.kuendigungZuruecknehmen()
            } else {
                r = await daten.kuendigen(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text)
            }
            laeuft = false
            meldung = r
            if r.ok { geaendert() }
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
