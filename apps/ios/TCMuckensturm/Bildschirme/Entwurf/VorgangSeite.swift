/**
 * Der Grund eines Fehlers am Knopf (docs/design/bewegung.md, Abschnitt 4)
 *
 * Steht der Knopf im Inhalt, klappt der Grund darunter auf, und nur was folgt,
 * gleitet nach unten. In der festen Leiste klappt er darueber auf: Der Knopf
 * bleibt stehen, die Leiste waechst nach oben.
 */

import SwiftUI

/// Was gerade zu sehen ist. Ohne Beobachtung: Das Scrollen soll nichts neu zeichnen.
@MainActor
private final class Sicht {
    /// Bis ans Ende gescrollt. Passt alles auf den Bildschirm, zaehlt das nicht.
    var amEnde = false
    /// Hoehe von Knopf und Grund zusammen.
    var gruppe: CGFloat = 0
    var gleiten: Task<Void, Never>?
    /// Eine andere Seite liegt darueber. Dann nicht rollen: iOS 26 stuende danach am Anfang.
    var verlassen = false
    /// Nur der Tab hat gewechselt, die Seite steht in ihrem noch offen.
    var andererTab = false
}

/// Wo der Knopf steht. Gesetzt von `VorgangSeite`.
private struct Knopfplatz: EnvironmentKey {
    static let defaultValue = Knopfplatz()
    /// In der festen Leiste steht der Grund ueber dem Knopf, sonst darunter.
    var fest = false
    var sicht: Sicht?
}

extension EnvironmentValues {
    fileprivate var knopfplatz: Knopfplatz {
        get { self[Knopfplatz.self] }
        set { self[Knopfplatz.self] = newValue }
    }
}

private struct EingabeSteht: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Abgeschickt oder gespeichert: Ein `RahmenFeld` mit Cursor nimmt nichts mehr an, bleibt aber aktiv. Sonst ginge
    /// die Tastatur zu, und der Knopf fuehre nach unten.
    var eingabeSteht: Bool {
        get { self[EingabeSteht.self] }
        set { self[EingabeSteht.self] = newValue }
    }
}

extension View {
    /// Fuer die Eingaben neben dem Knopf, nicht fuer Schliessen und Zurueck. Die Anfrage traegt den Stand vom Tippen;
    /// was danach kaeme, waere mit der Seite weg.
    func eingabenStehen(_ an: Bool) -> some View { environment(\.eingabeSteht, an).disabled(an) }
}

/// Ein Knopf oder eine Gruppe mit dem Grund des letzten Fehlers. Gehoert in eine `VorgangSeite`.
struct MitGrund<Knoepfe: View>: View {
    let vorgang: Vorgang
    @ViewBuilder let knoepfe: Knoepfe
    @Environment(\.knopfplatz) private var platz
    @Environment(\.accessibilityReduceMotion) private var ruhig
    /// So weit ragt die Karte in den freien Abstand. Platz braucht sie keinen.
    private static var ueberstand: CGFloat { 8 }
    private static var blende: Animation { .easeOut(duration: Knopfdruck.blenden) }

    var body: some View {
        let grund = vorgang.fehler?.feld == nil ? vorgang.fehler?.text : nil
        let karte = Grundflaeche(ueberstand: Self.ueberstand)
        VStack(spacing: 0) {
            if platz.fest, let grund { zeile(grund) }
            knoepfe
                .modifier(ImBild { vorgang.knopfImBild = $0 })
                .modifier(ImBild(nurMitte: true) { vorgang.hakenImBild = $0 })
            if !platz.fest, let grund { zeile(grund) }
        }
        .background {
            karte.fill(Farbe.red.opacity(0.11))
                .background(Farbe.surf, in: karte)
                .animation(ruhig ? Self.blende : KnopfErgebnis.klappen(auf: grund != nil)) { $0.opacity(grund == nil ? 0 : 1) }
        }
        // Beim Aufklappen steht der Text schon ganz da. Sichtbar wird er nur, soweit die Karte reicht.
        .clipShape(karte)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { platz.sicht?.gruppe = $0 }
        // Die Karte ragt weiter hinaus, als dort frei ist.
        .padding(platz.fest ? .top : .bottom, grund == nil ? 0 : 6)
        .id(VorgangOrt.knopf)
    }

