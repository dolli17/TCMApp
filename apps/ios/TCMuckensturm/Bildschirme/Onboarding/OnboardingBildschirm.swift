/**
 * Onboarding nach dem ersten Login (apps/mobile/app/onboarding.tsx)
 *
 * Derselbe Assistent wie im Web und in der Android-App: Reihenfolge, Pflicht
 * und Stand der Schritte liefert mein_onboarding(), die Titel kommen aus
 * Kern/Onboarding.swift. Gespeichert wird je Schritt ueber die
 * Onboarding-RPCs (Daten/Onboardingdaten.swift); die Datenbank prueft alles
 * noch einmal selbst.
 *
 * Nach dem letzten Schritt vor den freiwilligen ruft der Assistent
 * onboarding_abschliessen() - dann ist das Konto freigeschaltet.
 * Einwilligungen, Tennis und Benachrichtigungen folgen danach, lassen sich
 * ueberspringen und bleiben im Konto erreichbar.
 *
 * Erreichbar bleiben waehrenddessen nur Abmelden, Datenschutz und Impressum
 * und die Rechtstexte selbst - alles uebrige sperren Weiche und Datenbank.
 */

import SwiftUI

struct OnboardingBildschirm: View {
    @Environment(Sitzung.self) private var sitzung

    private enum Laden: Equatable {
        case laeuft
        case fehler(String)
        case da(OnboardingZustand)
    }

    @State private var laden = Laden.laeuft
    @State private var schritt: OnboardingSchrittKey?
    /// In dieser Sitzung freigeschaltet: die freiwilligen Schritte folgen noch,
    /// obwohl abgeschlossen_am schon gesetzt ist.
    @State private var freigeschaltet = false
    /// Gleich nach dem Freischalten: die Seite "Dein Konto ist freigeschaltet." vor den freiwilligen Schritten.
    @State private var feiern = false
    @State private var hinweis: Ergebnis?

    private var daten: Onboardingdaten { Onboardingdaten(sitzung.rpc) }

