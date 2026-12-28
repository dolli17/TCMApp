/**
 * Bausteine des Entwurfs "hell und luftig" (Claude-Design-Artefakt).
 *
 * Die Bildschirme stehen auf Weiss, ohne native Navigationsleiste: der Kopf
 * (gross der Titel, rechts runde Knoepfe) gehoert zum Inhalt. Nur die
 * Tab-Leiste unten bleibt die native von iOS. Gruppen sind weisse Karten mit
 * duennem Rand, Eingaben Felder mit dem Namen darin, die Hauptaktion ein
 * grosser runder Knopf unten.
 */

import SwiftUI

enum Entwurf {
    /// Der blaue Verlauf der Geldkarten im Entwurf: #2879AD -> #4D9BD0 -> #8CC6F0.
    static let verlauf = LinearGradient(
        colors: [
            Color(red: 0x28 / 255, green: 0x79 / 255, blue: 0xAD / 255),
            Color(red: 0x4D / 255, green: 0x9B / 255, blue: 0xD0 / 255),
            Color(red: 0x8C / 255, green: 0xC4 / 255, blue: 0xE8 / 255),
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    /// Seitenrand der Bildschirme (16 Punkt wie im Entwurf).
    static let rand: CGFloat = 16
    /// Radius der Karten.
    static let karte: CGFloat = 20
}

// MARK: - Kopf

/// Grosser Seitenkopf: klein darueber eine Zeile (Kicker), gross der Titel, darunter grau eine Unterzeile, rechts Knoepfe.
struct SeitenKopf<Rechts: View>: View {
    var kicker: String?
    let titel: String
    var unterzeile: String?
    @ViewBuilder var rechts: Rechts

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let kicker {
                    Text(kicker)
                        .font(.footnote.weight(.bold))
                        .tracking(0.8)
                        .textCase(.uppercase)
                        .foregroundStyle(Farbe.ink2)
                }
                Text(titel)
                    .font(.system(size: 34, weight: .heavy))
                    .tracking(-0.8)
                    .foregroundStyle(Farbe.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                if let unterzeile {
                    Text(unterzeile).font(.subheadline).foregroundStyle(Farbe.ink2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) { rechts }
        }
        .padding(.horizontal, 4)
    }
}

extension SeitenKopf where Rechts == EmptyView {
    init(kicker: String? = nil, titel: String, unterzeile: String? = nil) {
        self.init(kicker: kicker, titel: titel, unterzeile: unterzeile) { EmptyView() }
    }
}

/// Runder grauer Knopf (Zurueck, Schliessen, Kalender, Teilen).
struct RunderKnopf: View {
    let symbol: String
    let label: String
    var groesse: CGFloat = 40
    var farbe: Color = Farbe.ink
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            Image(systemName: symbol)
                .font(.system(size: groesse * 0.45, weight: .semibold))
                .foregroundStyle(farbe)
                .frame(width: groesse, height: groesse)
                .background(Farbe.chip, in: Circle())
        }
        .buttonStyle(.eintauchend(auf: Farbe.chip, klein: true, haptik: false))
        .accessibilityLabel(label)
    }
}

/// Kopf einer Unterseite: links rund "Zurueck", mittig der Titel, rechts Platz fuer eine Aktion.
struct ZurueckKopf<Rechts: View>: View {
    @Environment(\.dismiss) private var dismiss
    var titel: String = ""
    var symbol = "chevron.left"
    var label = "Zurück"
    var aktion: (() -> Void)?
    @ViewBuilder var rechts: Rechts
    @State private var rechtsBreite: CGFloat = 0

    var body: some View {
        ZStack {
            Text(titel)
                .font(.headline)
                .foregroundStyle(Farbe.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, max(40, rechtsBreite) + 8)
                .accessibilityAddTraits(.isHeader)
            HStack {
                RunderKnopf(symbol: symbol, label: label) { (aktion ?? { dismiss() })() }
                Spacer()
                rechts
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rechtsBreite = $0 }
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, Entwurf.rand)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }
}

extension ZurueckKopf where Rechts == EmptyView {
    init(titel: String = "", symbol: String = "chevron.left", label: String = "Zurück", aktion: (() -> Void)? = nil) {
        self.init(titel: titel, symbol: symbol, label: label, aktion: aktion) { EmptyView() }
    }
}

