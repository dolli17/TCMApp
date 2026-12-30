/**
 * Ein Knopf laedt und meldet Fehler (docs/design/bewegung.md, Abschnitt 3 und 5)
 *
 * `Vorgang` ist die eine Stelle fuer alles, was zu einem Versuch gehoert:
 * Sperre, Balken, Kreis, Grund, Ansage, Haptik und der Wechsel nach dem Haken.
 * Der Knopf und die Seite zeichnen nur, was darin steht. Darum gibt es je
 * Ergebnis genau eine Rueckmeldung, auch wenn SwiftUI die Ansicht dazwischen
 * neu aufbaut.
 */

import SwiftUI

/// Warum es nicht geklappt hat und was das fuer einen zweiten Versuch heisst.
struct Fehlschlag: Equatable {
    let text: String
    /// Das Feld, an dem der Grund steht. Ohne Feld klappt er am Knopf auf.
    var feld: String?
    /// Statt eines Felds: fest unten auf der `VorgangSeite`, weil der Knopf nicht im Bild ist.
    static let unten = "unten"
    /// Noch einmal schadet nicht: Der Knopf heisst "Erneut versuchen".
    var wiederholbar = false
    /// Hat nichts mit der Eingabe zu tun und gilt deshalb auch, wenn sie inzwischen anders ist.
    var ohneAntwort = false
    /// Der Grund kommt ohne den roten Kreis davor: Ein Teil hat geklappt, oder der Knopf tut danach etwas anderes.
    var sofort = false
    /// Der naechste Tipp taete etwas anderes als der letzte: Er zaehlt erst, wenn der Grund zu lesen war.
    var erstLesen = false

    /// Es kann trotzdem geklappt haben: was zuerst zu pruefen ist. `imBlatt`: Dafuer muss es erst zu.
    static func ohneAntwort(_ vielleicht: String, imBlatt: Bool = true) -> String {
        "Keine Antwort erhalten. " + erstNeuLaden(vielleicht, imBlatt: imBlatt)
    }

    static func erstNeuLaden(_ grund: String, imBlatt: Bool = true) -> String {
        "\(grund) \(imBlatt ? "Schließe das Blatt, lade" : "Lade") neu und sieh zuerst nach."
    }
}

/// Wie ein bestaetigter Erfolg auf der Seite dahinter ankommt.
struct Haken: Equatable {
    /// Er stand im Bild. Wer schon im Kreis geht oder den Knopf wegrollt, hat ihn verpasst.
    let gesehen: Bool
    /// Die Seite ist noch offen. Sonst kann inzwischen dieselbe neu offen sein, und die bleibt.
    let schliesst: Bool

    /// Was die Leiste auf der Seite dahinter zeigt. Hat der Haken es schon gesagt, wird es nur vorgelesen.
    @MainActor func leiste(_ text: String) -> String? {
        guard gesehen else { return text }
        FehlerAnsage.beimWechsel(text)
        return nil
    }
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
 *         else { vorgang.gelungen(lauf) { haken in … } }
 *     }
 *
 * `starte` sperrt noch im selben Moment, nicht erst im Task. Eine Antwort, die
 * nach `vergiss` oder einem neuen Versuch kommt, veraendert am Knopf nichts mehr.
 *
 * Bestaetigter Erfolg und Wechsel sind zweierlei: Dazwischen stehen Kreis und
 * Haken, der Knopf bleibt gesperrt, und weggehen darf man sofort.
 */
@MainActor @Observable
final class Vorgang {
    enum Phase {
        case ruhe
        /// Unterwegs, aber noch kein Balken: Eine schnelle Antwort soll nicht flackern.
        case gestartet
        case laden
        /// Bestaetigt: Der Knopf wird zum gruenen Kreis.
        case kreis
        /// Der Haken zeichnet sich und bleibt stehen, bis die Seite weg ist.
        case haken
        /// Roter Kreis. Der Knopf ist schon wieder frei.
        case gescheitert
    }

    /// Zeit und Warten. Die Tests stellen beides selbst.
    struct Uhr {
        var jetzt: () -> ContinuousClock.Instant = { .now }
        var warte: (Duration) async -> Void = { try? await Task.sleep(for: $0) }
        /// "Bewegung reduzieren": Der Haken steht dann sofort da.
        var ruhig: @MainActor () -> Bool = { UIAccessibility.isReduceMotionEnabled }
    }

