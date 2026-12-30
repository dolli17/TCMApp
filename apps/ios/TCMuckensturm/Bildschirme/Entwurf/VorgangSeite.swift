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
    /// Sie beginnt zu verschwinden, mit allem, was darauf steht.
    var geht = false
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
    /// Aus fuer eine Zeile, die selbst schon eine Karte ist.
    var mitKarte = true
    @ViewBuilder let knoepfe: Knoepfe
    @Environment(\.knopfplatz) private var platz
    @Environment(\.accessibilityReduceMotion) private var ruhig
    /// So weit ragt die Karte in den freien Abstand. Platz braucht sie keinen.
    private static var ueberstand: CGFloat { 8 }

    var body: some View {
        let grund = vorgang.fehler?.feld == nil ? vorgang.fehler?.text : nil
        let karte = Grundflaeche(ueberstand: Self.ueberstand, ecke: mitKarte ? 27 + Self.ueberstand : 0)
        VStack(spacing: 0) {
            if platz.fest, let grund {
                GrundZeile(text: grund, fest: true, mitKarte: mitKarte).dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            knoepfe
                .modifier(ImBild(vorgang: vorgang))
            if !platz.fest, let grund { GrundZeile(text: grund, mitKarte: mitKarte) }
        }
        .background {
            karte.fill(Farbe.red.opacity(0.11))
                .background(Farbe.surf, in: karte)
                .animation(ruhig ? GrundZeile.blende : KnopfErgebnis.klappen(auf: grund != nil)) { $0.opacity(grund == nil || !mitKarte ? 0 : 1) }
        }
        // Beim Aufklappen steht der Text schon ganz da. Sichtbar wird er nur, soweit die Karte reicht.
        .clipShape(karte)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { platz.sicht?.gruppe = $0 }
        // Die Karte ragt weiter hinaus, als dort frei ist.
        .padding(platz.fest ? .top : .bottom, grund == nil ? 0 : 6)
        // Das Ziel zum Rollen. In einer Zeile steht es dahinter: Dort wechselt der Vorgang mit dem Tipp, der Knopf bleibt derselbe.
        .background { if !mitKarte { Color.clear.id(ObjectIdentifier(vorgang)) } }
        .id(mitKarte ? AnyHashable(ObjectIdentifier(vorgang)) : AnyHashable(0))
    }
}

private struct GrundZeile: View {
    let text: String
    /// Ueber dem Knopf statt darunter.
    var fest = false
    var mitKarte = true
    @Environment(\.accessibilityReduceMotion) private var ruhig
    static var blende: Animation { .easeOut(duration: Knopfdruck.blenden) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Farbe.redInk)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, mitKarte ? 8 : 0)
        .padding(.top, fest ? 4 : 10)
        .padding(.bottom, fest ? 10 : 4)
        .transition(.asymmetric(insertion: ruhig ? .opacity.animation(Self.blende) : .opacity, removal: .opacity.animation(Self.blende)))
    }
}

/// Ragt ringsum in den freien Abstand, die Ecken laufen parallel zu denen des Knopfs.
private struct Grundflaeche: Shape {
    let ueberstand: CGFloat
    let ecke: CGFloat

    func path(in lage: CGRect) -> Path {
        RoundedRectangle(cornerRadius: ecke, style: .continuous).path(in: lage.insetBy(dx: -ueberstand, dy: -ueberstand))
    }
}

private enum VorgangOrt { case ende }

/**
 * Seite zum Scrollen, auf der ein Vorgang laeuft: mit fester Leiste unten
 * (`fuss`) oder mit dem Knopf im Inhalt (`MitGrund`). Sie ist das gemeinsame
 * Elternteil von allem, was der Grund verschiebt, und bewegt es deshalb
 * zusammen.
 */
struct VorgangSeite<Inhalt: View, Fuss: View>: View {
    let vorgang: Vorgang
    /// Ein zweiter Knopf mit eigenem Vorgang, der mit `MitGrund` im Inhalt steht.
    var imInhalt: Vorgang?
    /// Der Vorgang eines ✓ im Kopf: Sein Grund steht immer fest unten. Dazu gehoert `vorgangImKopf` am Blatt.
    var imKopf: Vorgang?
    /// Der Inhalt sind die Abschnitte einer `List`. Ihre Eingaben stehen, solange ein Vorgang gesperrt ist.
    var alsListe = false
    /// Die Leiste waechst mit der Schrift nicht mit und bleibt deshalb auch bei sehr grosser stehen.
    var fussBleibt = false
    var fuss: Fuss?
    @ViewBuilder let inhalt: Inhalt

    @Environment(\.dynamicTypeSize) private var schrift
    /// Platz fuer die Leiste mit fuenf Zeilen Grund und fuer ein Feld.
    @ScaledMetric(relativeTo: .body) private var mindesthoehe: CGFloat = 260
    @State private var hoehe: CGFloat = 0
    @State private var sicht = Sicht()
    /// Vom roten Kreis an, bis `nachfuehren` fertig ist, ist unten Luft. Sonst stiesse die Seite an ihr Ende, bliebe stehen oder spraenge.
    @State private var luft = false