    private func zeile(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Farbe.redInk)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.top, platz.fest ? 4 : 10)
        .padding(.bottom, platz.fest ? 10 : 4)
        .transition(.asymmetric(insertion: ruhig ? .opacity.animation(Self.blende) : .opacity, removal: .opacity.animation(Self.blende)))
    }
}

/// Ragt ringsum in den freien Abstand, die Ecken laufen parallel zu denen des Knopfs.
private struct Grundflaeche: Shape {
    let ueberstand: CGFloat

    func path(in lage: CGRect) -> Path {
        RoundedRectangle(cornerRadius: 27 + ueberstand, style: .continuous).path(in: lage.insetBy(dx: -ueberstand, dy: -ueberstand))
    }
}

private enum VorgangOrt { case knopf, ende }

/**
 * Seite zum Scrollen, auf der ein Vorgang laeuft: mit fester Leiste unten
 * (`fuss`) oder mit dem Knopf im Inhalt (`MitGrund`). Sie ist das gemeinsame
 * Elternteil von allem, was der Grund verschiebt, und bewegt es deshalb
 * zusammen.
 */
struct VorgangSeite<Inhalt: View, Fuss: View>: View {
    let vorgang: Vorgang
    var fuss: Fuss?
    @ViewBuilder let inhalt: Inhalt

    @Environment(\.accessibilityReduceMotion) private var ruhig
    @Environment(\.dynamicTypeSize) private var schrift
    @Environment(\.scenePhase) private var szene
    /// Platz fuer die Leiste mit fuenf Zeilen Grund und fuer ein Feld.
    @ScaledMetric(relativeTo: .body) private var mindesthoehe: CGFloat = 260
    @State private var hoehe: CGFloat = 0
    @State private var sicht = Sicht()
    /// Vom roten Kreis an, bis `nachfuehren` fertig ist, ist unten Luft. Sonst stiesse die Seite an ihr Ende, bliebe stehen oder spraenge.
    @State private var luft = false

    /// Zu wenig Platz ueber der Tastatur oder sehr grosse Schrift: Der Knopf steht am Ende des Inhalts.
    /// Das steht vorher fest. Ein Fehler wechselt die Lage nie, sonst spraenge der Knopf und der Grund bliebe verdeckt.
    private var rolltMit: Bool {
        schrift.isAccessibilitySize || (hoehe > 0 && hoehe < mindesthoehe)
    }