    var body: some View {
        Group {
            switch laden {
            case .laeuft:
                ProgressView()
                    .tint(Farbe.blue)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Farbe.bg)
            case let .fehler(text):
                OnboardingRahmen(kicker: OnboardingLogik.kicker, titel: "Das hat nicht geklappt") {
                    Section {
                        FehlerZeile(text: text, erneut: Erneut(laeuft: false) { sitzung.imKonto { await erstesLaden() } }).gruppenZeile()
                    }
                }
            case let .da(zustand):
                if feiern {
                    FreigeschaltetSeite(
                        schritte: OnboardingLogik.freiwillige(zustand),
                        weiter: { feiern = false },
                        oeffnen: { k in
                            schritt = k
                            feiern = false
                        },
                        ueberspringen: { sitzung.onboardingVerlassen() }
                    )
                } else {
                    ScrollViewReader { leser in assistent(zustand, leser: leser) }
                }
            }
        }
        .task { await erstesLaden() }
    }

    // MARK: - Der Assistent

    private func assistent(_ zustand: OnboardingZustand, leser: ScrollViewProxy) -> some View {
        let schritte = zustand.schritte
        let (aktuell, index) = OnboardingLogik.aktuell(gewaehlt: schritt, zustand: zustand)
        let info = schritte[index]
        let erster = OnboardingLogik.ersterErreichbarer(schritte, freigeschaltet: freigeschaltet)
        let kontext = OnboardingKontext(
            zustand: zustand,
            daten: daten,
            weiter: { await weiter(von: aktuell) },
            zurueck: index > erster ? {
                hinweis = nil
                schritt = schritte[index - 1].key
            } : nil,
            ueberspringen: info.pflicht ? nil : { await weiter(von: aktuell) },
            letzter: index == schritte.count - 1,
            neuLaden: { await neuLaden() }
        )

        let fortschritt = OnboardingLogik.fortschritt(schritte, index: index)
        return OnboardingRahmen(
            kicker: fortschritt.titel,
            titel: info.titel,
            fortschritt: fortschritt.anteil
        ) {
            if aktuell != .passwort || !zustand.erledigt(.passwort) {
                Text(OnboardingLogik.einleitung(aktuell))
                    .foregroundStyle(Farbe.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowBackground(Color.clear)
            }
            if let hinweis {
                Section {
                    Label(hinweis.meldung, systemImage: hinweis.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(hinweis.ok ? Farbe.greenInk : Farbe.redInk)
                        .gruppenZeile()
                }
            }
            Group {
                switch aktuell {
                case .passwort: SchrittPasswort(k: kontext)
                case .stammdaten: SchrittStammdaten(k: kontext) { leser.scrollTo($0, anchor: .center) }
                case .rechtliches: SchrittRechtliches(k: kontext)
                case .notfallkontakt: SchrittNotfallkontakt(k: kontext)
                case .mandat: SchrittMandat(k: kontext)
                case .einwilligungen: SchrittEinwilligungen(k: kontext)
                case .tennis: SchrittTennis(k: kontext)
                case .einstellungen: SchrittEinstellungen(k: kontext)
                }
            }
            // Je Schritt ein frisches Formular.
            .id(aktuell)
        }
    }

    // MARK: - Laden und Weiter

    private func erstesLaden() async {
        laden = .laeuft
        do {
            let zustand = try await daten.laden()
            // Kein Mitglied (etwa der Kiosk) oder schon fertig: in die Tabs.
            guard let zustand, !zustand.schritte.isEmpty, zustand.abgeschlossenAm == nil || freigeschaltet else {
                sitzung.onboardingVerlassen()
                return
            }
            laden = .da(zustand)
            #if DEBUG
            // Fuer Bildschirmfotos per simctl (README): `-TCMOnboardingSchritt mandat` springt zu einem Schritt.
            let argumente = ProcessInfo.processInfo.arguments
            if let i = argumente.firstIndex(of: "-TCMOnboardingSchritt"), i + 1 < argumente.count {
                schritt = OnboardingSchrittKey(rawValue: argumente[i + 1])
            }
            #endif
        } catch {
            laden = .fehler(Meldung.aus(error).text)
        }
    }

    /// Den Zustand neu lesen und im selben Schritt bleiben; ein Fehler aendert nichts.
    private func neuLaden() async {
        guard let neu = try? await daten.laden() else { return }
        laden = .da(neu)
    }

    /**
     * Nach dem Speichern eines Schritts: neu laden, beim Verlassen des Mandats
     * freischalten, dann zum naechsten Schritt. Der Zustand wird neu gelesen,
     * weil sich mit dem Geburtsdatum die Schritte aendern koennen.
     */
    private func weiter(von aktuell: OnboardingSchrittKey) async -> Ergebnis {
        let neu: OnboardingZustand?
        do {
            neu = try await daten.laden()
        } catch {
            return .fehler(Meldung.aus(error).text)
        }
        guard let neu else {
            sitzung.onboardingVerlassen()
            return .erfolg("")
        }
        laden = .da(neu)
        hinweis = nil

        let liste = neu.schritte
        let hier = liste.firstIndex { $0.key == aktuell } ?? 0
        let grenze = OnboardingLogik.letzterVorAbschluss(liste)

        if !freigeschaltet && hier >= grenze {
            let abschluss = await daten.schliesseAb()
            if abschluss.ergebnis.ok {
                freigeschaltet = true
                // Mit dem Abschluss aendert sich ich(): Mitglied, Onboarding fertig (TCM-114).
                await sitzung.ladeIch()
            }
            // Abgemeldet: Die Seite blendet nur noch aus und zeigt nichts Neues mehr.
            guard !Task.isCancelled else { return abschluss.ergebnis }
            if !abschluss.ergebnis.ok {
                // Die Datenbank nennt, was fehlt; der Assistent springt zum ersten offenen Pflichtschritt.
                guard let ziel = neu.naechsterPflichtschritt else { return abschluss.ergebnis }
                schritt = ziel
                hinweis = abschluss.ergebnis
                return .erfolg("")
            }
            // Wie im Entwurf eine eigene Seite, solange noch freiwillige Schritte folgen.
            feiern = hier + 1 < liste.count
        }

        guard hier + 1 < liste.count else {
            sitzung.onboardingVerlassen()
            return .erfolg("")
        }
        schritt = liste[hier + 1].key
        return .erfolg("")
    }
}

/// Was jeder Schritt braucht (SchrittEigenschaften in onboarding.tsx).
struct OnboardingKontext {
    let zustand: OnboardingZustand
    let daten: Onboardingdaten
    let weiter: () async -> Ergebnis
    let zurueck: (() -> Void)?
    let ueberspringen: (() async -> Ergebnis)?
    let letzter: Bool
    /// Liest den Zustand neu, ohne weiterzugehen (etwa nach einer abgelehnten Zustimmung).
    var neuLaden: () async -> Void = {}
}

// MARK: - Rahmen

/**
 * Wie ein Einrichtungs-Assistent von iOS: in der Leiste der Schritt
 * ("Schritt 2 von 7"), rechts "Abmelden"; im Inhalt die Fortschrittslinie
 * und der Titel gross und umbrechend (lange Titel wie "SEPA-Lastschrift-
 * mandat" passen nicht in den grossen Navigationstitel). Der Inhalt ist eine gruppierte Liste; die Aktionen des
 * Schritts stehen unten fest auf der Leiste.
 */
struct OnboardingRahmen<Inhalt: View>: View {
    @Environment(Sitzung.self) private var sitzung
    let kicker: String
    let titel: String
    var fortschritt: Double?
    @ViewBuilder let inhalt: Inhalt
    @State private var fussHoehe: CGFloat = 0
    @State private var zurueck = OnboardingZurueck()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Wie im Entwurf: klein und blau "Konto einrichten · Schritt n von N", darunter gross der Titel.
                    VStack(alignment: .leading, spacing: 6) {
                        Text(kicker)
                            .font(.system(size: 13, weight: .bold))
                            .tracking(0.6)
                            .textCase(.uppercase)
                            .foregroundStyle(Farbe.blueInk)
                        Text(titel)
                            .font(.system(size: 30, weight: .heavy))
                            .tracking(-0.6)
                            .foregroundStyle(Farbe.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .padding(.bottom, 6)
                    inhalt
                    OnboardingFusszeile()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Entwurf.rand)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaPadding(.bottom, fussHoehe)
            .platzUnterFeld()
            .background(Farbe.bg.ignoresSafeArea())
            .navigationTitle(kicker.components(separatedBy: " · ").last ?? kicker)
            .toolbar(.hidden, for: .navigationBar)
            // Schritte sind keine Seiten im Stack: Wischen vom Rand wie der runde Zurueckknopf.
            .randWischen(zurueck.aktion)
            // Oben wie im Entwurf: rund zurueck, die Fortschrittslinie, rechts "Abmelden".
            .safeAreaInset(edge: .top, spacing: 0) {
                OnboardingKopfzeile(
                    fortschritt: fortschritt,
                    schritt: kicker.components(separatedBy: " · ").last ?? kicker
                ) { Task { await sitzung.abmelden() } }
            }
            // Die Aktionen meldet der Schritt selbst (.fuss); hier stehen sie unten fest.
            .overlayPreferenceValue(OnboardingFussKey.self, alignment: .bottom) { fuss in
                if let fuss {
                    fuss.ansicht
                        .id(titel)
                        .padding(.horizontal, Entwurf.rand)
                        .padding(.top, 12)
                        .padding(.bottom, 8)
                        .frame(maxWidth: .infinity)
                        .background(Farbe.bg)
                        .overlay(alignment: .top) { Rectangle().fill(Farbe.line).frame(height: 1) }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fussHoehe = $0 }
                }
            }
            .zurueckWischen()
        }
        .environment(zurueck)
    }
}