/// Kopf eines Abschnitts: 21 Punkt fett, daneben grau ein Zusatz, rechts blau ein Verweis.
struct AbschnittKopf: View {
    let titel: String
    var zusatz: String?
    var verweis: String?
    /// Der Zusatz rechts statt direkt neben dem Titel (Spiele).
    var zusatzRechts = false
    var aktion: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(titel)
                .font(.system(size: 21, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(Farbe.ink)
                .accessibilityAddTraits(.isHeader)
            if let zusatz, !zusatzRechts {
                Text(zusatz).font(.subheadline.weight(.medium)).foregroundStyle(Farbe.ink2)
            }
            Spacer(minLength: 8)
            if let zusatz, zusatzRechts {
                Text(zusatz).font(.system(size: 15)).foregroundStyle(Farbe.ink2)
            }
            if let verweis, let aktion {
                Button(verweis, action: aktion)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Farbe.blueInk)
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// Kleiner Kopf: 13 Punkt fett in Grossbuchstaben, daneben "· Zusatz".
struct KleinKopf: View {
    let titel: String
    var zusatz: String?
    var rechts: String?
    var aktion: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(titel)
                .font(.footnote.weight(.bold))
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundStyle(Farbe.ink2)
                .accessibilityAddTraits(.isHeader)
            if let zusatz {
                Text("· \(zusatz)").font(.footnote).foregroundStyle(Farbe.ink2)
            }
            Spacer(minLength: 8)
            if let rechts, let aktion {
                Button(rechts, action: aktion).font(.subheadline.weight(.semibold)).foregroundStyle(Farbe.blueInk).buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Flaechen

/// Weisse Karte mit duennem Rand.
struct Karte<Inhalt: View>: View {
    var innen: CGFloat = 0
    var radius: CGFloat = Entwurf.karte
    @ViewBuilder var inhalt: Inhalt

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { inhalt }
            .padding(innen)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Farbe.surf, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
    }
}

/// Graue Flaeche (Hinweise, leere Zustaende).
struct GrauFlaeche<Inhalt: View>: View {
    var radius: CGFloat = 18
    @ViewBuilder var inhalt: Inhalt

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { inhalt }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Farbe.chip, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Linie zwischen Zeilen, links eingerueckt.
struct Trenner: View {
    var einzug: CGFloat = 16

    var body: some View {
        Rectangle().fill(Farbe.line).frame(height: 1).padding(.leading, einzug)
    }
}

/// Zeile einer Karte: Symbol, Titel, grau rechts ein Wert, dann Pfeil oder Extern-Symbol.
struct SymbolZeile: View {
    enum Ende { case pfeil, extern, keins }
    let symbol: String
    let titel: String
    var neben: String?
    var farbe: Color = Farbe.ink
    var ende: Ende = .pfeil

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 19))
                .foregroundStyle(farbe)
                .frame(width: 24)
                .accessibilityHidden(true)
            let name = Text(titel).font(.body).foregroundStyle(farbe)
            if let neben {
                let wert = Text(neben).font(.subheadline).foregroundStyle(Farbe.ink2)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        name.fixedSize()
                        Spacer(minLength: 12)
                        wert.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        name
                        wert
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 10)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                name.frame(maxWidth: .infinity, alignment: .leading)
            }
            switch ende {
            case .pfeil: Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Farbe.muted).accessibilityHidden(true)
            case .extern: Image(systemName: "arrow.up.right.square").font(.subheadline).foregroundStyle(Farbe.muted).accessibilityHidden(true)
            case .keins: EmptyView()
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

// MARK: - Pillen und Marken

/// Kleine runde Marke: frei gruen, rot, blau, grau.
struct Pille: View {
    enum Ton { case gruen, rot, blau, grau, gold }
    let text: String
    var ton: Ton = .grau
    var punkt = false

    var body: some View {
        HStack(spacing: 5) {
            if punkt { Circle().fill(vorne).frame(width: 6, height: 6) }
            Text(text)
        }
        .font(.footnote.weight(.bold))
        .foregroundStyle(vorne)
        .lineLimit(1)
        .padding(.horizontal, 11)
        .frame(minHeight: 26)
        .background(hinten, in: Capsule())
    }

    private var vorne: Color {
        switch ton {
        case .gruen: Farbe.greenInk
        case .rot: Farbe.redInk
        case .blau: Farbe.blueInk
        case .grau: Farbe.ink2
        case .gold: Farbe.onGold
        }
    }

    private var hinten: Color {
        switch ton {
        case .gruen: Farbe.green.opacity(0.14)
        case .rot: Farbe.red.opacity(0.12)
        case .blau: Farbe.blueSoft
        case .grau: Farbe.chip
        case .gold: Farbe.gold
        }
    }
}

// MARK: - Eingaben

// Nur fuer Formulare mit fester Aktionsleiste. Nach einem Wechsel der
// Tastatur steht die tatsaechlich nutzbare Hoehe fest.
extension View {
    func aktivesFeldZeigen(_ feld: String?) -> some View {
        ScrollViewReader { leser in
            self
                .onChange(of: feld) { _, neu in
                    if let neu { leser.scrollTo(neu, anchor: .center) }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidChangeFrameNotification)) { _ in
                    if let feld { leser.scrollTo(feld, anchor: .center) }
                }
        }
    }
}

extension View {
    /// Mit Tastatur rollt iOS nur die Textzeile ins Bild; der Abstand holt den ganzen Kasten samt Ring mit.
    func platzUnterFeld() -> some View {
        safeAreaPadding(.bottom, 12)
    }
}

/// Sagt einen Feldfehler an: einmal je Versuch, auch wenn derselbe Fehler schon am Feld steht.
@MainActor
enum FehlerAnsage {
    /// Austauschbar, damit Tests mithoeren koennen.
    static var senden: (String) -> Void = { UIAccessibility.post(notification: .announcement, argument: $0) }
    /// Waehrend ein Blatt schliesst: Mit Vorrang, sonst redet VoiceOver mit der neuen Seite darueber hinweg.
    static var beimWechsel: (String) -> Void = {
        UIAccessibility.post(notification: .announcement, argument: NSAttributedString(
            string: $0, attributes: [.accessibilitySpeechAnnouncementPriority: UIAccessibilityPriority.high]
        ))
    }
}

extension View {
    /// Fuer Hinweiszeilen: angesagt beim Erscheinen und bei jedem weiteren Versuch, solange die Zeile steht. Nach dem Verlassen der Seite bleibt es still.
    func sagtAn(_ text: String, versuch: Int) -> some View {
        onAppear { FehlerAnsage.senden(text) }
            .onChange(of: versuch) { FehlerAnsage.senden(text) }
    }

    /// Fuer Formulare mit Fehlern an den Feldern: jeder Versuch wird angesagt, solange das Formular steht.
    func sagtFeldfehlerAn(_ text: String?, versuch: Int) -> some View {
        onChange(of: versuch) { if let text { FehlerAnsage.senden(text) } }
    }
}

extension String {
    /// Kuerzt auf UTF-16-Einheiten, wie die Pruefungen zaehlen. Fuer `count` ist ein Emoji nur ein Zeichen.
    func gekuerzt(auf max: Int) -> String {
        var rest = max
        return String(prefix { rest -= $0.utf16.count; return rest >= 0 })
    }
}

/// Bewegung der Eingabefelder (docs/design/bewegung.md, Abschnitt 1). Unter "Bewegung reduzieren" wird nur ueberblendet.
private enum FeldBewegung {
    static func name(ruhig: Bool) -> Animation {
        ruhig ? .linear(duration: 0.12) : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.2)
    }

    static func rand(ruhig: Bool) -> Animation {
        ruhig ? .linear(duration: 0.12) : .easeOut(duration: 0.16)
    }

    static let platzhalter = Animation.easeOut(duration: 0.12)
}

/// Rand eines Eingabefelds: aktiv blau mit Ring, bei einem Fehler rot. Der Ring liegt aussen und braucht keinen Platz.
private struct FeldRand: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var ruhig
    let aktiv: Bool
    let ruhe: Color
    let fehler: Bool

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(fehler ? Farbe.red : aktiv ? Farbe.blue : ruhe, lineWidth: 1)
                    .animation(FeldBewegung.rand(ruhig: ruhig), value: aktiv)
                    .allowsHitTesting(false)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(Farbe.blueSoft, lineWidth: 3)
                    .padding(-3)
                    .opacity(aktiv ? 1 : 0)
                    .animation(FeldBewegung.name(ruhig: ruhig), value: aktiv)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func feldRand(aktiv: Bool, ruhe: Color = .clear, fehler: Bool = false) -> some View {
        modifier(FeldRand(aktiv: aktiv, ruhe: ruhe, fehler: fehler))
    }
}

