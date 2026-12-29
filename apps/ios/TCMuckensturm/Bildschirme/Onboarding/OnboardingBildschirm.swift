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
                    .fuss(nil)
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
        let zurueck = index > erster ? {
            hinweis = nil
            schritt = schritte[index - 1].key
        } : nil
        let kontext = OnboardingKontext(
            zustand: zustand,
            daten: daten,
            zurueck: zurueck,
            freiwillig: !info.pflicht,
            letzter: index == schritte.count - 1,
            naechstes: { await naechstes(von: aktuell) },
            wechsle: { wechsle($0, $1, $2, haken: $3, von: aktuell, zurueck: zurueck) },
            zeige: { if !Task.isCancelled { zeige($0, in: aktuell) } },
            // "Gespeichert." vom Schritt danach laese sich neben einem Grund wie das Ergebnis von diesem.
            gescheitert: { if hinweis?.ok == true { hinweis = nil } }
        )

        let fortschritt = OnboardingLogik.fortschritt(schritte, index: index)
        return OnboardingRahmen(
            kicker: fortschritt.titel,
            titel: info.titel,
            fortschritt: fortschritt.anteil,
            einleitung: aktuell != .passwort || !zustand.erledigt(.passwort) ? OnboardingLogik.einleitung(aktuell) : nil,
            hinweis: hinweis
        ) {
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

    private func erstesLaden() async {
        laden = .laeuft
        do {
            let zustand = try await daten.laden()
            // Kein Mitglied (etwa der Kiosk) oder schon fertig: in die Tabs.
            guard let zustand, zustand.abgeschlossenAm == nil || freigeschaltet else {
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

    /// Wechselt die Seite oder nennt den Grund. `haken`: Der Knopf bestaetigt es davor.
    private func wechsle(
        _ danach: Naechstes, _ vorgang: Vorgang, _ lauf: Int, haken: Bool, von aktuell: OnboardingSchrittKey, zurueck: (() -> Void)?
    ) -> Fehlschlag? {
        // Abgemeldet: Die Seite blendet nur noch aus, und wohin es geht, entscheidet schon das naechste Konto.
        if Task.isCancelled { return nil }
        switch danach {
        case let .gescheitert(grund, neu):
            if let neu { zeige(neu, in: aktuell) }
            return Fehlschlag(text: grund.meldung, wiederholbar: grund.ohneAntwort)
        case let .geschafft(neu, freigeschaltet, gehe):
            let text = freigeschaltet ? OnboardingLogik.freigeschaltetTitel : OnboardingLogik.eingerichtet
            guard haken, let neu, vorgang.gilt(lauf) else {
                if freigeschaltet { _ = vorgang.sofortGelungen(lauf, meldung: text) }
                gehe()
                if vorgang.gilt(lauf) { vorgang.vergiss() }
                return nil
            }
            let konto = sitzung.kontoRunde
            vorgang.gelungen(lauf) { haken in
                // Verschwindet die Seite mit der Abmeldung, traefe der Wechsel schon das naechste Konto.
                guard sitzung.kontoRunde == konto else { return }
                if haken.schliesst || freigeschaltet {
                    FehlerAnsage.beimWechsel(text)
                    return gehe()
                }
                // "Zurück" beim Haken von "Fertig": Das Onboarding bleibt offen.
                zeige(neu, in: aktuell)
                zurueck?()
                hinweis = .erfolg("Gespeichert.")
                FehlerAnsage.beimWechsel("Gespeichert.")
            }
            return nil
        }
    }

    /// Ein neuer Stand im selben Schritt. Wer inzwischen zurueckging, bleibt dort.
    private func zeige(_ neu: OnboardingZustand, in aktuell: OnboardingSchrittKey) {
        (laden, schritt, hinweis) = (.da(neu), schritt ?? aktuell, nil)
    }

    /**
     * Neu laden, beim Verlassen des Mandats freischalten und sagen, wohin es
     * geht. Zu sehen ist davon noch nichts. Der Zustand wird neu gelesen, weil
     * sich mit dem Geburtsdatum die Schritte aendern koennen.
     */
    private func naechstes(von aktuell: OnboardingSchrittKey) async -> Naechstes {
        let neu: OnboardingZustand?
        do {
            neu = try await daten.laden()
        } catch {
            return .gescheitert(.fehler(Meldung.aus(error)), nil)
        }
        guard let neu else { return .geschafft(nil, freigeschaltet: false) { sitzung.onboardingVerlassen() } }

        let liste = neu.schritte
        let hier = liste.firstIndex { $0.key == aktuell } ?? 0
        let schaltetFrei = !freigeschaltet && hier >= OnboardingLogik.letzterVorAbschluss(liste)
        if schaltetFrei {
            let abschluss = await daten.schliesseAb().ergebnis
            if !abschluss.ok {
                // Die Datenbank nennt, was fehlt; der Assistent springt zum ersten offenen Pflichtschritt. Ist es dieser hier
                // oder kam keine Antwort, steht der Grund am Knopf.
                guard !abschluss.ohneAntwort, let ziel = neu.naechsterPflichtschritt, ziel != aktuell else {
                    return .gescheitert(abschluss, neu)
                }
                return .geschafft(nil, freigeschaltet: false) { (laden, schritt, hinweis) = (.da(neu), ziel, abschluss) }
            }
            // Mit dem Abschluss aendert sich ich(): Mitglied, Onboarding fertig (TCM-114).
            await sitzung.ladeIch()
        }

        return .geschafft(neu, freigeschaltet: schaltetFrei) {
            zeige(neu, in: aktuell)
            guard hier + 1 < liste.count else { return sitzung.onboardingVerlassen() }
            schritt = liste[hier + 1].key
            // Wie im Entwurf eine eigene Seite, solange noch freiwillige Schritte folgen.
            if schaltetFrei { (freigeschaltet, feiern) = (true, true) }
        }
    }
}

/// Was nach dem Speichern eines Schritts kommt.
enum Naechstes {
    /// Mit dem neuen Stand, wenn er schon da ist.
    case gescheitert(Ergebnis, OnboardingZustand?)
    /// Erst `gehe` wechselt die Seite: Davor stehen vielleicht Kreis und Haken. Ohne Stand gibt es nichts zu bestaetigen.
    case geschafft(OnboardingZustand?, freigeschaltet: Bool, gehe: () -> Void)
}

/// Was jeder Schritt braucht (SchrittEigenschaften in onboarding.tsx).
@MainActor struct OnboardingKontext {
    let zustand: OnboardingZustand
    let daten: Onboardingdaten
    let zurueck: (() -> Void)?
    let freiwillig: Bool
    let letzter: Bool
    /// Was nach dem Speichern kommt. Zu sehen ist es erst mit `wechsle`.
    let naechstes: () async -> Naechstes
    let wechsle: (Naechstes, Vorgang, Int, _ haken: Bool) -> Fehlschlag?
    /// Zeigt einen neuen Stand, ohne weiterzugehen.
    let zeige: (OnboardingZustand) -> Void
    /// Ein Versuch ist gescheitert, und gleich steht der Grund am Knopf.
    let gescheitert: () -> Void

    /// Der Schritt ist gespeichert oder bleibt aus.
    func weiter(_ vorgang: Vorgang, _ lauf: Int, haken: Bool = false) async -> Fehlschlag? {
        wechsle(await naechstes(), vorgang, lauf, haken)
    }
}

// MARK: - Rahmen

/**
 * Wie ein Einrichtungs-Assistent von iOS: oben die Fortschrittslinie, rechts
 * "Abmelden"; im Inhalt der Schritt ("Schritt 2 von 7") und der Titel gross
 * und umbrechend (lange Titel wie "SEPA-Lastschriftmandat" passen nicht in den
 * grossen Navigationstitel). Der Inhalt ist ein Schritt mit `.fuss(...)`: Er
 * bringt die Seite zum Scrollen und die feste Leiste unten mit.
 */
struct OnboardingRahmen<Inhalt: View>: View {
    @Environment(Sitzung.self) private var sitzung
    let kicker: String
    let titel: String
    var fortschritt: Double?
    var einleitung: String?
    var hinweis: Ergebnis?
    @ViewBuilder let inhalt: Inhalt
    @State private var oben = OnboardingOben()
    @State private var beendet = false

    var body: some View {
        let ort = kicker.components(separatedBy: " · ").last ?? kicker
        NavigationStack {
            VStack(spacing: 0) {
                // Oben wie im Entwurf: rund zurueck, die Fortschrittslinie, rechts "Abmelden".
                OnboardingKopfzeile(fortschritt: fortschritt, schritt: ort, abmelden: abmelden)
                inhalt
            }
            .background(Farbe.bg.ignoresSafeArea())
            .navigationTitle(ort)
            .toolbar(.hidden, for: .navigationBar)
            // Schritte sind keine Seiten im Stack: Wischen vom Rand wie der runde Zurueckknopf.
            .randWischen(oben.sendet ? nil : oben.zurueck)
            .zurueckWischen()
        }
        .disabled(beendet)
        .environment(oben)
        .environment(\.onboardingKopf, OnboardingKopf(kicker: kicker, titel: titel, einleitung: einleitung, hinweis: hinweis))
    }

    /// Ab dem Tipp geht nichts mehr hinaus, und auch ein Haken fuehrt nirgends mehr hin. Die Abmeldung selbst kann dauern.
    private func abmelden() {
        beendet = true
        oben.vorgaenge.forEach { $0.verwirf() }
        sitzung.beendeVorgaenge()
        Task {
            await sitzung.abmelden()
            beendet = false
        }
    }
}

/// Kopfzeile: rund "Zurück" (wenn es zurueck geht), die Linie, rechts "Abmelden".
private struct OnboardingKopfzeile: View {
    @Environment(OnboardingOben.self) private var oben
    let fortschritt: Double?
    let schritt: String
    let abmelden: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            if let z = oben.zurueck {
                RunderKnopf(symbol: "chevron.left", label: "Zurück", groesse: 36, aktion: z).disabled(oben.sendet)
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

/// Was die Kopfzeile vom Schritt weiss. Er setzt es, sobald er da ist.
@Observable @MainActor final class OnboardingOben {
    /// Wohin "Zurück" fuehrt.
    var zurueck: (() -> Void)?
    /// Die Knoepfe des Schritts. Beim Abmelden enden sie.
    var vorgaenge: [Vorgang] = []
    /// So lange bleibt der Schritt stehen: Die Antwort gehoert zu ihm.
    var sendet: Bool { vorgaenge.contains(where: \.laeuft) }
}

/// Wie im Entwurf: klein und blau "Konto einrichten · Schritt n von N", darunter gross der Titel.
private struct OnboardingKopf: View {
    var kicker = ""
    var titel = ""
    var einleitung: String?
    var hinweis: Ergebnis?

    var body: some View {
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
        if let einleitung {
            Text(einleitung)
                .foregroundStyle(Farbe.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let hinweis {
            Label(hinweis.meldung, systemImage: hinweis.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(hinweis.ok ? Farbe.greenInk : Farbe.redInk)
                .gruppenZeile()
        }
    }
}

extension EnvironmentValues {
    @Entry fileprivate var onboardingKopf = OnboardingKopf()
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

extension View {
    /// Macht aus dem Inhalt eines Schritts seine Seite, unten fest mit den Aktionen.
    func fuss(_ aktionen: OnboardingAktionen?) -> some View { OnboardingSeite(aktionen: aktionen, inhalt: self) }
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

/// Weiter und Ueberspringen in der festen Leiste. "Zurück" steht wie im Entwurf rund oben links (OnboardingKopfzeile).
struct OnboardingAktionen {
    /// Bekommt den Versuch. nil: Es ist nichts mehr zu melden.
    typealias Senden = @MainActor (Vorgang, Int) async -> Fehlschlag?

    let k: OnboardingKontext
    var weiterText = "Weiter"
    var gesperrt = false
    /// Was eingetragen ist: Aendert es sich, gilt der letzte Grund nicht mehr.
    var eingaben: AnyHashable?
    /// Nur wenn der Schritt selbst etwas davon zeigt.
    var vorgang: Vorgang?
    /// nil: Es geht einfach weiter.
    var ueberspringen: Senden?
    let senden: Senden
}

extension OnboardingAktionen {
    /// Speichern und weiter. Ein Fehler mit `feld` steht am Feld und wird hier nur angesagt. Fehlt die Antwort, ergibt ein
    /// zweiter Versuch denselben Stand.
    init(k: OnboardingKontext, weiterText: String = "Weiter", eingaben: AnyHashable?, haken: Bool = false, speichern: @escaping @MainActor () async -> Ergebnis) {
        self.init(k: k, weiterText: weiterText, eingaben: eingaben) { vorgang, lauf in
            let r = await speichern()
            // Der Knopf tut danach etwas anderes: erst lesen lassen.
            if r == OnboardingLogik.auswahlInzwischen { return Fehlschlag(text: r.meldung, ohneAntwort: true, sofort: true) }
            return r.ok ? await k.weiter(vorgang, lauf, haken: haken) : Fehlschlag(text: r.meldung, feld: r.feld, wiederholbar: r.ohneAntwort)
        }
    }
}

/// Die Seite eines Schritts. Jeder hat eigene Vorgaenge: Er erbt weder Laden noch Grund vom vorigen, und "Weiter" zeigt nicht,
/// was "Überspringen" tut.
private struct OnboardingSeite<Inhalt: View>: View {
    let aktionen: OnboardingAktionen?
    let inhalt: Inhalt

    @Environment(Sitzung.self) private var sitzung
    @Environment(OnboardingOben.self) private var oben
    @Environment(\.onboardingKopf) private var kopf
    @State private var eigener = Vorgang()
    @State private var ueberspringen = Vorgang()

    private var weiter: Vorgang { aktionen?.vorgang ?? eigener }

    var body: some View {
        VorgangSeite(vorgang: weiter, imInhalt: ueberspringen, fuss: aktionen.map(knoepfe)) {
            VStack(alignment: .leading, spacing: 12) {
                kopf
                // Was jetzt getippt wuerde, ginge mit der Seite verloren.
                inhalt.eingabenStehen(weiter.gesperrt || ueberspringen.gesperrt)
                OnboardingFusszeile()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Entwurf.rand)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        // Waehrend des Sendens steht alles: Was jetzt noch ankommt, war schon beim Tipp getippt.
        .onChange(of: aktionen?.eingaben) { for v in [weiter, ueberspringen] where !v.gesperrt { v.eingabeGeaendert() } }
        .onAppear {
            oben.vorgaenge = [weiter, ueberspringen]
            // Steht schon der Haken, geht es sofort dorthin, wohin er fuehrt.
            oben.zurueck = aktionen?.k.zurueck.map { zurueck in { weiter.bestaetigt ? weiter.verlassen() : zurueck() } }
        }
    }

    private func knoepfe(_ a: OnboardingAktionen) -> some View {
        MitGrund(vorgang: ueberspringen) {
            VStack(spacing: 6) {
                BreiterKnopf(text: a.weiterText, gesperrt: a.gesperrt, vorgang: weiter) { los(weiter, neben: ueberspringen, a.senden) }
                    .disabled(ueberspringen.gesperrt)
                if a.k.freiwillig {
                    Button { los(ueberspringen, neben: weiter, a.ueberspringen ?? { await a.k.weiter($0, $1) }) } label: {
                        KnopfText("Überspringen").overlay(alignment: .leading) {
                            if ueberspringen.laeuft { ProgressView().offset(x: -28) }
                        }
                    }
                    .buttonStyle(.eintauchend(auf: nil, haptik: false, gesperrtBlass: false))
                    .disabled(weiter.knopfZu || ueberspringen.gesperrt)
                    .font(.system(size: 17, weight: .semibold))
                    .tint(Farbe.blueInk)
                    .frame(minHeight: 44)
                }
            }
        }
    }

    private func los(_ vorgang: Vorgang, neben anderer: Vorgang, _ senden: @escaping OnboardingAktionen.Senden) {
        guard !anderer.knopfZu, let lauf = vorgang.starte() else { return }
        anderer.eingabeGeaendert()
        sitzung.imKonto {
            let fehler = await senden(vorgang, lauf)
            // Abgemeldet: Das Ergebnis geht die naechste Person nichts an.
            guard let fehler, !Task.isCancelled else { return }
            aktionen?.k.gescheitert()
            vorgang.gescheitert(lauf, fehler)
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
    }
}
