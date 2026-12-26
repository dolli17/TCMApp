/**
 * Knoepfe in Bewegung (docs/design/bewegung.md, Abschnitt 2 und 5)
 *
 * Beim Druecken taucht der Knopf ein: 2 Punkt tiefer, insgesamt 4 Punkt
 * schmaler, Schatten nach innen. Beim Loslassen oder Wegziehen federt er
 * zurueck. Bewegt wird nur das Bild. Platz im Layout und Flaeche fuer Tipps
 * bleiben stehen, sonst ginge ein Tipp am Rand verloren.
 */

import SwiftUI

extension PrimitiveButtonStyle where Self == Eintauchend<Capsule> {
    /// Kapsel oder Kreis, siehe `Eintauchend`.
    static func eintauchend(
        auf grund: Color?, rand: CGFloat = 0, klein: Bool = false, haptik: Bool = true, gesperrtBlass: Bool = true,
        gehalten: Bool = false
    ) -> Self {
        Eintauchend(
            form: Capsule(), grund: grund, rand: rand, klein: klein, haptik: haptik, gesperrtBlass: gesperrtBlass, gehalten: gehalten
        )
    }
}

/**
 * Fuer echte Knoepfe. Zeilen, Karten, Verweise und Auswahl bleiben bei `.plain`.
 * Form und Grund zeichnet weiter das Label, der Stil muss sie nur kennen.
 *
 * Ein PrimitiveButtonStyle, weil nur er die Aktion sieht: Daran unterscheidet
 * `Knopfdruck` einen Tipp vom Wegziehen.
 */
struct Eintauchend<Form: Shape>: PrimitiveButtonStyle {
    let form: Form
    /// Darauf liegt der Schatten. Ohne Grund (nur Text oder Symbol) wird stattdessen der Inhalt etwas blasser.
    let grund: Color?
    /// Breite einer Linie, die den Knopf erst erkennbar macht: Der Schatten laesst sie frei.
    var rand: CGFloat = 0
    var klein = false
    /// Nur Haupt- und Zweitknoepfe, und nicht, wo die Aktion selbst schon einen Impuls gibt.
    var haptik = true
    /// Gesperrt halb durchscheinend wie bei `.plain`. Aus, wo das Label den Zustand selbst zeigt.
    var gesperrtBlass = true
    /// Bleibt nach dem Loslassen fast ganz unten, solange die Aktion laeuft (KnopfVorgang).
    var gehalten = false

    func makeBody(configuration: Configuration) -> some View {
        EintauchenderKnopf(stil: self, knopf: configuration)
    }
}

/// Schrift eines Knopfs nur aus Text, wie vom System: Akzentfarbe, gesperrt grau.
struct KnopfText: View {
    let text: String
    @Environment(\.isEnabled) private var aktiv

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).foregroundStyle(aktiv ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
    }
}

/// `druck` geben nur die Tests vor.
struct EintauchenderKnopf<Form: Shape>: View {
    let stil: Eintauchend<Form>
    let knopf: PrimitiveButtonStyleConfiguration
    @State var druck = Knopfdruck()
    @Environment(\.isEnabled) private var aktiv

    var body: some View {
        Button(role: knopf.role) {
            druck.ausgeloest()
            knopf.trigger()
        } label: {
            // Unveraendert weitergeben: iOS 18 wendet einen Modifier hier zweimal an.
            knopf.label
        }
        .buttonStyle(Druckbild(stil: stil, druck: druck, aktiv: aktiv))
        .id(druck.aufbau)
    }
}

/// Das Bild des Knopfs, in Ruhe genau das Label.
private struct Druckbild<Form: Shape>: ButtonStyle {
    let stil: Eintauchend<Form>
    let druck: Knopfdruck
    let aktiv: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(stil.gesperrtBlass && !aktiv ? 0.5 : 1)
            .modifier(Eingetaucht(
                form: stil.form, grund: stil.grund, rand: stil.rand, klein: stil.klein, unten: druck.unten, gehalten: stil.gehalten
            ))
            .contentShape(Tippflaeche())
            // Das `false` kommt auch, wenn Tab, Seite oder Blatt unter dem Finger wechseln (iOS 18 und 26): kein onDisappear noetig.
            .onChange(of: configuration.isPressed) { _, gedrueckt in
                druck.gemeldet(gedrueckt, gesperrt: !aktiv)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: druck.zaehler) { _, _ in stil.haptik }
    }
}

