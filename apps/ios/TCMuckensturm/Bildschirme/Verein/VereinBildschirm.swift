/**
 * Verein (apps/mobile/app/(tabs)/verein/)
 *
 * Zwei Reiter, Getraenke und Veranstaltungen, unter dem grossen Kopf mit
 * Segment-Schalter; darueber gestapelt eine Veranstaltung im Detail, mit
 * Zurueck-Geste zur Liste. Der Tab oeffnet auf dem zuletzt gewaehlten
 * Reiter (gemerkt unter tcm-verein-reiter), beim ersten Mal auf den Getraenken.
 *
 * Der Getraenkekorb liegt im VereinZustand, nicht im Bildschirm (U17): er
 * uebersteht Reiter- und Tab-Wechsel. Wer mit vollem Korb geht, bekommt eine
 * Erinnerung mit dem Weg zurueck. Bewusst nur im Speicher - HauptTabs haelt
 * den Zustand, mit dem Abmelden ist er weg, und der Naechste auf dem Geraet
 * erbt keinen Korb.
 */

import SwiftUI

@MainActor @Observable
final class VereinZustand {
    /**
     * „Für“ (Entscheidung 13.12.2026): die eigene Wahl des Tabs, ohne Speicher
     * und ohne Umschalter; vorgewaehlt man selbst, sonst das erste Kind. Wie
     * VereinZustand.handeln in Android. Der Kopf geht wie im Web an jeden Aufruf.
     */
    let handeln = Handeln(ueberall: true)

    static let reiterSchluessel = "tcm-verein-reiter"

    var reiter: VereinReiter = VereinReiter(rawValue: UserDefaults.standard.string(forKey: reiterSchluessel) ?? "") ?? .getraenke {
        didSet { UserDefaults.standard.set(reiter.rawValue, forKey: Self.reiterSchluessel) }
    }

    /// Veranstaltungen im Detail, die oberste zuletzt.
    var pfad: [String] = []
    var korb: Getraenkekorb = [:]
    /// Die zuletzt geladene Karte - fuer die Erinnerung, auch wenn der Bildschirm weg ist.
    var karte: [Getraenk] = []
    /// Text der Rueckfrage "Noch nicht eingetragen", solange sie offen ist.
    var erinnerung: String?

    var korbSumme: (stueck: Int, betrag: Int) {
        let s = Getraenke.basketSummary(karte, korb)
        return (s.count, s.totalCents)
    }

    /// Fuehrt ueber zuVerein dorthin (Home, Neuigkeiten, Glocke).
    func oeffne(_ ziel: VereinZiel) {
        vorgemerkt = nil
        switch ziel {
        case .getraenke:
            wechsle(zu: .getraenke)
            pfad = []
        case .veranstaltungen:
            wechsle(zu: .veranstaltungen)
            pfad = []
        case .arbeitsdienst:
            wechsle(zu: .arbeitsdienst)
            pfad = []
        case let .veranstaltung(id):
            wechsle(zu: .veranstaltungen)
            pfad = [id]
        case let .veranstaltungFuer(id, person):
            // Vor dem ersten Laden kennt handeln ich() noch nicht und verwirft die Wahl;
            // dann uebernimmt uebernehme sie, sobald ich() da ist.
            if handeln.ich == nil { vorgemerkt = person } else { waehle(person) }
            wechsle(zu: .veranstaltungen)
            pfad = [id]
        }
    }

    // MARK: - Für

    /// Wer zur Wahl steht: nur Personen mit Mitgliedschaft (buchbarePersonen, wie Web und Android).
    var kandidaten: [IchPerson] { handeln.ich.map(IchLogik.buchbarePersonen) ?? [] }

    /// Die Person unter „Für“: die gewaehlte, wenn sie in Frage kommt, sonst die erste.
    var fuerPerson: IchPerson? { VereinLogik.fuerAktiv(handeln.ich, kandidaten, gewaehlt: handeln.gewaehlt) }

    /// Vorname, wenn nicht man selbst gewaehlt ist; fuer Texte wie „Für Kai eintragen“.
    var fuerName: String? { handeln.fuerAndere?.vorname }

    /// Waehlt eine Person; der Korb gehoert der vorigen und wandert nicht mit.
    func waehle(_ id: String) {
        let vorher = handeln.wechsel
        handeln.waehlen(id)
        if handeln.wechsel != vorher { korb = [:] }
    }

    /// Eine Wahl von Home, die vor dem ersten ich() kam (oeffne(.veranstaltungFuer)).
    @ObservationIgnored private var vorgemerkt: String?

    /// ich() aus der Sitzung uebernehmen und eine Person waehlen, die in Frage kommt.
    func uebernehme(_ ich: Ich?) {
        if handeln.ich != ich { handeln.ichSetzen(ich) }
        if let v = vorgemerkt, handeln.ich != nil {
            vorgemerkt = nil
            waehle(v)
        }
        if let p = fuerPerson, p.id != (handeln.gewaehlt ?? ich?.person?.id) { waehle(p.id) }
    }

    /// Aufrufe fuer die Person unter „Für“ (statt sitzung.rpc und dem Umschalter).
    func rpc(_ sitzung: Sitzung) -> Rpc {
        uebernehme(sitzung.handeln.ich)
        return Rpc(client: sitzung.client, wahl: handeln.stand)
    }

    /// Reiter wechseln; wer die Getraenke mit vollem Korb verlaesst, wird erinnert.
    func wechsle(zu neu: VereinReiter) {
        if reiter == .getraenke && neu != .getraenke { erinnereAnKorb() }
        reiter = neu
    }