/// Kopfzeile: rund "Zurück" (wenn es zurueck geht), die Linie, rechts "Abmelden".
private struct OnboardingKopfzeile: View {
    @Environment(OnboardingZurueck.self) private var zurueck
    let fortschritt: Double?
    let schritt: String
    let abmelden: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            if let z = zurueck.aktion {
                RunderKnopf(symbol: "chevron.left", label: "Zurück", groesse: 36, aktion: z)
            }
            if let fortschritt {
                Fortschrittslinie(anteil: fortschritt).accessibilityLabel(schritt)
            } else {
                Spacer()
            }
            Button("Abmelden", action: abmelden)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Farbe.ink)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, Entwurf.rand)
        .padding(.vertical, 8)
        .background(Farbe.bg)
    }
}

/// Wohin "Zurück" oben fuehrt; der Bildschirm setzt es je Schritt.
@Observable @MainActor final class OnboardingZurueck {
    var aktion: (() -> Void)?
}

/// Hellblaue Linie, blau gefuellt bis zum aktuellen Schritt.
private struct Fortschrittslinie: View {
    let anteil: Double
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        Capsule()
            .fill(Farbe.blueSoft)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(Farbe.blue).frame(width: g.size.width * anteil)
                        .animation(ruhig ? nil : .easeOut(duration: 0.18), value: anteil)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 6)
    }
}

/// Die Aktionen eines Schritts auf dem Weg nach unten in den festen Fuss.
struct OnboardingFuss {
    let ansicht: AnyView
}

struct OnboardingFussKey: PreferenceKey {
    static var defaultValue: OnboardingFuss? { nil }
    static func reduce(value: inout OnboardingFuss?, nextValue: () -> OnboardingFuss?) {
        value = nextValue() ?? value
    }
}

extension View {
    /// Legt die Aktionen des Schritts in den festen Fuss des Rahmens.
    func fuss(_ aktionen: OnboardingAktionen) -> some View {
        preference(key: OnboardingFussKey.self, value: OnboardingFuss(ansicht: AnyView(aktionen)))
    }
}

/// Datenschutz und Impressum, leise unter dem Inhalt.
private struct OnboardingFusszeile: View {
    @Environment(Sitzung.self) private var sitzung

