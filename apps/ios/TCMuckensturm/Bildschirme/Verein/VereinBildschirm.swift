/**
 * Verein (apps/mobile/app/(tabs)/verein/)
 *
 * Zwei Reiter, Getraenke und Veranstaltungen, unter dem grossen Kopf mit
 * Segment-Schalter; darueber gestapelt eine Veranstaltung im Detail, mit
 * Zurueck-Geste zur Liste. Der Tab oeffnet auf dem zuletzt gewaehlten
 * Reiter (gemerkt unter tcm-verein-reiter), beim ersten Mal auf den Getraenken.
 *
 * Der Getraenkekorb (GetraenkeZustand) liegt im VereinZustand, nicht im Bildschirm (U17): er
 * uebersteht Reiter- und Tab-Wechsel. Wer mit vollem Korb geht, bekommt eine
 * Erinnerung mit dem Weg zurueck. Bewusst nur im Speicher - HauptTabs haelt
 * den Zustand, mit dem Abmelden ist er weg, und der Naechste auf dem Geraet
 * erbt keinen Korb.
 */

import SwiftUI

@MainActor @Observable
final class VereinZustand {
    static let reiterSchluessel = "tcm-verein-reiter"

    var reiter: VereinReiter = VereinReiter(rawValue: UserDefaults.standard.string(forKey: reiterSchluessel) ?? "") ?? .getraenke {
        didSet { UserDefaults.standard.set(reiter.rawValue, forKey: Self.reiterSchluessel) }
    }

    /// Veranstaltungen im Detail, die oberste zuletzt.
    var pfad: [String] = []
    let getraenke = GetraenkeZustand()
    /// Text der Rueckfrage "Noch nicht eingetragen", solange sie offen ist.
    var erinnerung: String?

    var korbSumme: (stueck: Int, sorten: Int, betrag: Int) {
        let s = Getraenke.basketSummary(getraenke.karte, getraenke.korb)
        return (s.count, s.lines.count, s.totalCents)
    }

    /// Fuehrt ueber zuVerein dorthin (Home, Neuigkeiten, Glocke).
    func oeffne(_ ziel: VereinZiel) {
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
        }
    }

    /// Reiter wechseln; wer die Getraenke mit vollem Korb verlaesst, wird erinnert.
    func wechsle(zu neu: VereinReiter) {
        if reiter == .getraenke && neu != .getraenke { erinnereAnKorb() }
        reiter = neu
    }

    /// Der Korb bleibt; die Rueckfrage bietet nur den Weg zurueck an.
    func erinnereAnKorb() {
        let s = korbSumme
        erinnerung = s.stueck > 0 ? VereinLogik.erinnerung(stueck: s.stueck, betrag: s.betrag) : nil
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
            // Was beim Gehen noch unterwegs war, ist inzwischen vielleicht gebucht.
            .onChange(of: zustand.getraenke.korb) { if zustand.erinnerung != nil { zustand.erinnereAnKorb() } }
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
            .navigationTitle("Verein")
            .entwurfSeite()
            .navigationDestination(for: String.self) { id in
                // Fuehrt eine Mitteilung von einer Veranstaltung zur naechsten, beginnt die Seite neu.
                VeranstaltungBildschirm(id: id).id(id)
            }
            .zurueckWischen()
        }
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
        }
        .padding(.top, 2)
    }
}

/// Der Umschalter wie im Entwurf: graue Kapsel, das Gewaehlte weiss darauf.
struct ReiterWahl<Wert: Hashable>: View {
    let optionen: [(Wert, String)]
    @Binding var auswahl: Wert
    @Namespace private var raum

    var body: some View {
        ReiterBreiten {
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

/// Alle Reiter gleich breit. Wird es einem Text dabei zu eng, bekommt jeder seine Textbreite und gleich viel Luft dazu.
private struct ReiterBreiten: Layout {
    private static let luft: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(width: proposal.width ?? ideal.reduce(0) { $0 + $1.width }, height: ideal.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let anzahl = CGFloat(subviews.count)
        let ideal = subviews.map { $0.sizeThatFits(.unspecified).width }
        let gleich = bounds.width / anzahl
        let passt = ideal.allSatisfy { $0 + 2 * Self.luft <= gleich }
        let rest = (bounds.width - ideal.reduce(0, +)) / anzahl
        var x = bounds.minX
        for (reiter, text) in zip(subviews, ideal) {
            let breite = passt ? gleich : max(text + rest, 0)
            reiter.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: breite, height: bounds.height))
            x += breite
        }
    }
}