    /// Zu wenig Platz ueber der Tastatur oder sehr grosse Schrift: Der Knopf steht am Ende des Inhalts.
    /// Das steht vorher fest. Ein Fehler wechselt die Lage nie, sonst spraenge der Knopf und der Grund bliebe verdeckt.
    private var rolltMit: Bool {
        !fussBleibt && (schrift.isAccessibilitySize || (hoehe > 0 && hoehe < mindesthoehe))
    }

    var body: some View {
        ScrollViewReader { leser in
            rollbereich
            .environment(\.knopfplatz, Knopfplatz(sicht: sicht))
            .platzUnterFeld()
            .grundUnten(vorgang, imInhalt, imKopf)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let fuss, !rolltMit { leiste(fuss).environment(\.knopfplatz, Knopfplatz(fest: true, sicht: sicht)) }
            }
            .background { Color.clear.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { hoehe = $0 } }
            .modifier(Begleitung(vorgang: vorgang, leser: leser, sicht: sicht, hoehe: hoehe, luft: $luft))
            .modifier(Begleitung(vorgang: imInhalt, leser: leser, sicht: sicht, hoehe: hoehe, luft: $luft))
        }
    }

    @ViewBuilder private var rollbereich: some View {
        if alsListe {
            List {
                inhalt.eingabenStehen([vorgang, imInhalt, imKopf].contains { $0?.gesperrt == true })
                if let fuss, rolltMit {
                    Section { MitGrund(vorgang: vorgang) { fuss } }
                        .listRowInsets(EdgeInsets(top: 8, leading: Entwurf.rand, bottom: 8, trailing: Entwurf.rand))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .gruppenListe()
        } else {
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
        }
    }

    private func leiste(_ fuss: Fuss) -> some View {
        FussFlaeche { MitGrund(vorgang: vorgang) { fuss } }
    }
}

/// Bewegt die Seite mit einem Vorgang und sagt ihm, was mit ihr geschieht.
private struct Begleitung: ViewModifier {
    let vorgang: Vorgang?
    let leser: ScrollViewProxy
    let sicht: Sicht
    let hoehe: CGFloat
    @Binding var luft: Bool
    @Environment(\.accessibilityReduceMotion) private var ruhig

    func body(content: Content) -> some View {
        if let vorgang { begleitet(content, vorgang) } else { content }
    }

    private func begleitet(_ content: Content, _ vorgang: Vorgang) -> some View {
        content
            // Hier und nicht am Knopf: Grund, Karte, Leiste und folgender Inhalt gleiten im selben Takt.
            .animation(takt(vorgang), value: vorgang.fehler)
            // Mit der Tastatur abgeschickt, und der Knopf steht ausserhalb. Ein Finger kann dann nicht auf ihm liegen.
            .onChange(of: vorgang.lauf) {
                if vorgang.laeuft, !vorgang.knopfImBild { withAnimation(takt(vorgang)) { leser.scrollTo(ObjectIdentifier(vorgang)) } }
            }
            // Am Ende des roten Kreises, auch wenn derselbe Grund schon dasteht. Die Luft muss dann schon da sein.
            .onChange(of: vorgang.phase) { alt, neu in
                if neu == .gescheitert {
                    sicht.gleiten?.cancel()
                    luft = true
                } else if alt == .gescheitert {
                    nachfuehren(vorgang, neu == .ruhe ? vorgang.fehler : nil)
                }
            }
            // Verschwindet der alte Grund noch im roten Kreis, entscheidet erst dessen Ende. `sofort` hat keinen.
            .onChange(of: vorgang.fehler) { _, neu in
                if neu?.sofort ?? true, vorgang.phase != .gescheitert { nachfuehren(vorgang, neu) }
            }
            .modifier(Seitenlauf(vorgang: vorgang, sicht: sicht))
    }

    private func takt(_ vorgang: Vorgang) -> Animation? {
        ruhig ? nil : KnopfErgebnis.klappen(auf: vorgang.fehler != nil)
    }

    /// Einmal und so wenig wie noetig. Wer weitergescrollt hat, wird nicht zurueckgeholt.
    private func nachfuehren(_ vorgang: Vorgang, _ fehler: Fehlschlag?) {
        // Was bis eben zu sehen war. Erst nach dem Layout ist bekannt, wie hoch der Grund ist.
        let (amEnde, knopf) = (sicht.amEnde, vorgang.knopfImBild)
        sicht.gleiten?.cancel()
        luft = !sicht.verlassen && (amEnde || fehler != nil)
        guard luft else { return }
        sicht.gleiten = Task {
            if Task.isCancelled { return }
            withAnimation(takt(vorgang)) {
                if let feld = fehler?.feld {
                    leser.scrollTo(feld)
                } else if fehler != nil, sicht.gruppe > hoehe, amEnde || knopf {
                    // Zu gross fuer den Bildschirm: oben anfangen zu lesen, nicht am Ende.
                    leser.scrollTo(ObjectIdentifier(vorgang), anchor: .top)
                } else if amEnde {
                    leser.scrollTo(VorgangOrt.ende, anchor: .bottom)
                } else if knopf {
                    leser.scrollTo(ObjectIdentifier(vorgang))
                }
            }
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { luft = false }
        }
    }
}

/// Sagt einem Vorgang, wann seine Seite geht und wann die App ruht.
private struct Seitenlauf: ViewModifier {
    let vorgang: Vorgang
    let sicht: Sicht
    /// Der Vorgang ueberdauert seine Seite wie einen Tabwechsel.
    var bleibt = false
    @Environment(\.scenePhase) private var szene

    func body(content: Content) -> some View {
        content
            .beimSeitenwechsel { geht, tab in
                (sicht.geht, sicht.andererTab) = (geht, tab)
                vorgang.seiteGeht(geht, andererTab: tab)
            }
            // Dazwischen liegt `inactive`: Beim Wiederkommen fliegt die App da noch herein.
            .onChange(of: szene) { if szene != .inactive { vorgang.appRuht(szene == .background) } }
            .onAppear {
                sicht.verlassen = false
                // Ein Vorgang, der laenger lebt als seine Seite, hoerte sonst nicht, dass die App wieder da ist.
                if szene != .background { vorgang.appRuht(false) }
            }
            .onDisappear {
                sicht.verlassen = true
                bleibt || sicht.andererTab ? vorgang.verdecke() : vorgang.vergiss()
            }
    }
}

private struct ImKopf: ViewModifier {
    let vorgang: Vorgang
    @State private var sicht = Sicht()

    func body(content: Content) -> some View { content.modifier(Seitenlauf(vorgang: vorgang, sicht: sicht)) }
}

private struct Schwebend: ViewModifier {
    let vorgang: Vorgang
    @State private var sicht = Sicht()
    @Environment(\.accessibilityReduceMotion) private var ruhig

    func body(content: Content) -> some View {
        content
            .environment(\.knopfplatz, Knopfplatz(fest: true))
            .animation(ruhig ? nil : KnopfErgebnis.klappen(auf: vorgang.fehler != nil), value: vorgang.fehler)
            .modifier(Seitenlauf(vorgang: vorgang, sicht: sicht, bleibt: true))
    }
}

/// Meldet dem Vorgang, ob etwas vom Knopf und ob seine Mitte, wo der Haken steht, im sichtbaren Teil des Scrollbereichs liegt.
private struct ImBild: ViewModifier {
    let vorgang: Vorgang
    @Environment(\.knopfplatz) private var platz
    @Namespace private var ich
    @State private var gemessen = [true, true]

    func body(content: Content) -> some View {
        content.onGeometryChange(for: [Bool].self) { lage in
            guard let sicht = lage.bounds(of: .scrollView) else { return [true, true] }
            return [0, lage.size.height / 2].map { sicht.maxY > $0 && sicht.minY < lage.size.height - $0 }
        } action: {
            gemessen = $0
            melde($0)
        }
        .onAppear {
            vorgang.knopfVon = ich
            melde(gemessen)
        }
        // Eine Liste nimmt weggerollte Zeilen heraus, und dann misst niemand mehr. Geht die ganze Seite, gilt das Letzte.
        // Wechselt der Knopf nur zwischen Leiste und Inhalt, misst dort schon der naechste.
        .onDisappear { if vorgang.knopfVon == AnyHashable(ich), platz.sicht?.geht != true { melde([false, false]) } }
    }

    private func melde(_ da: [Bool]) { (vorgang.knopfImBild, vorgang.hakenImBild) = (da[0], da[1]) }
}

extension View {
    /// Fuer einen ✓ in der Kopfleiste, am `NavigationStack` des Blatts: Der Vorgang gehoert zum ganzen Blatt, auch wenn man
    /// waehrenddessen von einer Unterseite zurueckgeht.
    func vorgangImKopf(_ vorgang: Vorgang) -> some View { modifier(ImKopf(vorgang: vorgang)) }

    /// Fuer eine Leiste mit `MitGrund`, die ohne `VorgangSeite` ueber dem Inhalt schwebt. Der Vorgang gehoert nicht zur Seite,
    /// sondern zu ihrem Zustand: Was unterwegs kam, steht beim Wiederkommen da.
    func vorgangSchwebt(_ vorgang: Vorgang) -> some View { modifier(Schwebend(vorgang: vorgang)) }

    /// Der Grund, der nicht am Knopf steht, fest unten und ueber der Tastatur.
    func grundUnten(_ vorgaenge: Vorgang?...) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if let grund = vorgaenge.lazy.compactMap({ $0?.feldfehler(Fehlschlag.unten) }).first {
                // Noch groesser deckte er ein halbhohes Blatt ganz zu.
                FussFlaeche { GrundZeile(text: grund) }.dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
        }
    }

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