/// Der Name im Feld: 0 gross in der Mitte, 1 klein oben. Groesse und Lage haengen an derselben Zahl und laufen deshalb gemeinsam.
private struct GleitName: View, Animatable {
    let text: String
    let ruhig: Bool
    nonisolated var oben: CGFloat
    @ScaledMetric(relativeTo: .body) private var gross: CGFloat = 17
    @ScaledMetric(relativeTo: .caption) private var klein: CGFloat = 12

    init(text: String, oben: Bool, ruhig: Bool) {
        self.text = text
        self.ruhig = ruhig
        self.oben = oben ? 1 : 0
    }

    nonisolated var animatableData: CGFloat {
        get { oben }
        set { oben = newValue }
    }

    var body: some View {
        if ruhig {
            ZStack {
                name(bei: 0).opacity(1 - oben)
                name(bei: 1).opacity(oben)
            }
        } else {
            name(bei: oben)
        }
    }

    private func name(bei anteil: CGFloat) -> some View {
        NameLage(oben: anteil) {
            Text(text).font(.system(size: gross + (klein - gross) * anteil))
        }
    }
}

private struct NameLage: Layout {
    let oben: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let platz = ProposedViewSize(width: bounds.width, height: nil)
        for s in subviews {
            let mitte = (bounds.height - s.sizeThatFits(platz).height) / 2
            s.place(at: CGPoint(x: bounds.minX, y: bounds.minY + mitte * (1 - oben)), proposal: platz)
        }
    }
}