    nonisolated static let balkenAb = Duration.milliseconds(300)
    nonisolated static let roterKreis = Duration.milliseconds(220)
    /// Vom roten Kreis zurueck zum Knopf.
    nonisolated static let zurueck = Duration.milliseconds(320)
    nonisolated static let voll = Duration.milliseconds(180)
    nonisolated static let gruenerKreis = Duration.milliseconds(340)
    /// Vom bestaetigten Erfolg bis zum Wechsel: der Kreis und 240 ms fuer den Haken.
    nonisolated static let bisZumWechsel = Duration.milliseconds(580)
    /// So lange klappt der Grund am Knopf auf. Bei "Bewegung reduzieren" blendet er nur ein.
    nonisolated static let aufklappen = Duration.milliseconds(320)
    nonisolated static let einblenden = Duration.seconds(Knopfdruck.blenden)
    /// So lange steht ein Grund danach da, den man vor dem naechsten Tipp gelesen haben muss.
    nonisolated static let lesezeit = Duration.milliseconds(400)

    private(set) var phase = Phase.ruhe
    /// Steht am Knopf oder am Feld: bis zum Erfolg, zur Korrektur, zum Verlassen oder zum naechsten Fehler.
    private(set) var fehler: Fehlschlag?
    /// Das Feld des letzten Fehlers. Steht schon im roten Kreis fest, bevor der Grund dort erscheint.
    @ObservationIgnored private(set) var fehlerfeld: String?
    /// Ohne Antwort taete ein zweiter Versuch vielleicht etwas doppelt: Bis man das lesen konnte, gilt ein Tipp noch dem
    /// Versuch davor und zaehlt nicht.
    private(set) var ungelesen = false
    /// Der Grund klappt erst noch auf. Stand am Knopf schon einer, wechselt nur der Text.
    @ObservationIgnored private var klapptAuf = false
    /// Der bestaetigte Versuch war eine Wiederholung.
    @ObservationIgnored private var wiederholt = false
    /// Zaehlt die Versuche. Eine Antwort gehoert zu genau einem.
    private(set) var lauf = 0

    /// Das Bild des Knopfs. Beginnt ein Versuch, waehrend es sich noch bewegt, ist es ein neues: So endet die Bewegung sofort.
    private(set) var bild = 0

    @ObservationIgnored private var bewegtBis: ContinuousClock.Instant?
    @ObservationIgnored private var balkenSeit: ContinuousClock.Instant?
    /// Seit wann der Balken steht oder voll laeuft.
    @ObservationIgnored private var balkenBis: ContinuousClock.Instant?
    /// Was sich geaendert hat, seit es abgeschickt wurde; nil steht fuer alle Felder.
    @ObservationIgnored private var geaendert: Set<String?> = []
    /// Bestaetigt, aber noch nicht gewechselt.
    @ObservationIgnored private var wechsel: ((Haken) -> Void)?
    @ObservationIgnored private var ohneHaken = false
    @ObservationIgnored private var gespuert = false
    /// Die Seite ist im Gehen. Ob sie wirklich geht, entscheidet beim Wegwischen erst der Finger; so lange wechselt nichts.
    @ObservationIgnored private var zieht = false
    @ObservationIgnored private var faellig = false
    /// Ein anderer Tab kommt oder liegt schon vor der Seite.
    @ObservationIgnored private var verdeckt = false
    /// Die Absage kam dahinter und ist noch nicht vorgelesen.
    @ObservationIgnored private var ungesagt = false
    /// Die App liegt im Hintergrund.
    @ObservationIgnored private var ruht = false
    /// Dort gescheitert. Gezeigt wird es beim Wiederkommen.
    @ObservationIgnored private var spaeter: (lauf: Int, fehler: Fehlschlag)?
    /// Meldet `MitGrund`.
    @ObservationIgnored var knopfImBild = true
    @ObservationIgnored var hakenImBild = true
    /// Welcher Knopf gerade misst.
    @ObservationIgnored var knopfVon: AnyHashable?
    @ObservationIgnored private var danach: Task<Void, Never>?
    @ObservationIgnored private let uhr: Uhr

    /// Austauschbar, damit Tests auch auf ganzen Seiten die Zeit stellen koennen.
    static var uhr = Uhr()

    init(uhr: Uhr? = nil) { self.uhr = uhr ?? Self.uhr }

