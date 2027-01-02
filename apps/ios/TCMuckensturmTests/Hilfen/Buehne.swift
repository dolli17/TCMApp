import SwiftUI
import UIKit
import XCTest
@testable import TCMuckensturm

/**
 * Bildschirme ohne Geraetebedienung rendern
 *
 * Gegenstueck zu den Roborazzi-Tests in apps/android: die Ansicht kommt in
 * ein eigenes Fenster der Test-App (UIHostingController), hell oder dunkel,
 * in fester Groesse. Geprueft wird, dass sie ohne Absturz rendert, dass das
 * Bild nicht leer ist und dass die wichtigen Texte da sind - gelesen aus dem
 * Accessibility-Baum, den auch VoiceOver sieht. Ohne Bildvergleich: die
 * Schrift- und Kantenglaettung des CI-Simulators ist nicht in der Hand.
 *
 * Die Bilder haengen am Ergebnis roter Tests; mit TEST_RUNNER_TCM_SCREENSHOTS=<ordner>
 * landen sie zusaetzlich als PNG dort.
 */
@MainActor
final class Buehne {
    /// iPhone 17 in Punkten - fest, damit das Layout nicht vom Simulator der CI abhaengt.
    static let groesse = CGSize(width: 402, height: 874)

    let fenster: UIWindow
    private(set) var dunkel = false

    /**
     * SwiftUI baut den Accessibility-Baum erst, wenn eine Hilfstechnik laeuft.
     * UI-Tests schalten dafuer die Automation ein (libAccessibility); dasselbe
     * hier - nur im Testprozess im Simulator, die App selbst ruft das nie auf.
     */
    private static let accessibilityAn: Bool = {
        guard let bibliothek = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let symbol = dlsym(bibliothek, "_AXSSetAutomationEnabled")
        else { return false }
        typealias Setzen = @convention(c) (Int32) -> Void
        unsafeBitCast(symbol, to: Setzen.self)(1)
        return true
    }()

