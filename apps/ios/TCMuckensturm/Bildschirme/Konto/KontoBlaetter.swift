/**
 * Die Blaetter des Kontos
 *
 * Meine Daten und Notfallkontakt (person_aendern), Tennis (LK und
 * nuLiga-ID, TennisLogik), Einwilligungen (meine_merkmale),
 * Bankverbindung & Mandat (mein_mandat), das Mandat hinzufuegen oder
 * wechseln (mandat_erteilen, TCM-123), Passwort aendern und am Ende
 * Kuendigen (Mitglied) bzw. Konto loeschen (ohne Mitgliedschaft), wie
 * KontoBlaetter.kt der Android-App.
 *
 * Gestaltet nach dem Entwurf "hell und luftig": eigene Seiten mit rundem
 * Zurueck oben, Felder mit dem Etikett oben, unten gross "Speichern". Ein
 * Fehler mit Feld steht unter dem Feld, sonst am Knopf. Klappt es, wird der
 * Knopf zum Haken, dann schliesst die Seite. Wer etwas geaendert hat, wird
 * vor dem Verwerfen gefragt.
 */

import SwiftUI

struct KontoBlattInhalt: View {
    @Environment(Sitzung.self) private var sitzung
    let art: KontoBlatt
    let inhalt: KontoInhalt?
    /// Wie viele Aenderungen aus diesen Formularen unterwegs oder noch nicht nachgeladen sind. So lange wartet ein neu
    /// geoeffnetes: Aus dem alten Stand schriebe es Altes zurueck oder boete dieselbe Aktion noch einmal an.
    /// Als Wert neben `inhalt`: Ein Binding waere einen Durchlauf eher da als der neue Stand.
    var ausstehend = 0
    var zaehle: (Int) -> Void = { _ in }
    /// Von der Bankseite zum Formular des Mandats; nil, wo es das nicht gibt.
    var zuMandat: (() -> Void)?
    let erneut: Erneut
    let zu: () -> Void
    /// Gespeichert, der Haken stand da oder wurde verpasst: Blatt zu, der Text gehoert der Seite dahinter.
    let gespeichert: (String, Haken) -> Void
    /// Nicht geklappt, und das Blatt war da schon zu.
    let gescheitert: (String) -> Void
    /// Etwas hat sich geaendert: neu laden. Kommt zurueck, sobald der neue Stand da ist.
    let geaendert: () async -> Void

    @State private var vorgang = Vorgang()
    /// Was beim Absenden dastand. Das Nachladen soll unter dem Haken weder Inhalt noch Knopf austauschen.
    @State private var fest: KontoInhalt?
    /// Der letzte Stand ohne Ladefehler; nil, solange noch keiner zu sehen war. Scheitert das Nachladen, bleibt ein
    /// offenes Formular damit stehen, sonst waere die Eingabe weg.
    @State private var letzter: KontoInhalt?
    @State private var merkmale = OffeneMerkmale()

    private var stand: KontoInhalt? { fest ?? (ladefehler == nil ? inhalt : letzter) }
    /// Dieses Formular aendert, was geladen ist.
    private var brauchtStand: Bool { art != .bank && art != .passwort }
    private var ladefehler: String? {
        switch art {
        case .bank, .passwort: nil
        case .mandat: inhalt?.mandat.fehler ?? inhalt?.vorschau.fehler
        case .einwilligungen: inhalt?.merkmale.fehler
        case .daten, .notfall, .tennis, .loeschen: inhalt?.profil.fehler
        }
    }
    /// Noch nichts da, was sich aendern liesse.
    private var ohneStand: Bool { brauchtStand && letzter == nil && (inhalt == nil || ausstehend > 0 || ladefehler != nil) }
    private var daten: Kontodaten { Kontodaten(sitzung.rpc) }

