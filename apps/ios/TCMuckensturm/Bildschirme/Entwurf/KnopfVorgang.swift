/**
 * Ein Knopf laedt und meldet Fehler (docs/design/bewegung.md, Abschnitt 3 und 5)
 *
 * `Vorgang` ist die eine Stelle fuer alles, was zu einem Versuch gehoert:
 * Sperre, Balken, roter Kreis, Grund, Ansage und Haptik. Der Knopf und die
 * Seite zeichnen nur, was darin steht. Darum gibt es je Ergebnis genau eine
 * Rueckmeldung, auch wenn SwiftUI die Ansicht dazwischen neu aufbaut.
 */

import SwiftUI

/// Warum es nicht geklappt hat und was das fuer einen zweiten Versuch heisst.
struct Fehlschlag: Equatable {
    let text: String
    /// Das Feld, an dem der Grund steht. Ohne Feld klappt er am Knopf auf.
    var feld: String?
    /// Noch einmal schadet nicht: Der Knopf heisst "Erneut versuchen".
    var wiederholbar = false
    /// Hat nichts mit der Eingabe zu tun und gilt deshalb auch, wenn sie inzwischen anders ist.
    var ohneAntwort = false
}

/// Haptik fuer das Ergebnis eines Vorgangs.
@MainActor
enum ErgebnisHaptik {
    /// Austauschbar, damit Tests mitzaehlen koennen.
    static var senden: (UINotificationFeedbackGenerator.FeedbackType) -> Void = {
        UINotificationFeedbackGenerator().notificationOccurred($0)
    }
}

/**
 * Ein Knopf (oder eine Gruppe) und sein laufender Versuch.
 *
 *     guard let lauf = vorgang.starte() else { return }
 *     Task {
 *         if let absage = await senden() { vorgang.gescheitert(lauf, …) }
 *         else if vorgang.gelungen(lauf, meldung: …) { weiter() }
 *     }
 *
 * `starte` sperrt noch im selben Moment, nicht erst im Task. Eine Antwort, die
 * nach `vergiss` oder einem neuen Versuch kommt, veraendert nichts mehr. Eine
 * weitere Phase, etwa fuer den Erfolg, kommt in `Phase` dazu.
 */
@MainActor @Observable
final class Vorgang {
    enum Phase {
        case ruhe
        /// Unterwegs, aber noch kein Balken: Eine schnelle Antwort soll nicht flackern.
        case gestartet
        case laden
        /// Der Balken laeuft voll. Der Knopf ist schon wieder frei.
        case gelungen
        /// Roter Kreis. Der Knopf ist schon wieder frei.
        case gescheitert
    }

    /// Zeit und Warten. Die Tests stellen beides selbst.
    struct Uhr {
        var jetzt: () -> ContinuousClock.Instant = { .now }
        var warte: (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    }

    nonisolated static let balkenAb = Duration.milliseconds(300)
    nonisolated static let kreis = Duration.milliseconds(220)
    /// Vom roten Kreis zurueck zum Knopf.
    nonisolated static let zurueck = Duration.milliseconds(320)
    nonisolated static let voll = Duration.milliseconds(180)

    private(set) var phase = Phase.ruhe
    /// Steht am Knopf oder am Feld: bis zum Erfolg, zur Korrektur, zum Verlassen oder zum naechsten Fehler.
    private(set) var fehler: Fehlschlag?
    /// Das Feld des letzten Fehlers. Steht schon im roten Kreis fest, bevor der Grund dort erscheint.
    @ObservationIgnored private(set) var fehlerfeld: String?
    /// Zaehlt die Versuche. Eine Antwort gehoert zu genau einem.
    private(set) var lauf = 0

    /// Das Bild des Knopfs. Beginnt ein Versuch, waehrend es sich noch bewegt, ist es ein neues: So endet die Bewegung sofort.
    private(set) var bild = 0

    @ObservationIgnored private var bewegtBis: ContinuousClock.Instant?
    @ObservationIgnored private var balkenSeit: ContinuousClock.Instant?
    /// Seit wann der Balken steht oder voll laeuft.
    @ObservationIgnored private var balkenBis: ContinuousClock.Instant?
    /// Die Eingabe hat sich geaendert, seit sie abgeschickt wurde.
    @ObservationIgnored private var ueberholt = false
    @ObservationIgnored private var danach: Task<Void, Never>?
    @ObservationIgnored private let uhr: Uhr

    init(uhr: Uhr = Uhr()) { self.uhr = uhr }