    /// `tempo`: So viel schneller laufen Bewegungen der Ebenen, etwa das Gleiten eines Blatts. Die Reihenfolge bleibt.
    init(tempo: Float = 1) async throws {
        XCTAssertTrue(Self.accessibilityAn, "Accessibility liess sich nicht einschalten - Texte sind dann nicht auffindbar.")
        var szene: UIWindowScene?
        for _ in 0..<100 {
            szene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            if szene != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        fenster = UIWindow(windowScene: try XCTUnwrap(szene, "Die Test-App hat keine Szene."))
        fenster.frame = CGRect(origin: .zero, size: Self.groesse)
        fenster.layer.speed = tempo
    }

    /// Setzt die Ansicht ins Fenster. `schrift`: etwa .accessibility2 fuer grosse Schrift.
    func zeige(_ ansicht: some View, dunkel: Bool = false, schrift: DynamicTypeSize? = nil) {
        self.dunkel = dunkel
        let inhalt = ansicht
            .dynamicTypeSize(schrift ?? .large)
            .environment(\.locale, Locale(identifier: "de_DE"))
        let host = UIHostingController(rootView: inhalt)
        fenster.overrideUserInterfaceStyle = dunkel ? .dark : .light
        fenster.rootViewController = host
        fenster.isHidden = false
        fenster.makeKeyAndVisible()
        fenster.layoutIfNeeded()
    }

    /// Fuer den Weg dahin, wo der Test erst beginnt: Blaetter und Seiten stehen gleich da, statt hereinzugleiten.
    func ohneBewegung(_ weg: () async -> Void) async {
        let vorher = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        await weg()
        await ruhe(0.6)
        UIView.setAnimationsEnabled(vorher)
    }

    /// Fenster leeren; laufende Aufgaben der Ansicht enden damit.
    func raeumeAb() {
        fenster.rootViewController?.presentedViewController?.dismiss(animated: false)
        fenster.rootViewController = nil
        fenster.isHidden = true
    }

    // MARK: - Warten

    /**
     * Laesst die Hauptschleife laufen, bis die Bedingung gilt. false nach Ablauf der Frist.
     *
     * Stand der Hauptthread zwischendurch (auf der CI haengt das erste Zeichnen manchmal laenger als die ganze Frist),
     * folgen danach noch hoechstens 50 Durchlaeufe: Was die App erst nach dem Haenger verarbeitet, zaehlt noch.
     */
    @discardableResult
    func warte(hoechstens sekunden: Double = 6, bis bedingung: () -> Bool) async -> Bool {
        var zuletzt = Date()
        let ende = zuletzt.addingTimeInterval(sekunden)
        var gehangen = false
        var nachlauf = 50
        while true {
            fenster.layoutIfNeeded()
            if bedingung() { return true }
            let jetzt = Date()
            if jetzt.timeIntervalSince(zuletzt) > 0.5 { gehangen = true }
            zuletzt = jetzt
            if jetzt > ende {
                guard gehangen, nachlauf > 0 else { return false }
                nachlauf -= 1
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Wartet, bis alle Texte im Baum stehen. Gibt zurueck, was fehlt.
    func warteAuf(_ texte: [String], hoechstens sekunden: Double = 6) async -> [String] {
        var fehlt = texte
        await warte(hoechstens: sekunden) {
            let alles = self.texte().joined(separator: "\n")
            fehlt = texte.filter { !alles.contains($0) }
            return fehlt.isEmpty
        }
        return fehlt
    }

    /// Wie `warteAuf`; fehlt am Ende etwas, ist der Test rot.
    func erwarte(_ texte: [String], hoechstens sekunden: Double = 6, file: StaticString = #filePath, line: UInt = #line) async {
        let fehlt = await warteAuf(texte, hoechstens: sekunden)
        XCTAssertEqual(fehlt, [], "in \(self.texte())", file: file, line: line)
    }

    /**
     * Wartet, bis der Bildschirm steht, laengstens `sekunden` - vor dem naechsten Handgriff, etwa nach dem Oeffnen eines
     * Blatts. Er steht, wenn vier Durchlaeufe lang kein Uebergang und keine Animation laeuft, keine Antwort unterwegs ist und
     * sich keine Ebene aendert.
     *
     * Dass etwas ausbleibt, zeigt das nicht: Was die App erst spaeter tut, kaeme nach der Ruhe. Dafuer gibt es `atme`.
     */
    func ruhe(_ sekunden: Double = 0.15) async {
        let ende = Date().addingTimeInterval(sekunden)
        var zuletzt: Int?
        var gleich = 0
        while gleich < 3, Date() < ende {
            try? await Task.sleep(for: .milliseconds(16))
            fenster.layoutIfNeeded()
            let jetzt = Netzlauf.laeuft ? nil : abdruck()
            gleich = jetzt != nil && jetzt == zuletzt ? gleich + 1 : 0
            zuletzt = jetzt
        }
    }

    /// Lage und Inhalt aller Ebenen. nil, solange sich etwas bewegt.
    private func abdruck() -> Int? {
        func wechselt(_ c: UIViewController) -> Bool {
            c.isBeingPresented || c.isBeingDismissed || c.transitionCoordinator != nil || c.children.contains(where: wechselt)
        }
        var controller = fenster.rootViewController
        while let c = controller {
            if wechselt(c) { return nil }
            controller = c.presentedViewController
        }
        var werte = Hasher()
        func steht(_ ebene: CALayer) -> Bool {
            // Was endlos laeuft (Ladekreis, Cursor), haelt niemanden auf.
            let bewegt = (ebene.animationKeys() ?? []).compactMap(ebene.animation(forKey:)).contains {
                max($0.duration, $0.repeatDuration) < 60 && $0.repeatCount < 60
            }
            if bewegt { return false }
            let (ort, masse, form) = (ebene.position, ebene.bounds, ebene.affineTransform())
            for zahl in [ort.x, ort.y, masse.minX, masse.minY, masse.width, masse.height, form.a, form.b, form.d, form.tx, form.ty] {
                werte.combine(zahl)
            }
            werte.combine(ebene.opacity)
            werte.combine(ebene.isHidden)
            werte.combine(ebene.contents.map { ObjectIdentifier($0 as AnyObject) })
            let unter = ebene.sublayers ?? []
            werte.combine(unter.count)
            return unter.allSatisfy(steht)
        }
        return steht(fenster.layer) ? werte.finalize() : nil
    }

    /// Eine feste Pause: fuer das, was sich nicht aendern soll, und fuer Bewegungen nach der Uhr.
    func atme(_ sekunden: Double = 0.15) async {
        try? await Task.sleep(for: .seconds(sekunden))
        fenster.layoutIfNeeded()
    }

    // MARK: - Accessibility

    /// Ein Knoten des Accessibility-Baums.
    struct Knoten {
        let objekt: NSObject
        let label: String
        let wert: String
        let merkmale: UIAccessibilityTraits
    }

    /// Alle Knoten des Fensters samt Blaettern, die gerade darueber liegen.
    func knoten() -> [Knoten] {
        var ergebnis: [Knoten] = []
        var gesehen = Set<ObjectIdentifier>()
        func sammle(_ objekt: NSObject, tiefe: Int) {
            // Raeder haben tausende Zeilen: ein Durchlauf dauerte laenger als jede Wartefrist.
            if objekt is UIPickerView || objekt is UIDatePicker { return }
            // Das Bild im Ladekreis bekommt von iOS manchmal einen Text vom Bildschirm, etwa den eines Knopfs.
            if let bild = objekt as? UIImageView, bild.superview is UIActivityIndicatorView { return }
            guard tiefe < 60, gesehen.insert(ObjectIdentifier(objekt)).inserted else { return }
            let label = objekt.accessibilityLabel ?? ""
            let wert = objekt.accessibilityValue ?? ""
            if !label.isEmpty || !wert.isEmpty {
                ergebnis.append(Knoten(objekt: objekt, label: label, wert: wert, merkmale: objekt.accessibilityTraits))
            }
            if let kinder = objekt.accessibilityElements {
                for kind in kinder { if let k = kind as? NSObject { sammle(k, tiefe: tiefe + 1) } }
            } else {
                let anzahl = objekt.accessibilityElementCount()
                if anzahl != NSNotFound, anzahl > 0 {
                    for i in 0..<anzahl { if let k = objekt.accessibilityElement(at: i) as? NSObject { sammle(k, tiefe: tiefe + 1) } }
                }
            }
            if let ansicht = objekt as? UIView {
                for unter in ansicht.subviews { sammle(unter, tiefe: tiefe + 1) }
            }
        }
        var controller = fenster.rootViewController
        while let c = controller {
            if let v = c.viewIfLoaded { sammle(v, tiefe: 0) }
            controller = c.presentedViewController
        }
        return ergebnis
    }

    /// Was VoiceOver vorlesen wuerde: Labels und Werte.
    func texte() -> [String] {
        knoten().flatMap { [$0.label, $0.wert] }.filter { !$0.isEmpty }
    }

    func enthaelt(_ text: String) -> Bool {
        texte().contains { $0.contains(text) }
    }

    /// Loest das Element mit diesem Label aus (wie ein Doppeltipp mit VoiceOver). false, wenn es keins gibt.
    @discardableResult
    func tippe(_ label: String, genau: Bool = true) -> Bool {
        let treffer = knoten().filter { genau ? $0.label == label : $0.label.contains(label) }
        // Das letzte zuerst: liegt ein Blatt darueber, steht sein Knopf hinten.
        for k in treffer.reversed() where k.objekt.accessibilityActivate() { return true }
        return false
    }

    /// Waehlt einen Knopf im offenen Dialog (.alert). Dessen Knoepfe lassen sich nicht ueber Accessibility ausloesen.
    func tippeImDialog(_ titel: String) -> Bool {
        var controller = fenster.rootViewController
        while let c = controller, !(c is UIAlertController) { controller = c.presentedViewController }
        guard let dialog = controller as? UIAlertController,
              let knopf = dialog.actions.first(where: { $0.title == titel }),
              let handler = knopf.value(forKey: "handler")
        else { return false }
        typealias Handler = @convention(block) (UIAlertAction) -> Void
        unsafeBitCast(handler as AnyObject, to: Handler.self)(knopf)
        dialog.dismiss(animated: false)
        return true
    }

    /// Schreibt denselben Text in alle Eingabefelder des Fensters (etwa Passwort und Wiederholung).
    func tippeText(_ text: String) {
        func suche(_ v: UIView) {
            if let feld = v as? UITextField {
                feld.becomeFirstResponder()
                feld.insertText(text)
            }
            v.subviews.forEach(suche)
        }
        suche(fenster)
    }

    /// Der erste Treffer unter `v`, von oben gesucht. Nicht mit `subviews.lazy.compactMap(…).first`: Das wertet den Treffer
    /// auf jeder Ebene noch einmal aus. In einem Tab dauerte ein Feld so 12 Sekunden.
    static func erste<T>(in v: UIView, _ passt: (UIView) -> T?) -> T? {
        if let treffer = passt(v) { return treffer }
        for unter in v.subviews { if let treffer = erste(in: unter, passt) { return treffer } }
        return nil
    }

    /// Das Eingabefeld, in dem gerade der Cursor steht.
    var aktivesFeld: (UIView & UITextInput)? {
        Self.erste(in: fenster) { $0.isFirstResponder ? $0 as? (UIView & UITextInput) : nil }
    }

    /// Schreibt in das Eingabefeld, das VoiceOver mit diesem Namen vorliest. false, wenn es keins gibt oder es den Cursor
    /// nicht bekommt. Beim Cursor dauert das: Auf der CI haengt der Tastaturdienst manchmal sekundenlang.
    @discardableResult
    func tippeText(_ text: String, feld name: String) async -> Bool {
        func feld() -> (UIView & UITextInput)? {
            let rahmen = knoten().filter { $0.label == name }.map(\.objekt.accessibilityFrame)
            return Self.erste(in: fenster) { v in
                guard let feld = v as? (UIView & UITextInput) else { return nil }
                let mitte = feld.convert(CGPoint(x: feld.bounds.midX, y: feld.bounds.midY), to: nil)
                return rahmen.contains { $0.contains(mitte) } ? feld : nil
            }
        }
        let ende = Date().addingTimeInterval(20)
        repeat {
            guard let ziel = feld() else { return false }
            let nimmtAn = ziel.isFirstResponder || ziel.becomeFirstResponder()
            await ruhe()
            if nimmtAn, let aktiv = aktivesFeld, aktiv === feld() {
                aktiv.insertText(text)
                return true
            }
        } while Date() < ende
        return false
    }

    /// Liegt irgendwo im Fenster oder in einem Blatt darueber ein offener Datums- oder Zeitwaehler (Kalender oder Raeder)?
    var hatWaehler: Bool {
        func suche(_ v: UIView) -> Bool {
            if let p = v as? UIDatePicker, p.datePickerStyle == .inline || p.datePickerStyle == .wheels { return true }
            return v.subviews.contains(where: suche)
        }
        var controller = fenster.rootViewController
        while let c = controller {
            if let v = c.viewIfLoaded, suche(v) { return true }
            controller = c.presentedViewController
        }
        return false
    }

    /// Waehlt im offenen Kalender einen Tag, wie der Finger.
    func stelleWaehler(auf datum: Date) {
        func waehler(_ v: UIView) -> UIDatePicker? {
            (v as? UIDatePicker).flatMap { $0.datePickerStyle == .inline || $0.datePickerStyle == .wheels ? $0 : nil }
        }
        var controller = fenster.rootViewController
        while let c = controller {
            if let v = c.viewIfLoaded, let p = Self.erste(in: v, waehler) {
                p.date = datum
                p.sendActions(for: .valueChanged)
            }
            controller = c.presentedViewController
        }
    }

    /// Rollt die groesste Liste ans Ende (oder zurueck an den Anfang): eine List legt nur an, was sichtbar ist.
    func rolle(ansEnde: Bool = true) async {
        func rollen(_ v: UIView) -> [UIScrollView] { ((v as? UIScrollView).map { [$0] } ?? []) + v.subviews.flatMap(rollen) }
        guard let liste = rollen(fenster).max(by: { $0.contentSize.height < $1.contentSize.height }) else { return }
        func ziel() -> CGFloat {
            ansEnde
                ? max(0, liste.contentSize.height - liste.bounds.height + liste.adjustedContentInset.bottom)
                : -liste.adjustedContentInset.top
        }
        // Mehrmals: beim Rollen legt die Liste neue Zeilen an und waechst.
        for _ in 0..<5 {
            let y = ziel()
            liste.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            await ruhe()
            if y == ziel() { return }
        }
    }

    // MARK: - Bild

    func bild() -> UIImage {
        fenster.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(bounds: fenster.bounds, format: format).image { _ in
            fenster.drawHierarchy(in: fenster.bounds, afterScreenUpdates: true)
        }
    }
}

/// Grobe Kennzahlen eines Bildes: genug, um "leer" und "hell statt dunkel" zu erkennen.
struct Bildwerte {
    /// Mittlere Helligkeit 0…1
    let helligkeit: Double
    /// Anzahl deutlich verschiedener Farben (auf 4 Bit je Kanal gerundet)
    let farben: Int

    init(_ bild: UIImage) {
        let breite = 100, hoehe = 218
        var pixel = [UInt8](repeating: 0, count: breite * hoehe * 4)
        let kontext = CGContext(
            data: &pixel, width: breite, height: hoehe, bitsPerComponent: 8, bytesPerRow: breite * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        if let cg = bild.cgImage {
            kontext.interpolationQuality = .none
            kontext.draw(cg, in: CGRect(x: 0, y: 0, width: breite, height: hoehe))
        }
        var summe = 0.0
        var menge = Set<Int>()
        for i in stride(from: 0, to: pixel.count, by: 4) {
            let (r, g, b) = (Int(pixel[i]), Int(pixel[i + 1]), Int(pixel[i + 2]))
            summe += (0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(b)) / 255
            menge.insert((r >> 4) << 8 | (g >> 4) << 4 | (b >> 4))
        }
        helligkeit = summe / Double(breite * hoehe)
        farben = menge.count
    }
}

/// Basis der Bildschirmtests: Buehne auf- und abbauen, hell und dunkel pruefen.
@MainActor
class BildschirmTestfall: XCTestCase {
    private(set) var buehne: Buehne!
    /// Klassen, in denen es auf das Gleiten selbst nicht ankommt, lassen es schneller laufen.
    var tempo: Float { 1 }

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = true
        buehne = try await Buehne(tempo: tempo)
        // Reste frueherer Laeufe: der Reiter im Verein und das Erscheinungsbild sollen nichts faerben.
        UserDefaults.standard.removeObject(forKey: VereinZustand.reiterSchluessel)
        UserDefaults.standard.removeObject(forKey: Erscheinungsbild.schluessel)
        UserDefaults.standard.removeObject(forKey: PushZentrale.markeSchluessel)
    }

    /// Was VoiceOver an Fehlern und Ergebnissen ansagt und was man dabei spuert, seit `hoereMit()`.
    private(set) var angesagt: [String] = []
    private(set) var haptik: [UINotificationFeedbackGenerator.FeedbackType] = []

    func hoereMit() {
        let vorher = (FehlerAnsage.senden, FehlerAnsage.beimWechsel, ErgebnisHaptik.senden)
        FehlerAnsage.senden = { [weak self] in self?.angesagt.append($0) }
        FehlerAnsage.beimWechsel = { [weak self] in self?.angesagt.append($0) }
        ErgebnisHaptik.senden = { [weak self] in self?.haptik.append($0) }
        addTeardownBlock { @MainActor in (FehlerAnsage.senden, FehlerAnsage.beimWechsel, ErgebnisHaptik.senden) = vorher }
    }

    /// Alle Knoepfe mit Vorgang gehen ab jetzt nach dieser Uhr.
    func stelleUhr() -> Stelluhr {
        let uhr = Stelluhr()
        Vorgang.uhr = uhr.uhr
        addTeardownBlock { @MainActor in Vorgang.uhr = Vorgang.Uhr() }
        return uhr
    }

    override func tearDown() async throws {
        // Bei gruenen Tests wirft Xcode die Bilder wieder weg, und ein PNG zu rechnen kostet auf der CI so viel wie das Bild.
        if let lauf = testRun, lauf.totalFailureCount > 0 {
            for (name, bild) in bilder {
                guard let png = bild.pngData() else { continue }
                let anhang = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
                anhang.name = name
                add(anhang)
            }
        }
        // XCTest behaelt jeden Test bis zum Ende des Laufs.
        bilder = []
        buehne.raeumeAb()
        buehne = nil
        try await super.tearDown()
    }

    /// Der laengste Scrollbereich in `v`.
    func rolle(_ v: UIView?) -> UIScrollView? {
        func alle(_ v: UIView) -> [UIScrollView] { ((v as? UIScrollView).map { [$0] } ?? []) + v.subviews.flatMap(alle) }
        return v.map(alle)?.max { $0.contentSize.height < $1.contentSize.height }
    }

    /// Rollt die Liste im Blatt von oben bis zu `text`: Sie legt nur an, was sichtbar ist.
    func rolleZu(_ text: String, line: UInt = #line) async {
        guard let liste = rolle(buehne.fenster.rootViewController?.presentedViewController?.view) else {
            return XCTFail("Kein Blatt offen", line: line)
        }
        var y = -liste.adjustedContentInset.top
        for _ in 0..<40 {
            liste.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            await buehne.ruhe()
            let lage = buehne.knoten().last { $0.label.contains(text) }?.objekt.accessibilityFrame
            if let lage, lage.midY < liste.convert(liste.bounds, to: nil).maxY - 40 { return }
            y = min(y + 160, max(y, liste.contentSize.height - liste.bounds.height + liste.adjustedContentInset.bottom))
        }
        XCTFail("\(text) fehlt in \(buehne.texte())", line: line)
    }

    enum Schema: CaseIterable {
        case hell, dunkel
        var name: String { self == .hell ? "hell" : "dunkel" }
    }

    /**
     * Rendert die Ansicht hell und dunkel (oder nur in `schemata`) und prueft:
     * die erwarteten Texte erscheinen, das Bild ist nicht leer, dunkel ist dunkler als hell.
     *
     * - Parameter name: Name des Bildes, etwa "home" -> home-hell.png / home-dunkel.png
     * - Parameter nicht: Texte, die gerade nicht erscheinen duerfen (etwa der eines anderen Zustands)
     * - Parameter danach: laeuft je Schema nach dem Laden, vor dem Bild - etwa um ein Blatt zu oeffnen
     */
    func pruefe(
        _ name: String,
        schemata: [Schema] = Schema.allCases,
        schrift: DynamicTypeSize? = nil,
        erwartet: [String],
        nicht: [String] = [],
        // Grosszuegig: auf dem CI-Rechner brauchen etwa die Wiederholversuche
        // bei Netzfehlern laenger. Bei Erfolg kehrt das Warten sofort zurueck.
        hoechstens: Double = 20,
        danach: ((Buehne) async -> Void)? = nil,
        file: StaticString = #filePath, line: UInt = #line,
        @ViewBuilder ansicht: () -> some View
    ) async {
        var helligkeit: [Schema: Double] = [:]
        for schema in schemata {
            buehne.zeige(ansicht(), dunkel: schema == .dunkel, schrift: schrift)
            let fehlt = await buehne.warteAuf(erwartet, hoechstens: hoechstens)
            XCTAssertTrue(fehlt.isEmpty, "\(name)-\(schema.name): es fehlt \(fehlt) in \(buehne.texte())", file: file, line: line)
            await danach?(buehne)
            let alles = buehne.texte().joined(separator: "\n")
            for text in nicht {
                XCTAssertFalse(alles.contains(text), "\(name)-\(schema.name): „\(text)“ sollte nicht erscheinen", file: file, line: line)
            }
            let bild = buehne.bild()
            XCTAssertEqual(bild.size, Buehne.groesse, file: file, line: line)
            let werte = Bildwerte(bild)
            XCTAssertGreaterThan(werte.farben, 3, "\(name)-\(schema.name): das Bild ist leer", file: file, line: line)
            helligkeit[schema] = werte.helligkeit
            haengeAn(bild, name: "\(name)-\(schema.name)")
            buehne.raeumeAb()
        }
        if let hell = helligkeit[.hell], let dunkel = helligkeit[.dunkel] {
            XCTAssertGreaterThan(hell, dunkel + 0.2, "\(name): dunkel ist nicht dunkler als hell", file: file, line: line)
        }
    }

    private var bilder: [(name: String, bild: UIImage)] = []

    /// Das Bild haengt am Testergebnis, wenn der Test scheitert.
    func haengeAn(_ bild: UIImage, name: String) {
        bilder.append((name, bild))
        if let ordner = ProcessInfo.processInfo.environment["TCM_SCREENSHOTS"] {
            try? bild.pngData()?.write(to: URL(fileURLWithPath: ordner).appendingPathComponent("\(name).png"))
        }
    }
}