    var body: some View {
        Group {
            HStack(spacing: 20) {
                if let datenschutz = sitzung.umgebung.webLink("/datenschutz") {
                    Link("Datenschutz", destination: datenschutz)
                }
                if let impressum = sitzung.umgebung.webLink("/impressum") {
                    Link("Impressum", destination: impressum)
                }
            }
            .font(.footnote)
            .tint(Farbe.muted)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.top, 12)
        }
    }
}

// MARK: - Bausteine

/**
 * Weiter, Ueberspringen, Zurueck. Ein Fehler beim Speichern bleibt hier
 * stehen; geht es weiter, verschwindet der Schritt ohnehin. Einer mit `feld`
 * steht schon am Feld und wird hier nur angesagt.
 */
struct OnboardingAktionen: View {
    let k: OnboardingKontext
    var weiterText = "Weiter"
    var gesperrt = false
    let speichern: () async -> Ergebnis

    @Environment(Sitzung.self) private var sitzung
    @State private var laeuft = false
    @State private var meldung: String?
    @State private var feldfehler: String?
    @State private var versuche = 0

    var body: some View {
        VStack(spacing: 6) {
            if let meldung {
                Label(meldung, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Farbe.redInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .sagtAn(meldung, versuch: versuche)
            }
            BreiterKnopf(text: weiterText, laeuft: laeuft, gesperrt: gesperrt) { los(speichern) }
            // "Zurück" steht wie im Entwurf rund oben links (OnboardingKopfzeile).
            if let ueberspringen = k.ueberspringen {
                Button { los(ueberspringen) } label: { KnopfText("Überspringen") }
                    .buttonStyle(.eintauchend(auf: nil, haptik: false, gesperrtBlass: false))
                    .disabled(laeuft)
                    .font(.system(size: 17, weight: .semibold))
                    .tint(Farbe.blueInk)
                    .frame(minHeight: 44)
            }
        }
        .sagtFeldfehlerAn(feldfehler, versuch: versuche)
        .sensoryFeedback(.error, trigger: versuche)
        .onAppear { zurueckOben.aktion = k.zurueck }
    }

    @Environment(OnboardingZurueck.self) private var zurueckOben

    private func los(_ tun: @escaping () async -> Ergebnis) {
        guard !laeuft else { return }
        laeuft = true
        meldung = nil
        sitzung.imKonto {
            let r = await tun()
            // Abgemeldet: Das Ergebnis geht die naechste Person nichts an.
            guard !Task.isCancelled else { return }
            laeuft = false
            if !r.ok {
                (meldung, feldfehler) = r.feld == nil ? (r.meldung, nil) : (nil, r.meldung)
                versuche += 1
            }
        }
    }
}

/// Ein Schalter mit Beschriftung und Erklaerung darunter als Listenzeile.
struct OnboardingSchalter: View {
    let label: String
    var beschreibung: String?
    @Binding var an: Bool
    var gesperrt = false

    var body: some View {
        // Wie im Entwurf: jede Frage eine eigene Karte mit Rand.
        Toggle(isOn: $an) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.system(size: 17, weight: .semibold)).foregroundStyle(Farbe.ink).fixedSize(horizontal: false, vertical: true)
                if let beschreibung, !beschreibung.isEmpty {
                    Text(beschreibung).font(.system(size: 14)).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(Farbe.blue)
        .disabled(gesperrt)
        .padding(16)
        .background(Farbe.surf, in: RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
    }
}

/// "Dein Konto ist freigeschaltet." mit den freiwilligen Schritten als Karten (Entwurf OnbFrei).
struct FreigeschaltetSeite: View {
    let schritte: [OnboardingLogik.Freiwillig]
    let weiter: () -> Void
    let oeffnen: (OnboardingSchrittKey) -> Void
    let ueberspringen: () -> Void

    var body: some View {
        MittelSeite(titel: OnboardingLogik.freigeschaltetTitel, text: Text(OnboardingLogik.freigeschaltetText)) {
            MittelBild.freigeschaltet
        } mitte: {
            VStack(alignment: .leading, spacing: 10) {
                Text("Freiwillige Angaben")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Farbe.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 18)
                ForEach(schritte, id: \.key) { f in
                    Button { oeffnen(f.key) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: f.symbol)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Farbe.blueInk)
                                .frame(width: 40, height: 40)
                                .background(Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.titel).font(.system(size: 17, weight: .semibold)).foregroundStyle(Farbe.ink)
                                Text(f.unterzeile).font(.system(size: 14)).foregroundStyle(Farbe.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            ZeilenPfeil()
                        }
                        .padding(14)
                        .background(Farbe.surf, in: RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } unten: {
            BreiterKnopf(text: "Weiter", aktion: weiter)
            LeiserVerweis(text: "Direkt zum Start", aktion: ueberspringen)
        }
        .sensoryFeedback(.success, trigger: true)
    }
}