    /// Die Antwort steht noch aus.
    var laeuft: Bool { phase == .gestartet || phase == .laden }
    /// Gelungen. Der Wechsel folgt oder ist im Gang: Eingaben sind gesperrt, Schliessen fragt nicht mehr nach.
    var bestaetigt: Bool { phase == .kreis || phase == .haken }
    var gesperrt: Bool { laeuft || bestaetigt }
    /// Der Knopf nimmt nichts an, Eingaben vielleicht schon wieder.
    var knopfZu: Bool { gesperrt || ungelesen }
    /// Unterwegs, und niemand schliesst gerade die Seite. Zu fragen, bevor nach einem `await` erst gesendet wird.
    var nochOffen: Bool { laeuft && (!zieht || verdeckt) }
    /// Der Knopf heisst "Erneut versuchen". Gelingt es, behaelt er den Namen bis zum Wechsel.
    var wiederholen: Bool { bestaetigt ? wiederholt : fehler?.wiederholbar == true }

    /// Beginnt einen Versuch; nil, solange noch einer laeuft, gerade gelungen oder sein Ausgang noch zu lesen ist.
    func starte() -> Int? {
        guard !knopfZu else { return nil }
        lauf += 1
        if let bewegtBis, uhr.jetzt() < bewegtBis { bild += 1 }
        geaendert = []
        gespuert = false
        fehlerfeld = nil
        (balkenSeit, balkenBis) = (nil, nil)
        phase = .gestartet
        nach(Self.balkenAb) {
            $0.balkenSeit = $0.uhr.jetzt()
            $0.phase = .laden
            if !$0.ruht, !$0.verdeckt { FehlerAnsage.senden("Wird geladen") }
        }
        return lauf
    }

    /// Ob die Antwort auf diesen Versuch noch zaehlt. Nach jedem weiteren `await` erneut fragen.
    func gilt(_ lauf: Int) -> Bool { laeuft && lauf == self.lauf }

    /**
     * Bestaetigt. `dann` laeuft genau einmal: nach Kreis und Haken, beim
     * Verlassen davor oder sofort, wenn den Haken ohnehin niemand saehe.
     * `ohneHaken` ist fuer einen ✓ im Kopf der Seite: Dort meldet es die Leiste dahinter.
     */
    func gelungen(_ lauf: Int, ohneHaken: Bool = false, dann: @escaping (Haken) -> Void) {
        guard gilt(lauf) else {
            if lauf < self.lauf {
                ErgebnisHaptik.senden(.success)
                dann(Haken(gesehen: false, schliesst: false))
            }
            return
        }
        (wechsel, self.ohneHaken) = (dann, ohneHaken)
        // Bis zum Wiederkommen bleibt der Knopf, wie er ist: Niemand saehe, wie er zum Kreis wird.
        if ruht { danach?.cancel() } else { zeigeHaken() }
    }

    private func zeigeHaken() {
        wiederholt = wiederholen
        fehler = nil
        let seit = uhr.jetzt()
        balkenBis = seit
        faellig = ohneHaken
        phase = .kreis
        if verdeckt || ohneHaken, !zieht { return wechsle() }
        if ohneHaken { return }
        hakenBeginnt()
        nach(Self.gruenerKreis) {
            $0.phase = .haken
            $0.hakenBeginnt()
            // Ab dem Erfolg gerechnet, sonst kaeme dazu, was der Kreis zu spaet fertig war.
            $0.nach(Self.bisZumWechsel - seit.duration(to: $0.uhr.jetzt())) {
                $0.faellig = true
                if !$0.zieht { $0.wechsle() }
            }
        }
    }

    /// Ohne Haken weiter, wo eine eigene Seite den Erfolg bestaetigt. `meldung` ist fuer VoiceOver.
    /// false: Die Antwort zaehlt nicht mehr, also auch nichts wechseln.
    func sofortGelungen(_ lauf: Int, meldung: String) -> Bool {
        guard gilt(lauf) else { return false }
        fehler = nil
        ruhe()
        spuere()
        FehlerAnsage.senden(meldung)
        return true
    }

    /// Kein Ergebnis, aber der Knopf tut danach etwas anderes: Bis man das lesen konnte, gilt ein Tipp noch dem davor.
    func umbenannt(_ lauf: Int) -> Bool {
        guard gilt(lauf) else { return false }
        (fehler, ungelesen, klapptAuf) = (nil, true, false)
        ruhe()
        lies()
        return true
    }