    var body: some View {
        ScrollViewReader { leser in
            ScrollView {
                VStack(spacing: 0) {
                    inhalt
                    if let fuss, rolltMit { leiste(fuss) }
                    Color.clear.frame(height: 0).id(VorgangOrt.ende)
                }
                .onGeometryChange(for: Bool.self) { lage in
                    guard let sicht = lage.bounds(of: .scrollView) else { return false }
                    return sicht.minY > 1 && sicht.maxY > lage.size.height - 1
                } action: { neu in
                    // Einen Durchlauf spaeter: `nachfuehren` braucht noch den Stand, bevor der Grund aufging.
                    Task { sicht.amEnde = neu }
                }
                .padding(.bottom, luft ? hoehe : 0)
            }
            .environment(\.knopfplatz, Knopfplatz(sicht: sicht))
            .platzUnterFeld()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let fuss, !rolltMit { leiste(fuss).environment(\.knopfplatz, Knopfplatz(fest: true, sicht: sicht)) }
            }
            .background { Color.clear.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { hoehe = $0 } }
            // Hier und nicht am Knopf: Grund, Karte, Leiste und folgender Inhalt gleiten im selben Takt.
            .animation(takt, value: vorgang.fehler)
            // Mit der Tastatur abgeschickt, und der Knopf steht ausserhalb. Ein Finger kann dann nicht auf ihm liegen.
            .onChange(of: vorgang.lauf) {
                if vorgang.laeuft, !vorgang.knopfImBild { withAnimation(takt) { leser.scrollTo(VorgangOrt.knopf) } }
            }
            // Am Ende des roten Kreises, auch wenn derselbe Grund schon dasteht. Die Luft muss dann schon da sein.
            .onChange(of: vorgang.phase) { alt, neu in
                if neu == .gescheitert {
                    sicht.gleiten?.cancel()
                    luft = true
                } else if alt == .gescheitert {
                    nachfuehren(leser, neu == .ruhe ? vorgang.fehler : nil)
                }
            }
            // Verschwindet der alte Grund noch im roten Kreis, entscheidet erst dessen Ende.
            .onChange(of: vorgang.fehler) { _, neu in
                if neu == nil, vorgang.phase != .gescheitert { nachfuehren(leser, nil) }
            }
        }
        .beimSeitenwechsel { geht, tab in
            sicht.andererTab = tab
            vorgang.seiteGeht(geht, andererTab: tab)
        }
        // Dazwischen liegt `inactive`: Beim Wiederkommen fliegt die App da noch herein.
        .onChange(of: szene) { if szene != .inactive { vorgang.appRuht(szene == .background) } }
        .onAppear { sicht.verlassen = false }
        .onDisappear {
            sicht.verlassen = true
            sicht.andererTab ? vorgang.verdecke() : vorgang.vergiss()
        }
    }

    private var takt: Animation? {
        ruhig ? nil : KnopfErgebnis.klappen(auf: vorgang.fehler != nil)
    }

    private func leiste(_ fuss: Fuss) -> some View {
        FussFlaeche { MitGrund(vorgang: vorgang) { fuss } }
    }

    /// Einmal und so wenig wie noetig. Wer weitergescrollt hat, wird nicht zurueckgeholt.
    private func nachfuehren(_ leser: ScrollViewProxy, _ fehler: Fehlschlag?) {
        // Was bis eben zu sehen war. Erst nach dem Layout ist bekannt, wie hoch der Grund ist.
        let (amEnde, knopf) = (sicht.amEnde, vorgang.knopfImBild)
        sicht.gleiten?.cancel()
        luft = !sicht.verlassen && (amEnde || fehler != nil)
        guard luft else { return }
        sicht.gleiten = Task {
            if Task.isCancelled { return }
            withAnimation(takt) {
                if let feld = fehler?.feld {
                    leser.scrollTo(feld)
                } else if fehler != nil, sicht.gruppe > hoehe, amEnde || knopf {
                    // Zu gross fuer den Bildschirm: oben anfangen zu lesen, nicht am Ende.
                    leser.scrollTo(VorgangOrt.knopf, anchor: .top)
                } else if amEnde {
                    leser.scrollTo(VorgangOrt.ende, anchor: .bottom)
                } else if knopf {
                    leser.scrollTo(VorgangOrt.knopf)
                }
            }
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { luft = false }
        }
    }
}

/// Meldet, ob etwas davon im sichtbaren Teil des Scrollbereichs liegt.
private struct ImBild: ViewModifier {
    /// Dort steht der Haken.
    var nurMitte = false
    let melde: (Bool) -> Void

    func body(content: Content) -> some View {
        content.onGeometryChange(for: Bool.self) { lage in
            guard let sicht = lage.bounds(of: .scrollView) else { return true }
            let rand = nurMitte ? lage.size.height / 2 : 0
            return sicht.maxY > rand && sicht.minY < lage.size.height - rand
        } action: { melde($0) }
    }
}

extension View {
    /// Meldet, wann die Seite zu verschwinden beginnt (`true`) und wann sie wieder ganz da ist. Beim Wegwischen liegt
    /// dazwischen der Finger: `onDisappear` kommt erst, wenn sie weg ist. Dazu, ob sie nur hinter einem anderen Tab
    /// verschwindet: Wer sofort zurueckwechselt, hat bei `onDisappear` schon wieder denselben vorn.
    func beimSeitenwechsel(_ melde: @escaping (_ geht: Bool, _ andererTab: Bool) -> Void) -> some View {
        background { Seitenwechsel(melde: melde).frame(width: 0, height: 0).accessibilityHidden(true) }
    }
}

private struct Seitenwechsel: UIViewControllerRepresentable {
    let melde: (_ geht: Bool, _ andererTab: Bool) -> Void

    func makeUIViewController(context: Context) -> Waechter { Waechter() }
    func updateUIViewController(_ waechter: Waechter, context: Context) { waechter.melde = melde }

    final class Waechter: UIViewController {
        var melde: (Bool, Bool) -> Void = { _, _ in }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            let vorn = tabBarController?.selectedViewController
            melde(true, vorn != nil && !sequence(first: self, next: \.parent).contains { $0 === vorn })
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            melde(false, false)
        }
    }
}
