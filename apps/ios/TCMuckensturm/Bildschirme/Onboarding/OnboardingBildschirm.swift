/**
 * Onboarding nach dem ersten Login (apps/mobile/app/onboarding.tsx)
 *
 * Derselbe Assistent wie im Web und in der Android-App: Reihenfolge, Pflicht
 * und Stand der Schritte liefert mein_onboarding(), die Titel kommen aus
 * Kern/Onboarding.swift. Gespeichert wird je Schritt ueber die
 * Onboarding-RPCs (Daten/Onboardingdaten.swift); die Datenbank prueft alles
 * noch einmal selbst. Alles gilt der gewaehlten Person (Kopf x-tcm-person);
 * ist das ein Kind, steht oben "Du handelst für …".
 *
 * Nach dem letzten Schritt vor den freiwilligen ruft der Assistent
 * onboarding_abschliessen() - dann ist das Konto freigeschaltet.
 * Einwilligungen, Tennis und Benachrichtigungen folgen danach, lassen sich
 * ueberspringen und bleiben im Konto erreichbar.
 *
 * Ein Kind mit eigenem Zugang richtet sein Konto nicht selbst ein: statt der
 * Schritte steht dann der Hinweis auf das Elternteil (TCM-111).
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
        /// Ein Kind, dessen Konto das Elternteil einrichtet; `geprueft`: "Noch einmal prüfen" ergab nichts Neues.
        case wartet(geprueft: Bool)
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
                        FehlerZeile(text: text, erneut: Erneut(laeuft: false) { Task { await erstesLaden() } }).gruppenZeile()
                    }
                }
            case let .wartet(geprueft):
                ElternteilRichtetEin(geprueft: geprueft) { await erstesLaden(still: true) }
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
                    assistent(zustand)
                }
            }
        }
        .task { await erstesLaden() }
    }

    // MARK: - Der Assistent

    private func assistent(_ zustand: OnboardingZustand) -> some View {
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
            letzter: index == schritte.count - 1
        )

        return OnboardingRahmen(
            kicker: OnboardingLogik.kopfKicker(index: index, anzahl: schritte.count),
            titel: info.titel,
            fortschritt: OnboardingLogik.fortschritt(schritte, index: index)
        ) {
            Section {
                Text(OnboardingLogik.einleitung(aktuell, minderjaehrig: zustand.minderjaehrig))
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
                case .stammdaten: SchrittStammdaten(k: kontext)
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

    /// still: ohne Ladekreis ("Noch einmal prüfen").
    private func erstesLaden(still: Bool = false) async {
        if !still { laden = .laeuft }
        do {
            let zustand = try await daten.laden()
            // Kein Mitglied (etwa der Kiosk) oder schon fertig: in die Tabs.
            guard let zustand, !zustand.schritte.isEmpty, zustand.abgeschlossenAm == nil || freigeschaltet else {
                sitzung.onboardingVerlassen()
                return
            }
            if wartet(zustand) {
                laden = .wartet(geprueft: still)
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

    /// Der Assistent zeigt immer das eigene Onboarding; ohne ich() gilt deshalb dessen Person.
    private func wartet(_ zustand: OnboardingZustand) -> Bool {
        OnboardingLogik.zeigtWarten(zustand.onboarding, eigeneId: sitzung.ich?.person?.id ?? zustand.onboarding.personId)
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
        // Ein Kind hat sein Passwort gesetzt: den Rest richtet das Elternteil ein.
        if wartet(neu) {
            laden = .wartet(geprueft: false)
            return .erfolg("")
        }
        laden = .da(neu)
        hinweis = nil

        let liste = neu.schritte
        let hier = liste.firstIndex { $0.key == aktuell } ?? 0
        let grenze = OnboardingLogik.letzterVorAbschluss(liste)

        if !freigeschaltet && hier >= grenze {
            let abschluss = await daten.schliesseAb()
            if !abschluss.ergebnis.ok {
                // Die Datenbank nennt, was fehlt; der Assistent springt zum ersten offenen Pflichtschritt.
                guard let ziel = neu.naechsterPflichtschritt else { return abschluss.ergebnis }
                schritt = ziel
                hinweis = abschluss.ergebnis
                return .erfolg("")
            }
            freigeschaltet = true
            // Mit dem Abschluss aendert sich ich(): Mitglied, Onboarding fertig (TCM-114).
            await sitzung.ladeIch()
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

/// Statt der Schritte fuer ein Kind, dessen Konto das Elternteil einrichtet (TCM-111).
private struct ElternteilRichtetEin: View {
    @Environment(Sitzung.self) private var sitzung
    let geprueft: Bool
    let pruefen: () async -> Void
    @State private var laeuft = false

    var body: some View {
        MittelSeite(titel: OnboardingLogik.wartetTitel, text: Text(OnboardingLogik.wartetText)) {
            MittelBild.familie
        } mitte: {
            if geprueft && !laeuft {
                Text(OnboardingLogik.wartetNoch)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Farbe.blueInk)
                    .padding(.top, 8)
                    .onAppear { UIAccessibility.post(notification: .announcement, argument: OnboardingLogik.wartetNoch) }
            }
        } unten: {
            BreiterKnopf(text: OnboardingLogik.wartetPruefen, laeuft: laeuft) {
                guard !laeuft else { return }
                laeuft = true
                Task {
                    await pruefen()
                    laeuft = false
                }
            }
            LeiserVerweis(text: "Abmelden") { Task { await sitzung.abmelden() } }
            OnboardingFusszeile()
        }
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
    var fortschritt: [OnboardingLogik.Fortschritt]?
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
            .background(Farbe.bg.ignoresSafeArea())
            .navigationTitle(kicker.components(separatedBy: " · ").last ?? kicker)
            .toolbar(.hidden, for: .navigationBar)
            // Schritte sind keine Seiten im Stack: Wischen vom Rand wie der runde Zurueckknopf.
            .randWischen(zurueck.aktion)
            // Oben wie im Entwurf: rund zurueck, die Fortschrittslinie, rechts "Abmelden".
            .safeAreaInset(edge: .top, spacing: 0) {
                OnboardingKopfzeile(
                    fortschritt: fortschritt.flatMap { f in
                        f.count > 1 ? Double((f.firstIndex(of: .jetzt) ?? 0) + 1) / Double(f.count) : nil
                    },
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

    var body: some View {
        Capsule()
            .fill(Farbe.blueSoft)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(Farbe.blue).frame(width: g.size.width * anteil)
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
 * stehen; geht es weiter, verschwindet der Schritt ohnehin.
 */