    /// Doch nichts gesendet, etwa weil die Seite beim Nachsehen zuging. Der letzte Grund bleibt stehen.
    func ohneErgebnis(_ lauf: Int) {
        if gilt(lauf) { ruhe() }
    }

    /// Seitdem ist mehr bekannt: Der Grund, der noch dasteht, sagt es jetzt anders oder geht.
    func berichtige(_ neu: Fehlschlag?) {
        guard let neu else { return vergiss() }
        if fehler != nil { fehler = neu }
    }

    /// false: Niemand ist mehr da, der Grund steht dann auf der Seite dahinter. `dahinter`: Dort ist Platz fuer ihn,
    /// also gilt das schon, waehrend die Seite geht.
    @discardableResult
    func gescheitert(_ lauf: Int, _ neu: Fehlschlag, dahinter: Bool = false) -> Bool {
        guard gilt(lauf) else { return false }
        if ruht {
            danach?.cancel()
            spaeter = (lauf, neu)
            return true
        }
        // Die Absage gilt einer Eingabe, die nicht mehr dasteht.
        if ueberholt(neu) {
            fehler = nil
            ruhe()
            return true
        }
        fehlerfeld = neu.feld
        ungelesen = (neu.erstLesen || neu.ohneAntwort && !neu.wiederholbar) && (neu.feld == nil || neu.feld == Fehlschlag.unten)
        klapptAuf = fehler == nil || fehler?.feld != nil
        if zieht, !verdeckt, dahinter {
            fehler = neu
            ruhe()
            return false
        }
        ErgebnisHaptik.senden(.error)
        // Den Kreis saehe niemand, und vorgelesen wird der Grund erst, wo er steht.
        if verdeckt {
            fehler = neu
            ungesagt = true
            ruhe()
            return true
        }
        FehlerAnsage.senden(neu.text)
        if neu.sofort {
            fehler = neu
            ruhe()
            lies()
            return true
        }
        balkenBis = uhr.jetzt()
        bewegtBis = uhr.jetzt() + Self.roterKreis + Self.zurueck
        phase = .gescheitert
        nach(Self.roterKreis) {
            $0.phase = .ruhe
            $0.fehler = $0.ueberholt(neu) ? nil : neu
            $0.lies()
        }
        return true
    }

    /// Die Zeit zum Lesen laeuft erst, wenn der Grund ganz dasteht, und nur, solange ihn jemand sieht.
    private func lies() {
        guard ungelesen, phase == .ruhe else { return }
        if zieht || verdeckt || ruht {
            danach?.cancel()
        } else if klapptAuf {
            nach(uhr.ruhig() ? Self.einblenden : Self.aufklappen) {
                $0.klapptAuf = false
                $0.lies()
            }
        } else {
            nach(Self.lesezeit) { $0.ungelesen = false }
        }
    }

    /// Wer korrigiert, braucht den alten Grund nicht mehr. Waehrend eines Versuchs bleibt sein Platz stehen, und was noch
    /// niemand lesen konnte, auch. Mit `feld` bleibt der Grund an einem anderen Feld.
    func eingabeGeaendert(_ feld: String? = nil) {
        geaendert.insert(feld)
        if !laeuft, !ungelesen, feld == nil || fehler?.feld == nil || fehler?.feld == feld { fehler = nil }
    }

    private func ueberholt(_ neu: Fehlschlag) -> Bool {
        if neu.ohneAntwort { return false }
        return neu.feld == nil ? !geaendert.isEmpty : geaendert.contains(nil) || geaendert.contains(neu.feld)
    }

    /// Jemand schliesst die Seite: Ein geplanter Wechsel entfaellt. Erst schliessen, dann rufen.
    func verlassen() {
        // Bis sie sich zu bewegen beginnt, vergeht nach einer Rueckfrage noch ein Moment.
        zieht = true
        wechsle(schliesst: false)
    }

    /// Ein anderer Tab liegt davor. Die Seite bleibt offen, und was unterwegs ist, gehoert weiter zu ihr: Kaeme der Knopf
    /// jetzt frei, ginge dasselbe zweimal hinaus.
    func verdecke() {
        (zieht, verdeckt) = (false, true)
        wechsle()
    }