/// Bild eines Knopfs: `unten`, nach dem Loslassen noch `gehalten` oder in Ruhe.
struct Eingetaucht<Form: Shape>: ViewModifier {
    let form: Form
    let grund: Color?
    var rand: CGFloat = 0
    var klein = false
    let unten: Bool
    var gehalten = false
    @Environment(\.accessibilityReduceMotion) private var ruhig

    private var gedrueckt: Bool { unten || gehalten }

    func body(content: Content) -> some View {
        // Nur Zahlen in die Closure: Sie laeuft nicht auf dem MainActor.
        let tiefe = ruhig ? 0 : unten ? 1 : gehalten ? Knopfdruck.gehalten : 0
        let schmaler = tiefe * Knopfdruck.schmaler
        let tiefer = tiefe * (klein ? Knopfdruck.tieferKlein : Knopfdruck.tiefer)
        content
            .overlay {
                // Steht nur beim Druecken da und wird einmal gezeichnet; bewegt wird allein die Deckkraft.
                ZStack {
                    if gedrueckt, let grund { Innenschatten(form: form, grund: grund).padding(rand).transition(.opacity) }
                }
                .animation(blende, value: gedrueckt)
                // Faellt der Grund weg, zieht sich der Knopf gerade zusammen: Dann darf auch kein Rest ausblenden.
                .opacity(grund == nil ? 0 : 1)
                .animation(nil, value: grund == nil)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            // Die Animation gilt nur hier drin. Was sich im Label gleichzeitig aendert, springt nicht mit.
            // Nicht blasser, sonst faellt blaue Schrift auf Weiss unter 4,5 : 1.
            .animation(blende) { $0.opacity(gedrueckt && grund == nil ? 0.9 : 1) }
            .animation(gedrueckt ? .easeOut(duration: Knopfdruck.eintauchen) : Knopfdruck.feder) { bild in
                bild.visualEffect { knopf, lage in
                    // Feste Punkte statt Prozent, sonst schrumpfen breite Knoepfe zu stark.
                    knopf
                        .scaleEffect(1 - schmaler / max(lage.size.width, schmaler + 1))
                        .offset(y: tiefer)
                }
            }
    }

    private var blende: Animation {
        .easeOut(duration: ruhig ? Knopfdruck.blenden : gedrueckt ? Knopfdruck.eintauchen : 0.2)
    }
}

/// Schatten nach innen wie `inset 0 2px 5px` im Web, innerhalb der Form.
private struct Innenschatten<Form: Shape>: View {
    let form: Form
    let grund: Color
    @Environment(\.self) private var umgebung

    var body: some View {
        let staerke = grund.istHell(auf: Farbe.surf, in: umgebung) ? 0.16 : 0.28
        Canvas { bild, groesse in
            let flaeche = form.path(in: CGRect(origin: .zero, size: groesse))
            var ringsum = Path(CGRect(origin: .zero, size: groesse).insetBy(dx: -20, dy: -20))
            ringsum.addPath(flaeche)
            bild.clip(to: flaeche)
            bild.addFilter(.shadow(color: .black.opacity(staerke), radius: 2.5, y: 2, options: .shadowOnly))
            bild.fill(ringsum, with: .color(.black), style: FillStyle(eoFill: true))
        }
    }
}

/// Flaeche fuer Tipps: das ganze Rechteck in Ruhe, auch bei kleineren Knoepfen mindestens 44 x 44.
private struct Tippflaeche: Shape {
    func path(in lage: CGRect) -> Path {
        Path(lage.insetBy(dx: min(0, (lage.width - 44) / 2), dy: min(0, (lage.height - 44) / 2)))
    }
}

extension Color {
    /// Ob die Farbe, notfalls durchscheinend ueber `untergrund`, eine helle Flaeche ergibt.
    func istHell(auf untergrund: Color, in umgebung: EnvironmentValues) -> Bool {
        let oben = resolve(in: umgebung), unten = untergrund.resolve(in: umgebung)
        func gemischt(_ kanal: KeyPath<Color.Resolved, Float>) -> Float {
            oben[keyPath: kanal] * oben.opacity + unten[keyPath: kanal] * (1 - oben.opacity)
        }
        return 0.2126 * gemischt(\.linearRed) + 0.7152 * gemischt(\.linearGreen) + 0.0722 * gemischt(\.linearBlue) > 0.5
    }
}

/**
 * Wann der Knopf unten ist. Ohne Ansicht, damit die Tests die Zeit selbst stellen.
 *
 * In Scrollbereichen meldet SwiftUI den Druck erst nach 150 ms, damit Wischen
 * nichts ausloest. Einen kuerzeren Tipp meldet iOS 26 erst nach der Aktion und
 * sofort wieder als beendet, iOS 18 gar nicht. Deshalb zeigt dann die Aktion den
 * Druck. Ein getippter Knopf bleibt mindestens so lange unten, wie das
 * Eintauchen dauert; wer wegzieht, laesst sofort los.
 */
@MainActor @Observable
final class Knopfdruck {
    nonisolated static let schmaler: CGFloat = 4
    nonisolated static let tiefer: CGFloat = 2
    nonisolated static let tieferKlein: CGFloat = 1
    /// Solange die Aktion laeuft: drei Viertel der Tiefe, bei grossen Knoepfen also 1,5 Punkt.
    nonisolated static let gehalten: CGFloat = 0.75
    nonisolated static let eintauchen = 0.08
    nonisolated static let blenden = 0.12
    nonisolated static let feder = Animation.spring(duration: 0.42, bounce: 0.3)