struct OnboardingAktionen: View {
    let k: OnboardingKontext
    var weiterText = "Weiter"
    var gesperrt = false
    let speichern: () async -> Ergebnis

    @State private var laeuft = false
    @State private var meldung: String?

    var body: some View {
        VStack(spacing: 6) {
            if let meldung {
                Label(meldung, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Farbe.redInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onAppear { UIAccessibility.post(notification: .announcement, argument: meldung) }
            }
            BreiterKnopf(text: weiterText, laeuft: laeuft, gesperrt: gesperrt) { los(speichern) }
            // "Zurück" steht wie im Entwurf rund oben links (OnboardingKopfzeile).
            if let ueberspringen = k.ueberspringen {
                Button("Überspringen") { los(ueberspringen) }
                    .disabled(laeuft)
                    .font(.system(size: 17, weight: .semibold))
                    .tint(Farbe.blueInk)
                    .frame(minHeight: 44)
            }
        }
        .sensoryFeedback(.error, trigger: meldung) { _, neu in neu != nil }
        .onAppear { zurueckOben.aktion = k.zurueck }
    }

    @Environment(OnboardingZurueck.self) private var zurueckOben

    private func los(_ tun: @escaping () async -> Ergebnis) {
        guard !laeuft else { return }
        laeuft = true
        meldung = nil
        Task {
            let r = await tun()
            laeuft = false
            if !r.ok { meldung = r.meldung }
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
                Text(OnboardingLogik.nochSchritte(schritte.count))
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
            LeiserVerweis(text: "Überspringen", aktion: ueberspringen)
        }
        .sensoryFeedback(.success, trigger: true)
    }
}