    /// Gesperrt: Es laeuft noch ein Versuch.
    var laeuft: Bool { phase == .gestartet || phase == .laden }

    /// Beginnt einen Versuch; nil, solange noch einer laeuft.
    func starte() -> Int? {
        guard !laeuft else { return nil }
        lauf += 1
        if let bewegtBis, uhr.jetzt() < bewegtBis { bild += 1 }
        ueberholt = false
        fehlerfeld = nil
        (balkenSeit, balkenBis) = (nil, nil)
        phase = .gestartet
        nach(Self.balkenAb) {
            $0.balkenSeit = $0.uhr.jetzt()
            $0.phase = .laden
            FehlerAnsage.senden("Wird geladen")
        }
        return lauf
    }

    /// Ob die Antwort auf diesen Versuch noch zaehlt. Nach jedem weiteren `await` erneut fragen.
    func gilt(_ lauf: Int) -> Bool { laeuft && lauf == self.lauf }

    /// `meldung` ist fuer VoiceOver. false: Die Antwort zaehlt nicht mehr, also auch nichts schliessen oder wechseln.
    func gelungen(_ lauf: Int, meldung: String) -> Bool {
        guard gilt(lauf) else { return false }
        fehler = nil
        if phase == .laden {
            balkenBis = uhr.jetzt()
            phase = .gelungen
            nach(Self.voll) { $0.phase = .ruhe }
        } else {
            ruhe()
        }
        ErgebnisHaptik.senden(.success)
        FehlerAnsage.senden(meldung)
        return true
    }

    func gescheitert(_ lauf: Int, _ neu: Fehlschlag) {
        guard gilt(lauf) else { return }
        // Die Absage gilt einer Eingabe, die nicht mehr dasteht.
        if ueberholt && !neu.ohneAntwort {
            fehler = nil
            return ruhe()
        }
        fehlerfeld = neu.feld
        balkenBis = uhr.jetzt()
        bewegtBis = uhr.jetzt() + Self.kreis + Self.zurueck
        phase = .gescheitert
        nach(Self.kreis) {
            $0.phase = .ruhe
            $0.fehler = $0.ueberholt && !neu.ohneAntwort ? nil : neu
        }
        ErgebnisHaptik.senden(.error)
        FehlerAnsage.senden(neu.text)
    }

    /// Wer korrigiert, braucht den alten Grund nicht mehr. Waehrend eines Versuchs bleibt sein Platz stehen.
    func eingabeGeaendert() {
        ueberholt = true
        if !laeuft { fehler = nil }
    }

    /// Seite verlassen oder von vorn begonnen: Was noch kommt, zeigt nichts mehr.
    func vergiss() {
        lauf += 1
        fehler = nil
        ruhe()
    }

    func feldfehler(_ feld: String) -> String? { fehler?.feld == feld ? fehler?.text : nil }

    private func ruhe() {
        danach?.cancel()
        danach = nil
        phase = .ruhe
    }

    private func nach(_ dauer: Duration, _ schritt: @escaping @MainActor (Vorgang) -> Void) {
        danach?.cancel()
        danach = Task { [weak self, uhr] in
            await uhr.warte(dauer)
            if !Task.isCancelled, let self { schritt(self) }
        }
    }

    // MARK: Balken

    var zeigtBalken: Bool { phase != .ruhe && phase != .gestartet && balkenSeit != nil }

    /// Nur aus der Zeit: Nach einem Neuaufbau laeuft der Balken dort weiter, wo er war.
    var anteil: Double {
        guard let balkenSeit else { return 0 }
        let jetzt = uhr.jetzt()
        let geschaetzt = Self.anteil(nach: balkenSeit.duration(to: balkenBis ?? jetzt))
        guard phase == .gelungen, let balkenBis else { return geschaetzt }
        return geschaetzt + (1 - geschaetzt) * min(1, balkenBis.duration(to: jetzt) / Self.voll)
    }