    private(set) var unten = false
    /// Zaehlt jedes Druecken, fuer die Haptik.
    private(set) var zaehler = 0
    /// Aendert sich, wenn der Knopf einen neuen Button braucht, siehe `gemeldet`.
    private(set) var aufbau = 0

    @ObservationIgnored private var seit: ContinuousClock.Instant?
    @ObservationIgnored private var getippt = false
    /// Den Druck hat die Aktion gezeigt, iOS 26 meldet ihn gleich noch einmal.
    @ObservationIgnored private var nachmeldung = false
    /// Eine Sperre hat den Druck beendet. Wird der Knopf noch unter dem Finger frei, loest iOS 26 beim Loslassen aus.
    @ObservationIgnored private var unterbrochen = false
    /// Laeuft, solange ein kurzer Tipp noch zu Ende eintaucht.
    @ObservationIgnored private var nachlauf: Task<Void, Never>?

    /**
     * Was SwiftUI als `isPressed` meldet. Wird der Knopf im Scrollbereich
     * gesperrt, waehrend der Finger noch keine 150 ms liegt, kommt der Druck
     * danach trotzdem, sein Ende aber nie, und auch der naechste Druck bliebe
     * aus. Deshalb zaehlt er nicht, und ein neuer Button faengt von vorn an.
     */
    func gemeldet(_ gedrueckt: Bool, gesperrt: Bool) {
        if !gedrueckt {
            if #available(iOS 26, *) { unterbrochen = gesperrt && seit != nil && !getippt }
            hinauf()
        } else if gesperrt && !nachmeldung {
            aufbau += 1
        } else {
            hinunter()
        }
    }

    func hinunter(_ jetzt: ContinuousClock.Instant = .now) {
        if nachmeldung { getippt = true } else { zaehler += 1 }
        nachmeldung = false
        unterbrochen = false
        nachlauf?.cancel()
        nachlauf = nil
        seit = jetzt
        unten = true
    }

    func ausgeloest(_ jetzt: ContinuousClock.Instant = .now) {
        if seit != nil {
            getippt = true
        } else {
            // Der unterbrochene Druck hat seinen Impuls schon gegeben.
            nachmeldung = unterbrochen
            hinunter(jetzt)
            getippt = true
            hinauf(jetzt)
            nachmeldung = true
        }
    }

    func hinauf(_ jetzt: ContinuousClock.Instant = .now) {
        guard let seit else { return }
        let rest = .seconds(Self.eintauchen) - seit.duration(to: jetzt)
        self.seit = nil
        guard getippt, rest > .zero else { return loslassen() }
        getippt = false
        nachlauf = Task {
            try? await Task.sleep(for: rest)
            if !Task.isCancelled { loslassen() }
        }
    }

    private func loslassen() {
        nachlauf?.cancel()
        nachlauf = nil
        seit = nil
        getippt = false
        nachmeldung = false
        unten = false
    }
}