    /// `an`: Die Seite beginnt zu verschwinden, vielleicht nur hinter einem anderen Tab. Bleibt sie doch, folgt der
    /// Wechsel sofort, wenn er inzwischen dran war.
    func seiteGeht(_ an: Bool, andererTab: Bool = false) {
        (zieht, verdeckt) = (an, andererTab)
        lies()
        if an { return }
        if ungesagt, let fehler { FehlerAnsage.senden(fehler.text) }
        ungesagt = false
        hakenBeginnt()
        if faellig { wechsle() }
    }

    /// `an`: Die App liegt im Hintergrund. Dort saehe und spuerte niemand etwas, also folgt das Ergebnis erst beim
    /// Wiederkommen. Hatte der Haken davor schon begonnen, geht es dann gleich weiter.
    func appRuht(_ an: Bool) {
        guard an != ruht else { return }
        ruht = an
        lies()
        if an {
            if bestaetigt { danach?.cancel() }
        } else if bestaetigt {
            wechsle()
        } else if wechsel != nil {
            zeigeHaken()
        } else if let (lauf, fehler) = spaeter {
            spaeter = nil
            gescheitert(lauf, fehler)
        }
    }

    private func wechsle(schliesst: Bool = true) {
        guard let dann = wechsel else { return }
        wechsel = nil
        danach?.cancel()
        let haken = Haken(gesehen: gespuert && hakenImBild, schliesst: schliesst)
        spuere()
        dann(haken)
    }

    /// Mit dem Haken ist es zu spueren, und er zaehlt als gesehen. Bei "Bewegung reduzieren" steht er schon im Kreis.
    /// Geht die Seite gerade, gilt das erst, wenn sie doch bleibt.
    private func hakenBeginnt() {
        if !zieht, !ohneHaken, phase == .haken || phase == .kreis && uhr.ruhig() { spuere() }
    }

    private func spuere() {
        if !gespuert { ErgebnisHaptik.senden(.success) }
        gespuert = true
    }

    /// Seite verlassen oder von vorn begonnen: Was noch kommt, zeigt nichts mehr.
    func vergiss() {
        wechsle(schliesst: false)
        lauf += 1
        fehler = nil
        ungelesen = false
        ruhe()
    }

    /// Abgemeldet: Auch ein bestaetigter Erfolg wechselt und meldet nichts mehr.
    func verwirf() {
        wechsel = nil
        vergiss()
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
        guard bestaetigt, let balkenBis else { return geschaetzt }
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
    /// Rote Aktionen gelingen ohne Nachfedern.
    var federt = true
    /// In einer Zeile: nur so breit wie sein Name.
    var klein = false
    /// Neben einem Knopf ohne Vorgang: Schrift und Hoehe wie bei dem.
    var wieNebenan: (schrift: Font, hoehe: CGFloat)?
    var innen: EdgeInsets?
    /// Statt des Titels, wo mehr als ein Wort im Knopf steht.
    var inhalt: AnyView?
    let vorgang: Vorgang
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            VorgangBild(
                titel: titel, wiederholen: vorgang.wiederholen,
                vorne: gesperrt ? Farbe.muted : vorne, hinten: gesperrt ? Farbe.chip : hinten,
                getoent: getoent, federt: federt, klein: klein,
                schrift: wieNebenan?.schrift ?? (klein ? .system(size: 16, weight: .bold) : .headline.weight(.bold)),
                hoehe: wieNebenan?.hoehe ?? (klein ? 42 : 54),
                innen: innen ?? (klein ? EdgeInsets(top: 0, leading: 18, bottom: 0, trailing: 18) : EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)),
                inhalt: inhalt, vorgang: vorgang
            )
            .id(vorgang.bild)
            .transition(.identity)
        }
        // Der Schatten hat die Form der ganzen Kapsel und gehoert deshalb nicht um den Kreis.
        .buttonStyle(.eintauchend(
            auf: vorgang.phase == .gescheitert || vorgang.bestaetigt ? nil : hinten, klein: klein, gesperrtBlass: false, gehalten: vorgang.laeuft
        ))
        .disabled(gesperrt || vorgang.knopfZu)
    }
}

private struct VorgangBild: View {
    let titel: String
    let wiederholen: Bool
    let vorne: Color
    let hinten: Color
    let getoent: Bool
    let federt: Bool
    let klein: Bool
    let schrift: Font
    let hoehe: CGFloat
    let innen: EdgeInsets
    let inhalt: AnyView?
    let vorgang: Vorgang
    @Environment(\.accessibilityReduceMotion) private var ruhig
    @ScaledMetric(relativeTo: .headline) private var haken: CGFloat = 24