/**
 * Das Eingabefeld der App: weiss mit Rand (Formulare) oder grau ohne Rand
 * (Anmeldung, Blaetter). Leer steht der Name gross im Feld; beim Antippen
 * gleitet er klein nach oben, leer verlassen wieder zurueck. Der Kasten ist
 * dabei immer gleich hoch. Beispiele stehen als `hinweis` unter dem Feld,
 * nicht als Platzhalter darin. Gesperrt grau mit Schloss.
 */
struct RahmenFeld: View {
    enum Stil { case rahmen, grau }
    let label: String
    @Binding var text: String
    var stil: Stil = .rahmen
    var geheim = false
    var gesperrt = false
    var fehler: String?
    var inhaltsTyp: UITextContentType?
    var tastatur: UIKeyboardType = .default
    var gross: TextInputAutocapitalization = .sentences
    /// Mehrzeilig: so viele Zeilen hoch, waechst mit dem Text.
    var zeilen: ClosedRange<Int>?
    /// Was VoiceOver als Namen liest, wenn der sichtbare allein nicht reicht.
    var bedienName: String?
    /// Ein Satz direkt unter dem Feld, wie die Beschreibung am Feld im Web.
    var hinweis: String?
    /// Autokorrektur aus, auch ohne inhaltsTyp - etwa fuer Namen, die nicht im Woerterbuch stehen.
    var ohneAutokorrektur = false

    @State private var zeigen = false
    /// Waehrend das Auge das Feld austauscht, ist kurz keins aktiv: Name und Rand bleiben stehen.
    @State private var tausch: Task<Void, Never>?
    @FocusState private var imFeld: Bool
    @Environment(\.accessibilityReduceMotion) private var ruhig
    @Environment(\.isEnabled) private var bedienbar
    @Environment(\.eingabeSteht) private var steht
    /// Gesperrt Getipptes, fuer einen Augenblick. Nur ein neuer Wert schreibt das Feld neu, sonst bliebe es darin stehen.
    @State private var verworfen: String?