    /// Der Korb bleibt; die Rueckfrage bietet nur den Weg zurueck an.
    func erinnereAnKorb() {
        let s = korbSumme
        guard s.stueck > 0 else { return }
        erinnerung = VereinLogik.erinnerung(stueck: s.stueck, betrag: s.betrag)
    }
}

extension View {
    /**
     * Haengt den Verein an die Tabs (HauptTabs): stellt den Zustand und
     * `zuVerein` bereit und erinnert beim Tab-Wechsel an einen vollen Korb.
     */
    func vereinTab(_ zustand: VereinZustand, tab: Binding<HauptTab>) -> some View {
        modifier(VereinTab(zustand: zustand, tab: tab))
    }
}

private struct VereinTab: ViewModifier {
    let zustand: VereinZustand
    @Binding var tab: HauptTab

    func body(content: Content) -> some View {
        content
            .environment(zustand)
            .environment(\.zuVerein) { ziel in
                zustand.oeffne(ziel)
                tab = .verein
            }
            .onChange(of: tab) { alt, neu in
                if alt == .verein && neu != .verein && zustand.reiter == .getraenke { zustand.erinnereAnKorb() }
            }
            .alert(
                "Noch nicht eingetragen",
                isPresented: Binding(get: { zustand.erinnerung != nil }, set: { if !$0 { zustand.erinnerung = nil } })
            ) {
                Button("Später", role: .cancel) {}
                Button("Zu den Getränken") {
                    zustand.oeffne(.getraenke)
                    tab = .verein
                }
            } message: {
                Text(zustand.erinnerung ?? "")
            }
    }
}

struct VereinBildschirm: View {
    @Environment(VereinZustand.self) private var zustand
    @Environment(Sitzung.self) private var sitzung

    var body: some View {
        @Bindable var z = zustand
        NavigationStack(path: $z.pfad) {
            Group {
                switch zustand.reiter {
                case .getraenke: GetraenkeAnsicht()
                case .veranstaltungen: VeranstaltungenAnsicht()
                case .arbeitsdienst: ArbeitsdienstAnsicht()
                }
            }
            // Nach einem Wechsel unter „Für“ alles neu fuer die andere Person.
            .id(zustand.handeln.wechsel)
            .environment(\.fuerName, zustand.fuerName)
            .navigationTitle("Verein")
            .entwurfSeite()
            .navigationDestination(for: String.self) { id in
                VeranstaltungBildschirm(id: id)
            }
            .zurueckWischen()
        }
        .onChange(of: sitzung.handeln.ich, initial: true) { _, ich in zustand.uebernehme(ich) }
        #if DEBUG
        // Fuer Bildschirmfotos per simctl (README): `-TCMVerein getraenke|veranstaltungen|<event-id>`.
        .task {
            let argumente = ProcessInfo.processInfo.arguments
            if let i = argumente.firstIndex(of: "-TCMVerein"), i + 1 < argumente.count {
                let wert = argumente[i + 1]
                let ziel: VereinZiel = switch VereinReiter(rawValue: wert) {
                case .getraenke: .getraenke
                case .veranstaltungen: .veranstaltungen
                case .arbeitsdienst: .arbeitsdienst
                case nil: .veranstaltung(wert)
                }
                zustand.oeffne(ziel)
            }
        }
        #endif
    }
}

/// Oben in jedem Reiter wie im Entwurf: gross "Verein" mit der Glocke, darunter die drei Reiter als Kapseln.
struct VereinKopf: View {
    @Environment(VereinZustand.self) private var zustand

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SeitenKopf(titel: "Verein") { Glocke() }
            ReiterWahl(
                optionen: VereinReiter.allCases.map { ($0, $0.label) },
                auswahl: Binding(get: { zustand.reiter }, set: { zustand.wechsle(zu: $0) })
            )
            VereinFuer()
        }
        .padding(.top, 2)
    }
}

/**
 * Die Zeile „Für“ unter den Reitern: „Ich“ und die vertretenen Mitglieder,
 * ab zwei Personen. Wie VereinFuer in Android und FuerZeile im Web.
 */
struct VereinFuer: View {
    @Environment(VereinZustand.self) private var zustand

    var body: some View {
        let liste = zustand.kandidaten
        if let ich = zustand.handeln.ich, liste.count > 1, let aktiv = zustand.fuerPerson {
            VStack(alignment: .leading, spacing: 8) {
                Text("Für").font(.subheadline).foregroundStyle(Farbe.ink2)
                Segmente(
                    beschriftung: "Für",
                    optionen: liste.map { ($0.id, IchLogik.fuerText(ich, $0), false) },
                    wert: Binding(get: { aktiv.id }, set: { zustand.waehle($0) }),
                    spalten: min(liste.count, 3),
                    hoehe: 40
                )
            }
        }
    }
}

/// Der Umschalter wie im Entwurf: graue Kapsel, das Gewaehlte weiss darauf.
struct ReiterWahl<Wert: Hashable>: View {
    let optionen: [(Wert, String)]
    @Binding var auswahl: Wert
    @Namespace private var raum

    var body: some View {
        HStack(spacing: 0) {
            ForEach(optionen, id: \.0) { wert, text in
                let an = wert == auswahl
                Button {
                    withAnimation(.snappy(duration: 0.25)) { auswahl = wert }
                } label: {
                    Text(text)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Farbe.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if an {
                                Capsule()
                                    .fill(Farbe.surf)
                                    .shadow(color: Farbe.ink.opacity(0.12), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "wahl", in: raum)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(an ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(4)
        .background(Farbe.chip, in: Capsule())
        .sensoryFeedback(.selection, trigger: auswahl)
    }
}