    /// Schnell voran, dann immer langsamer: Wie lange es dauert, weiss niemand.
    nonisolated static func anteil(nach dauer: Duration) -> Double {
        0.04 + 0.88 * (1 - exp(-(dauer / .seconds(1.4))))
    }
}

// MARK: - Bild

/// Knopf mit Vorgang. Platz und Trefferflaeche bleiben immer gleich, nur die sichtbare Form veraendert sich.
struct VorgangKnopf: View {
    let titel: String
    let vorne: Color
    let hinten: Color
    /// Helle Flaeche mit farbiger Schrift: Der Balken toent sie nur, sonst reicht der Kontrast nicht.
    var getoent = false
    var gesperrt = false
    let vorgang: Vorgang
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            VorgangBild(
                titel: titel, wiederholen: vorgang.fehler?.wiederholbar == true,
                vorne: gesperrt ? Farbe.muted : vorne, hinten: gesperrt ? Farbe.chip : hinten,
                getoent: getoent, vorgang: vorgang
            )
            .id(vorgang.bild)
            .transition(.identity)
        }
        // Der Schatten hat die Form der ganzen Kapsel und gehoert deshalb nicht um den Kreis.
        .buttonStyle(.eintauchend(auf: vorgang.phase == .gescheitert ? nil : hinten, gesperrtBlass: false, gehalten: vorgang.laeuft))
        .disabled(gesperrt || vorgang.laeuft)
    }
}

private struct VorgangBild: View {
    let titel: String
    let wiederholen: Bool
    let vorne: Color
    let hinten: Color
    let getoent: Bool
    let vorgang: Vorgang
    @Environment(\.accessibilityReduceMotion) private var ruhig

    private var rot: Bool { vorgang.phase == .gescheitert }

    var body: some View {
        ZStack {
            // Nur die Einladung zum Wiederholen richtet sich nach der Breite. Umbrechen darf allein der eigene Name.
            ViewThatFits(in: .horizontal) {
                if wiederholen {
                    HStack(spacing: 8) { Image(systemName: "arrow.clockwise").accessibilityHidden(true); Text("Erneut versuchen") }
                    Text("Erneut versuchen")
                    Text("Noch einmal")
                }
                Text(titel).multilineTextAlignment(.center)
            }
            .id(wiederholen ? nil : titel)
            .transition(.asymmetric(
                insertion: .opacity.animation(.easeOut(duration: 0.12).delay(0.08)),
                removal: .opacity.animation(.easeOut(duration: 0.08))
            ))
            // Durchsichtig statt ausgeblendet: So behaelt der Knopf auch im roten Kreis seinen Namen.
            .foregroundStyle(rot ? .clear : vorne)
            // Zurueck erst, wenn die Form breit genug und wieder blau ist: nie Wortteile, nie Schrift auf Rot.
            .animation(rot ? .easeOut(duration: 0.08) : .easeOut(duration: 0.12).delay(ruhig ? 0 : 0.16), value: rot)
            Image(systemName: "exclamationmark")
                .font(.title2.weight(.bold))
                .foregroundStyle(Farbe.onBrand)
                .accessibilityHidden(true)
                .opacity(rot ? 1 : 0)
                .animation(.easeOut(duration: 0.06).delay(rot ? 0.08 : 0), value: rot)
        }
        .font(.headline.weight(.bold))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 54)
        .background {
            flaeche
                .clipShape(Zusammengezogen(enge: rot && !ruhig ? 1 : 0))
                .animation(rot ? KnopfErgebnis.schwung(0.22) : KnopfErgebnis.weich(0.32), value: rot)
        }
    }

    private var flaeche: some View {
        ZStack {
            hinten
            if vorgang.zeigtBalken {
                // Bei Erfolg und Fehler verdeckt oder beendet ihn das Ergebnis, er blendet nur ein.
                balken.transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.12)), removal: .identity))
            }
            Farbe.red
                .opacity(rot ? 1 : 0)
                .animation(.easeOut(duration: ruhig ? 0.12 : rot ? 0.16 : 0.12), value: rot)
        }
    }

    private var balken: some View {
        TimelineView(.animation(paused: rot)) { _ in
            ZStack {
                if !getoent { Color.black.opacity(0.3) }
                (getoent ? vorne.opacity(0.08) : hinten).scaleEffect(x: vorgang.anteil, anchor: .leading)
            }
        }
    }
}

/// Bei 0 die ganze Kapsel, bei 1 ein Kreis in der Mitte.
struct Zusammengezogen: Shape {
    var enge: CGFloat

    var animatableData: CGFloat {
        get { enge }
        set { enge = newValue }
    }

    func path(in lage: CGRect) -> Path {
        Capsule().path(in: lage.insetBy(dx: max(0, lage.width - lage.height) / 2 * enge, dy: 0))
    }
}

enum KnopfErgebnis {
    static func weich(_ dauer: Double) -> Animation { .timingCurve(0.2, 0.8, 0.2, 1, duration: dauer) }
    static func schwung(_ dauer: Double) -> Animation { .timingCurve(0.65, 0, 0.25, 1, duration: dauer) }
    static func klappen(auf: Bool) -> Animation { auf ? weich(0.32) : schwung(0.2) }
}