    private var aktiv: Bool { (imFeld || tausch != nil) && !gesperrt }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                inhalt.environment(\.isEnabled, bedienbar || steht && imFeld)
                if gesperrt {
                    Image(systemName: "lock").font(.footnote).foregroundStyle(Farbe.muted).accessibilityHidden(true)
                } else if geheim {
                    PasswortSchalter(sichtbar: Binding(get: { zeigen }, set: { umschalten($0) }))
                }
            }
            .padding(.leading, rand)
            .padding(.trailing, geheim && !gesperrt ? 4 : rand)
            .frame(minHeight: stil == .grau ? 56 : 58)
            .background {
                // Ein Tipp irgendwo in den Kasten setzt den Cursor, auch auf den grossen Namen.
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(gesperrt || stil == .grau ? Farbe.chip : Farbe.surf)
                    .onTapGesture { if bedienbar && !gesperrt { imFeld = true } }
                    .accessibilityHidden(true)
            }
            .feldRand(aktiv: aktiv, ruhe: stil == .grau || gesperrt ? .clear : Farbe.rahmen, fehler: fehler != nil && !gesperrt)
            // Rueckt die Seite beim Antippen mit (Anmeldung), wandern Name und Rand mit dem Kasten statt nach eigener Kurve.
            .geometryGroup()
            if let hinweis {
                Text(hinweis)
                    .font(.footnote)
                    .foregroundStyle(Farbe.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(hinweis.replacingOccurrences(of: "z. B.", with: "zum Beispiel"))
                    .padding(.horizontal, 4)
            }
            if let fehler {
                Text(fehler)
                    .font(.footnote)
                    .foregroundStyle(Farbe.redInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var rand: CGFloat { stil == .grau ? 16 : 14 }

    /// Ein gesperrter Wert laesst sich nicht im Feld verschieben; er bricht um, statt abgeschnitten zu werden.
    private var bricht: Bool { zeilen != nil || gesperrt }

    /// Beide Namen halten unsichtbar ihren Platz frei; darum ist der Kasten leer, aktiv und gefuellt gleich hoch.
    private var inhalt: some View {
        ZStack(alignment: .topLeading) {
            Text(label).font(.body).hidden()
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).hidden()
                if !bricht {
                    // Bei grosser Schrift wird das Systemfeld erst beim Schreiben ein, zwei Punkte hoeher. Die Zeile gibt darum die Hoehe vor.
                    Text(verbatim: " ").font(.body).padding(.vertical, 1)
                        .frame(maxWidth: .infinity)
                        .hidden()
                        .overlay { eingabe }
                } else {
                    eingabe
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            // Nur der Wechsel des Fokus bewegt den Namen: vorbelegt oder automatisch ausgefuellt steht er sofort oben.
            GleitName(text: label, oben: aktiv || gesperrt || !text.isEmpty, ruhig: ruhig)
                .foregroundStyle(aktiv ? Farbe.blueInk : text.isEmpty && !gesperrt ? Farbe.muted : Farbe.ink2)
                .animation(FeldBewegung.name(ruhig: ruhig), value: aktiv)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
    }

    /// SwiftUI schreibt schon beim Antippen denselben Text zurueck. Die Formulare nehmen beim Schreiben ihren Fehler weg; er soll aber bis zur Korrektur stehen.
    private var geschrieben: Binding<String> {
        Binding(get: { verworfen ?? text }, set: {
            if $0 == text { return }
            guard steht else { return text = $0 }
            verworfen = $0
            Task { verworfen = nil }
        })
    }

    private var eingabe: some View {
        Group {
            if geheim && !zeigen {
                SecureField("", text: geschrieben)
            } else if let zeilen {
                TextField("", text: geschrieben, axis: .vertical).lineLimit(zeilen)
            } else if bricht {
                TextField("", text: geschrieben, axis: .vertical)
            } else {
                TextField("", text: geschrieben)
            }
        }
        .font(.body)
        .foregroundStyle(gesperrt ? Farbe.ink2 : Farbe.ink)
        .disabled(gesperrt)
        .textContentType(inhaltsTyp)
        .keyboardType(tastatur)
        .textInputAutocapitalization(gross)
        .autocorrectionDisabled(ohneAutokorrektur || inhaltsTyp != nil || geheim)
        .focused($imFeld)
        .accessibilityLabel(bedienName ?? label)
    }

    /// Das Feld wird dabei ausgetauscht; ohne neuen Fokus ginge die Tastatur mitten im Tippen zu.
    private func umschalten(_ neu: Bool) {
        let warAktiv = aktiv
        tausch?.cancel()
        zeigen = neu
        guard warAktiv else { return }
        tausch = Task {
            imFeld = true
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { tausch = nil }
        }
    }
}

/// Kurze Felder nebeneinander (PLZ und Ort); bei den grossen Schriften untereinander, sonst braeche der Name mitten im Wort.
struct FeldReihe<Inhalt: View>: View {
    @Environment(\.dynamicTypeSize) private var schrift
    @ViewBuilder var inhalt: Inhalt

    var body: some View {
        let layout = schrift.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        layout { inhalt }
    }
}

/// Die Eingabe eines Suchfelds: der Platzhalter bleibt und blendet beim Antippen aus, statt hochzugleiten.
struct SuchEingabe: View {
    @Binding var text: String
    let platzhalter: String
    let bedienName: String

    @FocusState private var imFeld: Bool
    @Environment(\.dynamicTypeSize) private var schrift
    @Environment(\.isEnabled) private var bedienbar
    @Environment(\.eingabeSteht) private var steht

    var body: some View {
        // Der Platzhalter haelt seinen Platz auch unsichtbar, damit das Feld gleich hoch bleibt.
        ZStack(alignment: .leading) {
            Text(platzhalter)
                .foregroundStyle(Farbe.muted)
                .lineLimit(schrift.isAccessibilitySize ? nil : 1)
                .opacity(text.isEmpty && !imFeld ? 1 : 0)
                .animation(FeldBewegung.platzhalter, value: imFeld)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            TextField("", text: $text)
                .autocorrectionDisabled()
                .focused($imFeld)
                .environment(\.isEnabled, bedienbar || steht && imFeld)
                .accessibilityLabel(bedienName)
        }
        // Auch ein Tipp neben die Textzeile, etwa auf den umbrochenen Platzhalter, setzt den Cursor.
        .background { Color.clear.contentShape(Rectangle()).onTapGesture { imFeld = true }.accessibilityHidden(true) }
    }
}

/// Auswahl als gleich breite Felder (weiblich / maennlich / divers): gewaehlt hellblau mit blauem Rand.
struct WahlFelder: View {
    let optionen: [(wert: String, text: String)]
    @Binding var auswahl: String

    var body: some View {
        HStack(spacing: 8) {
            ForEach(optionen, id: \.wert) { o in
                let an = o.wert == auswahl
                Button { auswahl = o.wert } label: {
                    Text(o.text)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(an ? Farbe.blueInk : Farbe.ink)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(an ? Farbe.blueSoft : Farbe.surf, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(an ? Farbe.blue : Farbe.line2, lineWidth: an ? 2 : 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(an ? .isSelected : [])
            }
        }
    }
}

/// Auswahl als runde Kapseln (Kategorie, Art): gewaehlt hellblau mit blauem Rand.
struct WahlKapseln: View {
    let optionen: [(wert: String, text: String)]
    @Binding var auswahl: String

    var body: some View {
        FlussLayout(abstand: 8) {
            ForEach(optionen, id: \.wert) { o in
                let an = o.wert == auswahl
                Button { auswahl = o.wert } label: {
                    Text(o.text)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(an ? Farbe.blueInk : Farbe.ink)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .background(an ? Farbe.blueSoft : Farbe.surf, in: Capsule())
                        .overlay(Capsule().strokeBorder(an ? Farbe.blue : Farbe.line2, lineWidth: an ? 2 : 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(an ? .isSelected : [])
            }
        }
    }
}

/// Einfacher Fluss: Elemente nebeneinander, bei Bedarf in die naechste Zeile.
struct FlussLayout: Layout {
    var abstand: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let breite = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, zeile: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let g = s.sizeThatFits(.unspecified)
            if x > 0 && x + g.width > breite { x = 0; y += zeile + abstand; zeile = 0 }
            x += g.width + abstand
            maxX = max(maxX, x - abstand)
            zeile = max(zeile, g.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + zeile)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, zeile: CGFloat = 0
        for s in subviews {
            let g = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + g.width > bounds.maxX { x = bounds.minX; y += zeile + abstand; zeile = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(g))
            x += g.width + abstand
            zeile = max(zeile, g.height)
        }
    }
}

// MARK: - Knoepfe

/// Grosser runder Knopf, 54 Punkt hoch: blau (haupt), hellblau (zweit), nur Text, rot.
struct GrossKnopf: View {
    @Environment(\.accessibilityReduceMotion) private var ruhig
    enum Stil { case haupt, zweit, text, rot }
    let titel: String
    var stil: Stil = .haupt
    var laeuft = false
    var gesperrt = false
    /// Nach der Aktion: der Knopf wird zur Bestaetigung (Haken und Text, Animationen).
    var erledigt: Erledigt?
    /// Laedt mit Balken und meldet Fehler am Knopf (KnopfVorgang), statt des Ladekreises von `laeuft`.
    var vorgang: Vorgang?
    let aktion: () -> Void

    var body: some View {
        if let vorgang {
            VorgangKnopf(
                titel: titel, vorne: vorne, hinten: hinten, getoent: stil == .zweit, gesperrt: gesperrt, federt: stil != .rot,
                vorgang: vorgang, aktion: aktion
            )
        } else {
            schlicht
        }
    }

    private var schlicht: some View {
        Button(action: aktion) {
            ZStack {
                if let erledigt {
                    ErledigtInhalt(erledigt: erledigt)
                } else {
                    HStack(spacing: 8) {
                        if laeuft { ProgressView().tint(vorne) }
                        Text(titel).font(.system(size: 17, weight: .bold))
                    }
                    // Gesperrt grau mit grauer Schrift, damit der Text lesbar bleibt.
                    .foregroundStyle(gesperrt && !laeuft ? Farbe.muted : vorne)
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(erledigt?.hinten ?? (gesperrt && !laeuft ? Farbe.chip : hinten), in: Capsule())
            .animation(ruhig ? nil : .easeOut(duration: 0.25), value: erledigt)
            .nachgeben(bei: erledigt)
        }
        .buttonStyle(.eintauchend(auf: stil == .text ? nil : hinten, haptik: stil != .text, gesperrtBlass: false))
        .disabled(gesperrt || laeuft || erledigt != nil)
        .sensoryFeedback(.success, trigger: erledigt) { _, neu in neu?.stil == .gruen || neu?.stil == .gelb }
    }

    private var vorne: Color {
        switch stil {
        case .haupt, .rot: Farbe.onBrand
        case .zweit, .text: Farbe.blueInk
        }
    }

    private var hinten: Color {
        switch stil {
        case .haupt: Farbe.blue
        case .zweit: Farbe.blueSoft
        case .text: .clear
        case .rot: Farbe.red
        }
    }
}

extension View {
    /// Unten fest eine weisse Leiste mit Linie oben, darin die Hauptaktion. Mit Vorgang: `VorgangSeite`.
    func fussLeiste<Inhalt: View>(@ViewBuilder _ inhalt: () -> Inhalt) -> some View {
        platzUnterFeld().safeAreaInset(edge: .bottom, spacing: 0) { FussFlaeche(inhalt: inhalt) }
    }

    /// Bildschirm im Entwurf: weisser Grund, ohne native Navigationsleiste.
    func entwurfSeite() -> some View {
        background(Farbe.bg.ignoresSafeArea())
            .statusleisteFrei()
            .toolbar(.hidden, for: .navigationBar)
    }
}

/// Die weisse Leiste selbst.
struct FussFlaeche<Inhalt: View>: View {
    @ViewBuilder let inhalt: Inhalt

    var body: some View {
        VStack(spacing: 6) { inhalt }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(Farbe.bg)
            .overlay(alignment: .top) { Rectangle().fill(Farbe.line).frame(height: 1) }
    }
}

extension View {
    /// Gescrollter Inhalt verschwindet am oberen Rand, statt unter Uhr und Akku durchzulaufen (das machte sonst die Navigationsleiste).
    func statusleisteFrei() -> some View {
        overlay(alignment: .top) {
            Color.clear.frame(height: 0).background(Farbe.bg, ignoresSafeAreaEdges: .top)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// Runder Namenskreis wie im Entwurf: "Du" gelb mit Rand, andere hellblau, freie Plaetze gestrichelt.
struct NamensKreis: View {
    enum Art { case du, andere, frei }
    var text: String = ""
    var art: Art = .andere
    var groesse: CGFloat = 30

    var body: some View {
        Group {
            switch art {
            case .du:
                Text("Du")
                    .foregroundStyle(Farbe.goldInk)
                    .frame(width: groesse, height: groesse)
                    .background(Farbe.goldSoft, in: Circle())
                    .overlay(Circle().strokeBorder(Farbe.gold, lineWidth: 2))
            case .andere:
                Text(text)
                    .foregroundStyle(Farbe.blueInk)
                    .frame(width: groesse, height: groesse)
                    .background(Farbe.blueSoft, in: Circle())
            case .frei:
                Circle()
                    .strokeBorder(Farbe.blue.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .frame(width: groesse, height: groesse)
            }
        }
        .font(.system(size: groesse * 0.4, weight: .bold))
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// Leerer Zustand als Karte: Symbol im hellblauen Kreis, fetter Satz, grauer Text, hellblauer Knopf.
struct LeerKarte: View {
    let symbol: String
    let titel: String
    var text: String?
    var knopf: String?
    var aktion: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 20))
                .foregroundStyle(Farbe.blueInk)
                .frame(width: 48, height: 48)
                .background(Farbe.blueSoft, in: Circle())
                .accessibilityHidden(true)
                .padding(.bottom, 4)
            Text(titel).font(.system(size: 18, weight: .bold)).foregroundStyle(Farbe.ink).multilineTextAlignment(.center)
            if let text {
                Text(text).font(.system(size: 15)).foregroundStyle(Farbe.ink2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let knopf, let aktion {
                Button(action: aktion) {
                    Text(knopf)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Farbe.blueInk)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 40)
                        .background(Farbe.blueSoft, in: Capsule())
                }
                .buttonStyle(.eintauchend(auf: Farbe.blueSoft, klein: true))
                .padding(.top, 6)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 26)
        .frame(maxWidth: .infinity)
        .background(Farbe.surf, in: RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
    }
}

/**
 * Ein Feld, das beim Antippen den System-Waehler zeigt: Kalender, Uhrzeit
 * oder Raeder. Frueher lag ein fast durchsichtiger DatePicker ueber dem Feld;
 * der nahm unter iOS 26 keine Tipps mehr an (TCM-113). Jetzt ist das Feld ein
 * Knopf. Jede Aenderung gilt sofort, "Fertig" uebernimmt auch den Wert, mit
 * dem der Waehler aufgeht.
 */
struct WaehlerFeld<Inhalt: View>: View {
    enum Art { case kalender, uhrzeit, raeder }

    let label: String
    let wert: String
    @Binding var datum: Date
    var art: Art = .kalender
    var bereich: ClosedRange<Date> = .distantPast ... .distantFuture
    /// Wie das Feld aussieht; die Flaeche nimmt den Tipp an.
    @ViewBuilder let inhalt: Inhalt

    @State private var offen = false
    @State private var auswahl = Date()

    var body: some View {
        Button {
            auswahl = min(max(datum, bereich.lowerBound), bereich.upperBound)
            offen = true
        } label: {
            inhalt.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(wert)
        .popover(isPresented: $offen) {
            VStack(spacing: 4) {
                waehler
                Button("Fertig") {
                    datum = auswahl
                    offen = false
                }
                .font(.system(size: 17, weight: .semibold))
                .tint(Farbe.blueInk)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(12)
            .frame(width: 344)
            .presentationCompactAdaptation(.popover)
        }
    }

    @ViewBuilder private var waehler: some View {
        let roh = DatePicker(
            label,
            selection: Binding(get: { auswahl }, set: { auswahl = $0; datum = $0 }),
            in: bereich,
            displayedComponents: art == .uhrzeit ? .hourAndMinute : .date
        )
        .labelsHidden()
        .tint(Farbe.blue)
        .environment(\.locale, Locale(identifier: "de_DE"))
        .environment(\.calendar, Zeit.berlin)
        .environment(\.timeZone, Zeit.berlinZone)
        if art == .kalender { roh.datePickerStyle(.graphical) } else { roh.datePickerStyle(.wheel) }
    }
}