    private var rot: Bool { vorgang.phase == .gescheitert }
    private var gruen: Bool { vorgang.bestaetigt }
    private var kreis: Bool { rot || gruen }
    private var gezeichnet: Bool { vorgang.phase == .haken || gruen && ruhig }

    var body: some View {
        ZStack {
            // Nur die Einladung zum Wiederholen richtet sich nach der Breite. Umbrechen darf allein der eigene Name.
            Group {
                if let inhalt {
                    inhalt.opacity(kreis ? 0 : 1)
                } else {
                    ViewThatFits(in: .horizontal) {
                        if wiederholen {
                            HStack(spacing: 8) { Image(systemName: "arrow.clockwise").accessibilityHidden(true); Text("Erneut versuchen") }
                            Text("Erneut versuchen")
                            Text("Noch einmal")
                        }
                        Text(titel).multilineTextAlignment(.center)
                    }
                }
            }
            .id(wiederholen ? nil : titel)
            .transition(.asymmetric(
                insertion: .opacity.animation(.easeOut(duration: 0.12).delay(0.08)),
                removal: .opacity.animation(.easeOut(duration: 0.08))
            ))
            // Durchsichtig statt ausgeblendet: So behaelt der Knopf auch im Kreis seinen Namen.
            .foregroundStyle(kreis ? .clear : vorne)
            // Zurueck erst, wenn die Form breit genug und wieder blau ist: nie Wortteile, nie Schrift auf Rot.
            .animation(kreis ? .easeOut(duration: 0.08) : .easeOut(duration: 0.12).delay(ruhig ? 0 : 0.16), value: kreis)
            Image(systemName: "exclamationmark")
                .font(.title2.weight(.bold))
                .foregroundStyle(Farbe.onBrand)
                .accessibilityHidden(true)
                .opacity(rot ? 1 : 0)
                .animation(.easeOut(duration: 0.06).delay(rot ? 0.08 : 0), value: rot)
            HakenForm()
                .trim(from: 0, to: gezeichnet ? 1 : 0)
                .stroke(Farbe.onBrand, style: StrokeStyle(lineWidth: haken * 0.117, lineCap: .round, lineJoin: .round))
                .frame(width: haken, height: haken)
                .accessibilityHidden(true)
                .animation(ruhig ? nil : .easeOut(duration: 0.24), value: gezeichnet)
                .opacity(gruen ? 1 : 0)
                .animation(ruhig ? Self.blende : nil, value: gruen)
        }
        .font(schrift)
        .padding(innen)
        .frame(maxWidth: klein ? nil : .infinity, minHeight: hoehe)
        .background {
            ZStack {
                flaeche
                    .clipShape(Zusammengezogen(enge: kreis && !ruhig ? 1 : 0))
                    .animation(kreis ? KnopfErgebnis.schwung(rot ? 0.22 : 0.34) : KnopfErgebnis.weich(0.32), value: kreis)
                    .opacity(gruen && ruhig ? 0 : 1)
                // Ohne Bewegung zieht sich nichts zusammen, der fertige Kreis loest den Knopf ab.
                if ruhig { Zusammengezogen(enge: 1).fill(Farbe.greenSatt).opacity(gruen ? 1 : 0) }
            }
            .animation(ruhig ? Self.blende : nil, value: gruen)
        }
        // Der Kreis kommt etwas kleiner an und federt mit dem Haken auf.
        .animation(vorgang.phase == .kreis ? KnopfErgebnis.schwung(0.34) : .spring(duration: 0.24, bounce: 0.5)) {
            $0.scaleEffect(federt && !ruhig && vorgang.phase == .kreis ? 0.94 : 1)
        }
    }

    private static var blende: Animation { .easeOut(duration: Knopfdruck.blenden) }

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
            if !ruhig { Farbe.greenSatt.opacity(gruen ? 1 : 0).animation(.easeOut(duration: 0.26), value: gruen) }
        }
    }

    private var balken: some View {
        TimelineView(.animation(paused: rot || vorgang.phase == .haken)) { _ in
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
    static func klappen(auf: Bool) -> Animation { auf ? weich(Vorgang.aufklappen / .seconds(1)) : schwung(0.2) }
}