    var body: some View {
        Group {
            switch art {
            case _ where ohneStand:
                FormBlatt(titel: titel, art: art == .loeschen ? .blatt : .seite, zu: zu) {
                    if ausstehend == 0, let ladefehler {
                        FehlerZeile(text: ladefehler, erneut: erneut)
                    } else {
                        ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
                    }
                }
            case .daten, .notfall: formular
            case .tennis: tennis
            case .einwilligungen:
                FormBlatt(titel: titel, zu: zu) { einwilligungen }
                    // Hinter einem anderen Tab ist die Seite noch offen: Dort steht der Grund am Feld.
                    .beimSeitenwechsel { geht, andererTab in merkmale.verlassen = geht && !andererTab }
            case .bank:
                let knopf = stand?.mandat.fehler == nil ? mandatAktion?.knopf : nil
                FormBlatt(titel: titel, grosserTitel: true, speichern: knopf == nil ? nil : zuMandat, speichernLabel: knopf ?? "", zu: zu) { bank }
            case .mandat: mandat
            case .passwort: PasswortAendern(vorgang: vorgang, zu: zu) { sende(ohneAntwort: PasswortTexte.setzenOhneAntwort, $0) }
            case .loeschen: EndeFormular(profil: stand?.profil.wert ?? nil, daten: daten, vorgang: vorgang, zu: zu, senden: beende)
            }
        }
        .presentationDragIndicator(.visible)
        .onChange(of: ausstehend > 0 ? nil : inhalt, initial: true) { _, neu in
            if let neu, ladefehler == nil { letzter = neu }
        }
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
        // Ohne Profil ist offen, was hier zu beenden oder zurueckzunehmen waere.
        case .loeschen: ladefehler == nil ? KontoLogik.endeTitel(stand?.profil.wert ?? nil) : "Konto"
        }
    }

    // MARK: - Absenden

    /// `ohneAntwort`: was dann zuerst zu pruefen ist; nil, wo ein zweiter Versuch nichts verdoppelt.
    private func sende(
        ohneAntwort: String? = nil, fertig: ((String, Haken) -> Void)? = nil, _ tun: @escaping () async -> Ergebnis
    ) {
        guard let lauf = vorgang.starte() else { return }
        let vorher = fest
        fest = stand
        if brauchtStand { zaehle(1) }
        Task {
            defer { if brauchtStand { zaehle(-1) } }
            let r = await tun()
            if r.ok {
                vorgang.gelungen(lauf) { (fertig ?? gespeichert)(r.meldung, $0) }
                return await geaendert()
            }
            let zuerst = r.ohneAntwort ? ohneAntwort : nil
            // Der Grund schickt ins Konto: Dann steht dort schon, was vielleicht doch angekommen ist. Vom Passwort steht dort nichts.
            if zuerst != nil, art != .passwort { await geaendert() }
            let text = zuerst ?? r.meldung
            let gezeigt = vorgang.gescheitert(lauf, Fehlschlag(
                text: text, feld: r.feld, wiederholbar: r.ohneAntwort && zuerst == nil, ohneAntwort: r.ohneAntwort
            ), dahinter: true)
            // Was nur ein Feld betraf, ist mit der Seite erledigt.
            if !gezeigt, r.feld == nil {
                ErgebnisHaptik.senden(.error)
                gescheitert(text)
            }
            // Ohne Antwort bleibt der Stand hier, sonst hiesse der zweite Versuch "Nichts geändert.".
            if !r.ohneAntwort { fest = vorher } else if zuerst == nil { await geaendert() }
        }
    }

    /// Kuendigen, zuruecknehmen, loeschen: Nach dem Haken weicht der Knopf der Meldung im Blatt.
    private func beende(ohneAntwort: String, zeige: @escaping (String) -> Void, _ tun: @escaping () async -> Ergebnis) {
        sende(ohneAntwort: ohneAntwort, fertig: { text, haken in
            // Schon zu: Dann steht sie dahinter, auch wenn der Haken zu sehen war. Sie sagt mehr als er.
            guard haken.schliesst else { return gespeichert(text, Haken(gesehen: false, schliesst: false)) }
            // `fest` bleibt: Nach dem Loeschen gibt es kein Profil mehr, das Blatt hielte die Person sonst fuer ein Mitglied.
            zeige(text)
            vorgang.vergiss()
        }, tun)
    }

    // MARK: - Meine Daten und Notfallkontakt

    @ViewBuilder private var formular: some View {
        if let p = stand?.profil.wert ?? nil {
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
                    vorgang: vorgang,
                    zu: zu,
                    speichern: { neu in sende { await daten.speichereProfil(neu: neu.mapValues { Optional($0) }, alt: p.felder) } }
                )
            } else {
                Stammdatenformular(
                    titel: titel,
                    erklaerung: nil,
                    kopf: .einleitung(symbol: "phone", text: "Wen sollen wir anrufen, wenn auf der Anlage etwas passiert?"),
                    reihen: [
                        [.init(name: "notfall_name", label: "Name", inhalt: .name, gross: .words)],
                        [.init(name: "notfall_telefon", label: "Telefon", inhalt: .telephoneNumber, tastatur: .phonePad)],
                        [.init(name: "notfall_beziehung", label: "Verhältnis", hinweis: "z. B. Mutter, Partner")],
                    ],
                    gesperrt: [],
                    werte: p.formWerte,
                    vorgang: vorgang,
                    zu: zu,
                    speichern: { neu in sende { await daten.speichereProfil(neu: neu.mapValues { Optional($0) }, alt: p.felder) } }
                )
            }
        }
    }

    // MARK: - Tennis

    private var tennis: some View {
        TennisFormular(
            profil: stand?.profil.wert ?? nil,
            vorgang: vorgang,
            zu: zu,
            speichern: { lk, nuliga in sende { await daten.speichereTennis(lk: lk, nuligaId: nuliga) } }
        )
    }

    // MARK: - Einwilligungen

    @ViewBuilder private var einwilligungen: some View {
        if let f = inhalt?.merkmale.fehler {
            FehlerZeile(text: f, erneut: erneut)
        } else {
            Einwilligungen(
                merkmale: KontoLogik.merkmale(inhalt?.merkmale.wert ?? []), daten: daten, offen: merkmale, zaehle: zaehle,
                gescheitert: gescheitert, geaendert: geaendert
            )
        }
    }

    // MARK: - Bankverbindung & Mandat

    private var mandatAktion: MandatAktion? { stand.map(KontoLogik.mandatAktion) }

    /// Das eigene Mandat hinzufuegen oder wechseln; geht es nicht, steht hier, warum.
    @ViewBuilder private var mandat: some View {
        if let stand, let knopf = mandatAktion?.knopf, let vorschau = stand.vorschau.wert ?? nil {
            MandatFormular(
                titel: knopf, vorschau: vorschau, hinweise: KontoLogik.mandatHinweise(stand),
                daten: daten, vorgang: vorgang, zu: zu
            ) { sende(ohneAntwort: KontoLogik.mandatOhneAntwort, $0) }
        } else {
            FormBlatt(titel: titel, zu: zu) { FormMeldung(text: mandatAktion?.text ?? "") }
        }
    }

    /// Das eigene Mandat; hinzufuegen und wechseln geht ueber den Knopf unten (TCM-123).
    @ViewBuilder private var bank: some View {
        switch KontoLogik.bankAnzeige(mandat: stand?.mandat) {
        case let .fehler(f):
            FehlerZeile(text: f, erneut: erneut)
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
            if let text = Mandatregeln.laufendeEinzuegeText(alles, vorWechsel: false) { HinweisKasten(text: text) }
            bankSatz
        }
    }

    /// Warum es hier keinen Knopf gibt.
    @ViewBuilder private var bankSatz: some View {
        if let text = mandatAktion?.text {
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
    let vorgang: Vorgang
    let zu: () -> Void
    let senden: (@escaping () async -> Ergebnis) -> Void

    /// Pflicht fuer jede Person und leer, ohne Vorschlag; ohne Namen bleibt der Knopf gesperrt.
    @State private var kontoinhaber = ""
    @State private var iban = ""
    @State private var bestaetigt = false

    private func leer(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        FormBlatt(
            titel: titel, geaendert: !leer(iban) || !leer(kontoinhaber) || bestaetigt, vorgang: vorgang,
            speichern: absenden, speichernLabel: titel,
            speichernGesperrt: leer(iban) || leer(kontoinhaber) || !bestaetigt, zu: zu
        ) {
            ForEach(hinweise, id: \.self) { HinweisKasten(text: $0) }
            MandatFelder(
                mandatstext: OnboardingLogik.mandatstext(vorschau) ?? "",
                kontoinhaber: $kontoinhaber, iban: $iban, bestaetigt: $bestaetigt, ibanFehler: vorgang.feldfehler("iban")
            )
        }
        .onChange(of: iban) { vorgang.eingabeGeaendert("iban") }
        .onChange(of: kontoinhaber) { vorgang.eingabeGeaendert("kontoinhaber") }
        .onChange(of: bestaetigt) { vorgang.eingabeGeaendert("bestaetigt") }
    }

    private func absenden() {
        let (iban, inhaber, ja) = (iban, kontoinhaber, bestaetigt)
        senden {
            var r = await daten.erteileMandat(iban: iban, kontoinhaber: inhaber, bestaetigt: ja)
            // Ohne `feld` aus der Datenschicht: Das Onboarding zeigt denselben Fehler anders.
            if !r.ok, !Iban.istGueltig(iban) { r.feld = "iban" }
            return r
        }
    }
}

// MARK: - Geruest der Formulare

/**
 * Seite eines Formulars wie im Entwurf: oben rund Zurueck (als Blatt: ✕) und
 * mittig der Titel, darunter der Inhalt, unten fest der grosse Knopf
 * ("Speichern"). Mit Aenderungen fragt Zurueck erst nach. Mit `vorgang` laedt
 * der Knopf mit Balken und zeigt Fehler und Haken selbst.
 */
struct FormBlatt<Inhalt: View>: View {
    enum Art { case seite, blatt }
    let titel: String
    var art: Art = .seite
    /// Grosser Titel ueber dem Inhalt (Bankverbindung), sonst steht der Titel klein im Kopf.
    var grosserTitel = false
    var geaendert = false
    var laeuft = false
    var vorgang: Vorgang?
    /// nil: nichts zu speichern, kein Knopf unten.
    var speichern: (() -> Void)?
    var speichernLabel = "Speichern"
    var speichernGesperrt = false
    var fussHinweis: String?
    let zu: () -> Void
    @ViewBuilder var inhalt: Inhalt

    @State private var verwerfen = false

    /// Ungesichert: Schliessen fragt erst nach.
    private var offen: Bool { geaendert && vorgang?.bestaetigt != true }

    var body: some View {
        let seite = VStack(spacing: 0) {
            ZurueckKopf(
                titel: grosserTitel ? "" : titel,
                symbol: art == .blatt ? "xmark" : "chevron.left",
                label: art == .blatt ? "Schließen" : "Zurück",
                aktion: { offen ? (verwerfen = true) : schliesse() }
            )
            .verwerfenFragen($verwerfen, vorgang: vorgang, verwerfen: schliesse)
            Group {
                if let vorgang {
                    VorgangSeite(vorgang: vorgang, fuss: speichern.map {
                        GrossKnopf(titel: speichernLabel, gesperrt: speichernGesperrt, vorgang: vorgang, aktion: $0)
                    }) { spalte.eingabenStehen(vorgang.gesperrt) }
                } else {
                    ScrollView { spalte }
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Farbe.bg.ignoresSafeArea())
        .tint(Farbe.blue)
        .toolbar(.hidden, for: .navigationBar)
        .navigationTitle(titel)
        .modifier(FussKnopf(
            titel: speichernLabel, laeuft: laeuft, gesperrt: speichernGesperrt, hinweis: fussHinweis,
            aktion: speichern, amInhalt: vorgang != nil
        ))

        if art == .blatt {
            NavigationStack { seite.zurueckWischen() }
                .interactiveDismissDisabled(offen || laeuft || vorgang?.laeuft == true)
        } else {
            seite.navigationBarBackButtonHidden(true)
                // Mit Aenderungen fragt erst "Änderungen verwerfen?"; Wischen ginge daran vorbei.
                .zurueckWischenSperren(offen)
        }
    }

    private func schliesse() {
        zu()
        vorgang?.verlassen()
    }

    private var spalte: some View {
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
}

extension View {
    /// "Änderungen verwerfen?" an der Stelle, die schliesst. Ist inzwischen gespeichert, gibt es nichts mehr zu fragen.
    func verwerfenFragen(_ offen: Binding<Bool>, vorgang: Vorgang?, verwerfen: @escaping () -> Void) -> some View {
        confirmationDialog("Änderungen verwerfen?", isPresented: offen, titleVisibility: .visible) {
            Button("Verwerfen", role: .destructive, action: verwerfen)
            Button("Weiter bearbeiten", role: .cancel) {}
        }
        .onChange(of: vorgang?.bestaetigt) { if vorgang?.bestaetigt == true { offen.wrappedValue = false } }
    }
}

/// Unten fest der grosse Knopf, wenn es etwas zu tun gibt.
private struct FussKnopf: ViewModifier {
    let titel: String
    let laeuft: Bool
    let gesperrt: Bool
    let hinweis: String?
    let aktion: (() -> Void)?
    /// Den Knopf hat schon die `VorgangSeite`.
    let amInhalt: Bool

    func body(content: Content) -> some View {
        if amInhalt {
            content
        } else if let aktion {
            content.fussLeiste {
                GrossKnopf(titel: titel, laeuft: laeuft, gesperrt: gesperrt, aktion: aktion)
                if let hinweis { Text(hinweis).font(.footnote).foregroundStyle(Farbe.ink2) }
            }
        } else {
            content.platzUnterFeld()
        }
    }
}

/// Ein Formularfeld wie im Entwurf: weiss mit Rand, der Name darin, darunter Hinweis und Fehler.
struct FormFeld: View {
    let label: String
    @Binding var text: String
    var fehler: String?
    var inhaltsTyp: UITextContentType?
    var tastatur: UIKeyboardType = .default
    var gross: TextInputAutocapitalization = .sentences
    var geheim = false
    /// Was VoiceOver und UI-Tests als Namen des Felds hoeren, wenn es vom Etikett abweicht.
    var bedienName: String?
    /// Ein Satz direkt unter dem Feld.
    var hinweis: String?
    /// Autokorrektur aus, auch ohne inhaltsTyp.
    var ohneAutokorrektur = false

    var body: some View {
        RahmenFeld(
            label: label, text: $text, geheim: geheim, fehler: fehler,
            inhaltsTyp: inhaltsTyp, tastatur: tastatur, gross: gross, bedienName: bedienName, hinweis: hinweis,
            ohneAutokorrektur: ohneAutokorrektur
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
            .onAppear { FehlerAnsage.senden(text) }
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
private struct SchalterKarte: View {
    let titel: String
    var text: String?
    @Binding var an: Bool
    var gesperrt = false
    var fehler: String?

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
            if let fehler { GrundZeile(text: fehler) }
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
        var hinweis: String?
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
    @Environment(\.dynamicTypeSize) private var schrift
    let reihen: [[Feld]]
    /// Was der Vorstand aendert: grau mit Schloss.
    let gesperrt: [(String, String)]
    let werte: [String: String]
    let vorgang: Vorgang
    let zu: () -> Void
    let speichern: ([String: String]) -> Void

    /// Nur, was vom gespeicherten Stand abweicht: Laedt der neu, waehrend das Formular offen ist, ziehen die anderen Felder mit.
    @State private var entwurf: [String: String] = [:]
    @FocusState private var aktivesFeld: String?

    private var geaendert: Bool { entwurf.contains { $0.value != werte[$0.key] ?? "" } }
    private var alle: [String: String] { werte.merging(entwurf) { _, neu in neu } }
    /// Nur, was hier zu sehen ist: Ein Fehler an einem anderen Feld gehoert an den Knopf.
    private var eingabe: [String: String] {
        let felder = Set(reihen.joined().map(\.name))
        return alle.filter { felder.contains($0.key) }
    }

    var body: some View {
        FormBlatt(titel: titel, geaendert: geaendert, vorgang: vorgang, speichern: { speichern(eingabe) }, zu: zu) {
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
            ForEach(Array(reihen.enumerated()), id: \.offset) { _, reihe in
                FeldReihe {
                    ForEach(reihe, id: \.name) { f in
                        feld(f).frame(width: schrift.isAccessibilitySize ? nil : f.breite)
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
        .aktivesFeldZeigen(aktivesFeld)
    }

    private func feld(_ f: Feld) -> some View {
        FormFeld(
            label: f.label,
            text: Binding(
                get: { alle[f.name] ?? "" },
                set: {
                    let fehlte = Profil.notfallPaar(alle)?.feld
                    entwurf[f.name] = $0 == werte[f.name] ?? "" ? nil : $0
                    // "Beides oder keins" haengt an zwei Feldern: Behoben ist es erst, wenn sie zueinander passen.
                    if let fehlte, Profil.notfallPaar(alle) == nil {
                        [fehlte, f.name].forEach(vorgang.eingabeGeaendert)
                    } else if fehlte != f.name {
                        vorgang.eingabeGeaendert(f.name)
                    }
                }
            ),
            fehler: vorgang.feldfehler(f.name),
            inhaltsTyp: f.inhalt,
            tastatur: f.tastatur,
            gross: f.gross,
            hinweis: f.hinweis
        )
        .focused($aktivesFeld, equals: f.name)
        .id(f.name)
    }
}

// MARK: - Tennis

/// Dieselben Felder wie der Onboarding-Schritt (SchrittTennis); der Fehler steht am Feld.
private struct TennisFormular: View {
    let profil: MeinProfil?
    let vorgang: Vorgang
    let zu: () -> Void
    let speichern: (String, String) -> Void

    /// Nur, was vom gespeicherten Stand abweicht, wie bei den Stammdaten.
    @State private var neueLk: String?
    @State private var neueNuliga: String?

    var body: some View {
        let bisher = TennisLogik.entwurf(profil)
        let (lk, nuliga) = (neueLk ?? bisher.lk, neueNuliga ?? bisher.nuliga)
        FormBlatt(
            titel: TennisLogik.titel, geaendert: (lk, nuliga) != bisher, vorgang: vorgang,
            speichern: { speichern(lk, nuliga) }, zu: zu
        ) {
            // Der gespeicherte Stand gross auf der blauen Karte, wie im Entwurf.
            if !bisher.lk.isEmpty {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Aktuell").font(.subheadline.weight(.semibold))
                        Text("Leistungsklasse").font(.subheadline)
                    }
                    .opacity(0.9)
                    Spacer()
                    Text(bisher.lk.uppercased().hasPrefix("LK") ? bisher.lk : "LK \(bisher.lk)")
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
                label: LkEingabe.beschriftung,
                text: Binding(get: { lk }, set: { neueLk = $0 == bisher.lk ? nil : $0; vorgang.eingabeGeaendert(TennisLogik.feldLk) }),
                fehler: vorgang.feldfehler(TennisLogik.feldLk),
                tastatur: .numbersAndPunctuation,
                gross: .characters,
                hinweis: TennisLogik.lkBeispiel
            )
            .id(TennisLogik.feldLk)
            FormFeld(
                label: TennisLogik.nuligaLabel,
                text: Binding(get: { nuliga }, set: { neueNuliga = $0 == bisher.nuliga ? nil : $0; vorgang.eingabeGeaendert(TennisLogik.feldNuliga) }),
                fehler: vorgang.feldfehler(TennisLogik.feldNuliga),
                gross: .never,
                hinweis: "Freiwillig"
            )
            .id(TennisLogik.feldNuliga)
            Text("\(TennisLogik.lkWarum) \(LkEingabe.hinweis)").font(.footnote).foregroundStyle(Farbe.ink2).padding(.horizontal, 4)
        }
    }
}

// MARK: - Einwilligungen

/// Was in den Einwilligungen offen ist. Gehoert dem Blatt, damit es einen Ladefehler uebersteht, der die Karten ersetzt.
@MainActor @Observable
private final class OffeneMerkmale {
    /// Freitexte, noch nicht gesichert.
    var texte: [String: String] = [:]
    /// Der Grund je Merkmal. Gelingt ein anderes, bleibt er stehen.
    var fehler: [String: String] = [:]
    /// Das Merkmal, das gerade unterwegs ist. So lange ist alles gesperrt.
    var laeuft: String?
    @ObservationIgnored var verlassen = false
}

/**
 * Nur Merkmale, die das Mitglied selbst setzen darf. Ob es sie aendern darf,
 * entscheidet die Datenbank - darf_ich kommt fertig aus der RPC. Jede
 * Aenderung gilt sofort, wie ein Schalter in Einstellungen.
 */
private struct Einwilligungen: View {
    let merkmale: [Merkmal]
    let daten: Kontodaten
    let offen: OffeneMerkmale
    let zaehle: (Int) -> Void
    /// Nicht geklappt, und die Seite war da schon zu.
    let gescheitert: (String) -> Void
    let geaendert: () async -> Void

    var body: some View {
        // Wie im Entwurf: jede Einwilligung als eigene Karte.
        ForEach(merkmale) { m in
            if m.darstellung == .jaNein {
                SchalterKarte(
                    titel: m.name,
                    text: [m.beschreibung, m.gesetzt ? m.werte.first?.seit.map { "Erteilt am \(KontoLogik.tagDatum($0))." } : nil]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " "),
                    an: Binding(get: { m.gesetzt }, set: { ja in
                        guard ja != m.gesetzt else { return }
                        ausfuehren(m) { ja ? await daten.setzeMerkmal(code: m.code, option: "true") : await daten.entferneMerkmal(code: m.code) }
                    }),
                    gesperrt: offen.laeuft != nil,
                    fehler: offen.fehler[m.code]
                )
            } else {
                Karte(innen: 16) {
                    // Bei einer Texteingabe stehen Name und Beschreibung schon am Feld.
                    if m.darstellung != .eingabe {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(m.name).font(.body.weight(.semibold)).foregroundStyle(Farbe.ink)
                            if !m.beschreibung.isEmpty {
                                Text(m.beschreibung).font(.subheadline).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.bottom, 6)
                    }
                    bedienung(m)
                    if m.darstellung != .eingabe, let f = offen.fehler[m.code] { GrundZeile(text: f) }
                }
            }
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
                    ausfuehren(m) { await daten.setzeMerkmal(code: m.code, option: o.wert) }
                }
            }
        case .liste:
            ForEach(Array(m.optionen.enumerated()), id: \.element.wert) { i, o in
                let an = m.werte.contains { $0.option == o.wert }
                if i > 0 { Rectangle().fill(Farbe.line).frame(height: 1) }
                wahlZeile(o.bezeichnung ?? o.wert, an: an) {
                    ausfuehren(m) {
                        an ? await daten.entferneMerkmal(code: m.code, option: o.wert)
                            : await daten.setzeMerkmal(code: m.code, option: o.wert)
                    }
                }
            }
        case .eingabe:
            let gespeichert = m.werte.first?.text ?? ""
            let text = offen.texte[m.code] ?? gespeichert
            VStack(alignment: .trailing, spacing: 8) {
                RahmenFeld(
                    label: m.name,
                    text: Binding(get: { text }, set: {
                        // Zurueckgestellt ist kein Entwurf mehr, ausser hier ist gerade etwas anderes unterwegs.
                        offen.texte[m.code] = $0 == gespeichert && offen.laeuft != m.code ? nil : $0
                        offen.fehler[m.code] = nil
                    }),
                    fehler: offen.fehler[m.code],
                    tastatur: m.art == "zahl" ? .decimalPad : .default,
                    hinweis: m.beschreibung.isEmpty ? nil : m.beschreibung
                )
                // Steht immer da, sonst rueckte beim ersten Buchstaben alles darunter weg.
                Button { ausfuehren(m) { await daten.setzeMerkmal(code: m.code, text: text) } } label: { KnopfText("Sichern") }
                    .buttonStyle(.eintauchend(auf: nil, klein: true, haptik: false, gesperrtBlass: false))
                    .font(.body.weight(.semibold))
                    .frame(minHeight: 44)
                    // Die Datenbank speichert ohne Leerzeichen am Rand.
                    .disabled(offen.laeuft != nil || Profil.trim(text) == gespeichert)
            }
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
        .disabled(offen.laeuft != nil)
        .accessibilityAddTraits(an ? .isSelected : [])
    }

    private func ausfuehren(_ m: Merkmal, _ tun: @escaping () async -> Ergebnis) {
        guard offen.laeuft == nil else { return }
        offen.laeuft = m.code
        zaehle(1)
        let entwurf = offen.texte[m.code]
        Task {
            defer {
                offen.laeuft = nil
                zaehle(-1)
            }
            let r = await tun()
            // Der Grund schickt hierher: Dann steht hier schon, was vielleicht doch angekommen ist.
            if r.ohneAntwort { await geaendert() }
            let ohneAntwort = entwurf == nil || offen.verlassen ? KontoLogik.einwilligungOhneAntwort : KontoLogik.freitextOhneAntwort
            let text = r.ohneAntwort ? ohneAntwort : r.meldung
            // Die Absage gilt einem Text, der nicht mehr dasteht.
            if !r.ok, !r.ohneAntwort, !offen.verlassen, offen.texte[m.code] != entwurf { return }
            offen.fehler[m.code] = r.ok ? nil : text
            ErgebnisHaptik.senden(r.ok ? .success : .error)
            // Die Leiste dahinter liest sich selbst vor.
            if offen.verlassen, !r.ok { gescheitert(text) } else { FehlerAnsage.senden(text) }
            if r.ok {
                await geaendert()
                // Erst jetzt steht der neue Wert da. Andere Entwuerfe und was seither getippt wurde, bleiben.
                if offen.texte[m.code] == entwurf { offen.texte[m.code] = nil }
            }
        }
    }
}

/// Grund eines Fehlers in einer Karte oder Zeile, unten ueber die ganze Breite.
private struct GrundZeile: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.circle")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Farbe.redInk)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
    }
}

// MARK: - Passwort aendern

/// Neues Passwort fuer das angemeldete Konto, ohne Link aus der E-Mail.
private struct PasswortAendern: View {
    @Environment(Sitzung.self) private var sitzung
    let vorgang: Vorgang
    let zu: () -> Void
    let senden: (@escaping () async -> Ergebnis) -> Void

    @State private var passwort = ""
    @State private var wiederholung = ""

    var body: some View {
        FormBlatt(
            titel: "Passwort ändern", geaendert: !passwort.isEmpty || !wiederholung.isEmpty, vorgang: vorgang,
            speichern: speichern, speichernGesperrt: passwort.isEmpty || wiederholung.isEmpty, zu: zu
        ) {
            if let email = sitzung.client.auth.currentUser?.email {
                FormEinleitung(symbol: "lock", text: "Für \(email)")
            }
            FormFeld(
                label: "Neues Passwort", text: $passwort, fehler: vorgang.feldfehler("passwort"),
                inhaltsTyp: .newPassword, gross: .never, geheim: true
            )
            .id("passwort")
            FormFeld(
                label: "Passwort wiederholen", text: $wiederholung, fehler: vorgang.feldfehler("wiederholung"),
                inhaltsTyp: .newPassword, gross: .never, geheim: true
            )
            .id("wiederholung")
            .onSubmit(speichern)
            Text(PasswortTexte.setzenUnterzeile).font(.footnote).foregroundStyle(Farbe.ink2).padding(.horizontal, 4)
        }
        .onChange(of: passwort) { vorgang.eingabeGeaendert() }
        // "Zu kurz" haengt nicht an der Wiederholung.
        .onChange(of: wiederholung) { vorgang.eingabeGeaendert("wiederholung") }
    }

    private func speichern() {
        let (neu, noch, sitzung) = (passwort, wiederholung, sitzung)
        senden {
            if let fehler = PasswortRegeln.pruefen(passwort: neu, wiederholung: noch) {
                return .fehler(fehler, feld: fehler == PasswortTexte.zuKurz ? "passwort" : "wiederholung")
            }
            guard let absage = await sitzung.passwortSpeichern(neu, imKonto: true) else { return .erfolg("Passwort gespeichert.") }
            return Ergebnis(ok: false, meldung: absage.text, ohneAntwort: absage.ohneAntwort)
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
    let vorgang: Vorgang
    let zu: () -> Void
    /// Was ohne Antwort zu pruefen ist, wohin die Meldung nach dem Haken kommt, und die Aktion.
    let senden: (String, @escaping (String) -> Void, @escaping () async -> Ergebnis) -> Void

    @State private var text = ""
    @State private var rueckfrage = false
    /// Nach dem Haken steht sie statt des Knopfs im Blatt.
    @State private var meldung: String?
    @State private var verwerfen = false
    @State private var hindernisse: [String] = []

    private var mitglied: Bool { profil?.mitglied ?? true }
    private var stand: Kuendigung.Stand? { Kuendigung.stand(profil?.mitgliedschaft) }
    private var zuruecknehmen: Bool { mitglied && stand?.zuruecknehmbar == true }
    private var nurStand: Bool { mitglied && stand != nil && stand?.kuendbar == false && stand?.zuruecknehmbar == false }
    private var fertig: Bool { meldung != nil }
    /// Ungesichert: Schliessen fragt erst nach.
    private var offen: Bool { !text.isEmpty && !fertig && !vorgang.bestaetigt }
    private var feld: String { mitglied ? "grund" : "bestaetigung" }

    private var titel: String { KontoLogik.endeTitel(profil) }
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
    private var ohneAntwort: String {
        if !mitglied { return KontoLogik.loeschenOhneAntwort }
        return zuruecknehmen ? KontoLogik.zuruecknehmenOhneAntwort : KontoLogik.kuendigenOhneAntwort
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(mitglied ? "Mitgliedschaft" : "Löschen")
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
                    offen ? (verwerfen = true) : schliesse()
                }
                // Solange gesendet wird, nicht: Es saehe aus, als sei damit alles abgebrochen.
                .disabled(vorgang.laeuft)
                .verwerfenFragen($verwerfen, vorgang: vorgang, verwerfen: schliesse)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 12)
            VorgangSeite(vorgang: vorgang, fuss: !fertig && !nurStand && (mitglied || hindernisse.isEmpty) ? knopf : nil) {
                VStack(alignment: .leading, spacing: 16) {
                    if let meldung { FormMeldung(text: meldung, ok: true) }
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
                    if !fertig && !zuruecknehmen && !nurStand && hindernisse.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            if !mitglied { Text(KontoLoeschen.bestaetigungLabel).font(.headline).foregroundStyle(Farbe.ink) }
                            RahmenFeld(
                                label: mitglied ? Kuendigung.grundLabel : "Nachname",
                                text: Binding(
                                    get: { text },
                                    set: { text = mitglied ? $0.gekuerzt(auf: Kuendigung.grundMax) : $0 }
                                ),
                                stil: .grau, fehler: vorgang.feldfehler(feld), zeilen: mitglied ? 4...8 : nil
                            )
                            .onChange(of: text) { vorgang.eingabeGeaendert() }
                            .id(feld)
                        }
                        .padding(.top, 4)
                        .eingabenStehen(vorgang.gesperrt)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
            // Bei grosser Schrift ist man fuer den Knopf nach unten gerollt. Die Meldung steht oben, also dort beginnen.
            .id(fertig)
        }
        .background(Farbe.bg.ignoresSafeArea())
        .interactiveDismissDisabled(offen || vorgang.laeuft)
        .task {
            guard !mitglied else { return }
            hindernisse = (try? await daten.loeschHindernisse()) ?? []
        }
    }

    private var knopf: some View {
        GrossKnopf(titel: aktion, stil: .rot, vorgang: vorgang) {
            if !mitglied, let f = KontoLoeschen.pruefen(text, nachname: profil?.nachname ?? "") {
                if let lauf = vorgang.starte() { vorgang.gescheitert(lauf, Fehlschlag(text: f, feld: feld)) }
            } else {
                rueckfrage = true
            }
        }
        .confirmationDialog(frage, isPresented: $rueckfrage, titleVisibility: .visible) {
            Button(bestaetigen, role: .destructive, action: absenden)
            Button(Kuendigung.abbrechen, role: .cancel) {}
        }
    }

    private func schliesse() {
        zu()
        vorgang.verlassen()
    }

    private func absenden() {
        let (text, nachname) = (text, profil?.nachname ?? "")
        let (mitglied, zuruecknehmen) = (mitglied, zuruecknehmen)
        senden(ohneAntwort, { meldung = $0 }) {
            if !mitglied { return await daten.kontoLoeschen(bestaetigung: text, nachname: nachname) }
            return zuruecknehmen ? await daten.kuendigungZuruecknehmen() : await daten.kuendigen(text)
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
