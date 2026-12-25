import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Knoepfe beim Druecken (docs/design/bewegung.md, Abschnitt 2 und 5).
final class KnopfBewegungTests: BildschirmTestfall {
    private let start = ContinuousClock.now

    private func nach(_ ms: Int) -> ContinuousClock.Instant { start + .milliseconds(ms) }

    // MARK: Wann der Knopf unten ist

    func testLangerDruck() {
        let druck = Knopfdruck()
        druck.hinunter(nach(0))
        XCTAssertTrue(druck.unten)
        druck.ausgeloest(nach(600))
        druck.hinauf(nach(600))
        XCTAssertFalse(druck.unten, "Lang genug unten: Loslassen gilt sofort.")
        XCTAssertEqual(druck.zaehler, 1)
    }

    /// Ein schneller Tipp soll zu sehen sein: Er taucht erst zu Ende ein.
    func testKurzerTippTauchtGanzEin() async {
        let druck = Knopfdruck()
        druck.hinunter(nach(0))
        druck.ausgeloest(nach(20))
        druck.hinauf(nach(20))
        XCTAssertTrue(druck.unten)
        let oben = await buehne.warte(hoechstens: 2) { !druck.unten }
        XCTAssertTrue(oben)
        XCTAssertEqual(druck.zaehler, 1)
    }

    func testWegziehenLaesstSofortLos() {
        let druck = Knopfdruck()
        druck.hinunter(nach(0))
        druck.hinauf(nach(20))
        XCTAssertFalse(druck.unten)
        XCTAssertEqual(druck.zaehler, 1)
    }

    /// Kurzer Tipp in einem Scrollbereich: iOS 18 meldet nur die Aktion, iOS 26 danach noch den Druck.
    func testKurzerTippImScrollbereich() async {
        for nachgemeldet in [false, true] {
            let druck = Knopfdruck()
            druck.ausgeloest(nach(0))
            XCTAssertTrue(druck.unten)
            if nachgemeldet {
                druck.hinunter(nach(1))
                druck.hinauf(nach(1))
                XCTAssertTrue(druck.unten)
            }
            let oben = await buehne.warte(hoechstens: 2) { !druck.unten }
            XCTAssertTrue(oben)
            XCTAssertEqual(druck.zaehler, 1, "Ein Tipp, ein Impuls (nachgemeldet: \(nachgemeldet)).")
        }
    }

    /// Auch wenn der naechste Tipp kommt, bevor der vorige zu Ende eingetaucht ist.
    func testJederTippZaehlt() async {
        for nachgemeldet in [false, true] {
            let druck = Knopfdruck()
            for ms in [0, 60, 120] {
                druck.ausgeloest(nach(ms))
                if nachgemeldet {
                    druck.hinunter(nach(ms + 1))
                    druck.hinauf(nach(ms + 1))
                }
            }
            XCTAssertEqual(druck.zaehler, 3, "nachgemeldet: \(nachgemeldet)")
            let oben = await buehne.warte(hoechstens: 2) { !druck.unten }
            XCTAssertTrue(oben)
        }
    }

    // MARK: Bild

    /// Feste Punkte, egal wie breit.
    func testMasseGedrueckt() async throws {
        for (breite, klein) in [(300.0, false), (100.0, false), (100.0, true)] {
            let oben = try await lage(breite: breite, klein: klein, unten: false)
            let unten = try await lage(breite: breite, klein: klein, unten: true)
            XCTAssertEqual(oben.width, breite, accuracy: 0.6)
            XCTAssertEqual(unten.width, breite - 4, accuracy: 0.6)
            XCTAssertEqual(unten.midX, oben.midX, accuracy: 0.6)
            XCTAssertEqual(unten.midY - oben.midY, klein ? 1 : 2, accuracy: 0.6)
        }
    }

    func testBewegungReduzierenHaeltDenKnopfStill() async throws {
        let oben = try await lage(breite: 300, unten: false, ruhig: true)
        let unten = try await lage(breite: 300, unten: true, ruhig: true)
        XCTAssertEqual(oben, unten)
        // Dass der Druck ankommt, zeigt dann allein der Schatten.
        let hell = try await obereKante(auf: .red, unten: false, ruhig: true)
        let dunkler = try await obereKante(auf: .red, unten: true, ruhig: true)
        XCTAssertLessThan(dunkler, hell - 0.05)
    }

    /// Auf hellen Flaechen schwaecher, sonst wirkt er schmutzig.
    func testSchattenNachInnen() async throws {
        var dunkler: [Double] = []
        for grund in [Color(white: 0.3), Color(white: 0.95)] {
            let oben = try await obereKante(auf: grund, unten: false)
            let unten = try await obereKante(auf: grund, unten: true)
            dunkler.append(1 - unten / oben)
        }
        XCTAssertGreaterThan(dunkler[1], 0.05)
        XCTAssertEqual(dunkler[0] / dunkler[1], 0.28 / 0.16, accuracy: 0.3)
    }

    /// Gesperrt halb durchscheinend wie bisher mit .plain, in Ruhe unveraendert.
    func testGesperrtSiehtAusWieBisher() async throws {
        for (gesperrt, blass, soll) in [(false, true, 0.0), (true, true, 0.5), (true, false, 0.0)] {
            buehne.zeige(
                Button {} label: { Capsule().fill(.black).frame(width: 200, height: 50) }
                    .buttonStyle(.eintauchend(auf: .black, gesperrtBlass: blass))
                    .disabled(gesperrt)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white)
                    .ignoresSafeArea()
            )
            await buehne.atme()
            let bild = try Pixel(buehne.bild())
            XCTAssertEqual(bild.rot(bild.breite / 2, bild.hoehe / 2), soll, accuracy: 0.02, "gesperrt \(gesperrt), blass \(blass)")
        }
    }

    // MARK: Aktion

    /// VoiceOver, Schaltersteuerung und Tastatur aktivieren den Knopf ohne Druck.
    func testAktionGenauEinmal() async {
        var gross = 0, klein = 0, gesperrt = 0
        buehne.zeige(VStack {
            GrossKnopf(titel: "Speichern") { gross += 1 }
            Knopf("Klein", groesse: .klein) { klein += 1 }
            GrossKnopf(titel: "Gesperrt", gesperrt: true) { gesperrt += 1 }
        })
        let fehlt = await buehne.warteAuf(["Speichern", "Klein", "Gesperrt"])
        XCTAssertEqual(fehlt, [])
        XCTAssertTrue(buehne.tippe("Speichern"))
        XCTAssertTrue(buehne.tippe("Klein"))
        buehne.tippe("Gesperrt")
        await buehne.atme(0.3)
        XCTAssertEqual([gross, klein, gesperrt], [1, 1, 0])
        let sperre = buehne.knoten().first { $0.label == "Gesperrt" }
        XCTAssertEqual(sperre?.merkmale.contains(.notEnabled), true)
    }

    /**
     * Ein Scrollbereich haelt den Druck 150 ms zurueck. Wird der Knopf in dieser
     * Zeit gesperrt, meldet SwiftUI den Druck trotzdem, sein Ende aber nie.
     */
    func testUnterDemFingerGesperrtUndWiederFrei() async throws {
        let druck = Knopfdruck(), sperre = Sperre()
        var aktionen = 0
        buehne.zeige(ScrollView { Sperrknopf(druck: druck, sperre: sperre) { aktionen += 1 } })
        await buehne.atme(0.5)
        let mitte = CGPoint(x: Buehne.groesse.width / 2, y: buehne.fenster.safeAreaInsets.top + 150)

        let erster = try Finger(auf: mitte, in: buehne.fenster)
        await buehne.atme(0.05)
        sperre.an = true
        await buehne.atme(0.4)
        try erster.hoch()
        await buehne.atme(0.3)
        XCTAssertFalse(druck.unten, "Gesperrt und losgelassen: Der Knopf steht in Ruhe.")
        XCTAssertEqual(aktionen, 0)

        sperre.an = false
        await buehne.atme(0.1)
        let impulse = druck.zaehler
        let zweiter = try Finger(auf: mitte, in: buehne.fenster)
        let taucht = await buehne.warte(hoechstens: 2) { druck.unten }
        XCTAssertTrue(taucht, "Der naechste Druck ist schon beim Halten zu sehen.")
        try zweiter.hoch()
        let oben = await buehne.warte(hoechstens: 2) { aktionen > 0 && !druck.unten }
        XCTAssertTrue(oben)
        XCTAssertEqual(aktionen, 1)
        XCTAssertEqual(druck.zaehler - impulse, 1)
    }

    /// Der Finger bleibt liegen, waehrend die Sperre kommt und geht: Das ist ein Druck, also ein Impuls.
    func testGesperrtUndFreiOhneLoszulassen() async throws {
        let druck = Knopfdruck(), sperre = Sperre()
        var aktionen = 0
        buehne.zeige(ScrollView { Sperrknopf(druck: druck, sperre: sperre) { aktionen += 1 } })
        await buehne.atme(0.5)
        let mitte = CGPoint(x: Buehne.groesse.width / 2, y: buehne.fenster.safeAreaInsets.top + 150)

        let finger = try Finger(auf: mitte, in: buehne.fenster)
        let taucht = await buehne.warte(hoechstens: 2) { druck.unten }
        XCTAssertTrue(taucht)
        sperre.an = true
        await buehne.atme(0.2)
        XCTAssertFalse(druck.unten)
        sperre.an = false
        await buehne.atme(0.2)
        try finger.hoch()
        await buehne.atme(0.4)
        XCTAssertFalse(druck.unten)
        XCTAssertEqual(druck.zaehler, 1)
        // Ob das Loslassen dann noch ausloest, entscheidet SwiftUI wie bei jedem Knopf.
        if #available(iOS 26, *) { XCTAssertEqual(aktionen, 1) } else { XCTAssertEqual(aktionen, 0) }

        let bisher = aktionen
        let tipp = try Finger(auf: mitte, in: buehne.fenster)
        await buehne.atme(0.04)
        try tipp.hoch()
        let oben = await buehne.warte(hoechstens: 2) { aktionen > bisher && !druck.unten }
        XCTAssertTrue(oben)
        XCTAssertEqual(aktionen, bisher + 1)
        XCTAssertEqual(druck.zaehler, 2, "Der naechste Tipp gibt wieder einen Impuls.")
    }

    // MARK: Hilfen

    private func zeige(_ grund: Color, breite: CGFloat, klein: Bool = false, unten: Bool, ruhig: Bool = false) async {
        buehne.zeige(
            Capsule().fill(grund).frame(width: breite, height: 50)
                .modifier(Eingetaucht(form: Capsule(), grund: grund, klein: klein, unten: unten))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white)
                .ignoresSafeArea()
                .environment(\._accessibilityReduceMotion, ruhig)
        )
        await buehne.atme(0.1)
    }

    /// Umriss des Knopfs im Bild, in Punkten.
    private func lage(breite: CGFloat, klein: Bool = false, unten: Bool, ruhig: Bool = false) async throws -> CGRect {
        await zeige(.red, breite: breite, klein: klein, unten: unten, ruhig: ruhig)
        let bild = try Pixel(buehne.bild())
        let mitte = bild.hoehe / 2
        let spalten = (0..<bild.breite).filter { bild.gruen($0, mitte) < 0.5 }
        let zeilen = (0..<bild.hoehe).filter { bild.gruen(bild.breite / 2, $0) < 0.5 }
        let (links, rechts) = (try XCTUnwrap(spalten.first), try XCTUnwrap(spalten.last))
        let (oben, tief) = (try XCTUnwrap(zeilen.first), try XCTUnwrap(zeilen.last))
        return CGRect(x: links, y: oben, width: rechts - links + 1, height: tief - oben + 1).applying(.init(scaleX: 0.5, y: 0.5))
    }

    /// Helligkeit (Rot) knapp innerhalb der oberen Kante.
    private func obereKante(auf grund: Color, unten: Bool, ruhig: Bool = false) async throws -> Double {
        await zeige(grund, breite: 300, unten: unten, ruhig: ruhig)
        let bild = try Pixel(buehne.bild())
        let kante = bild.hoehe / 2 - 50 + (unten && !ruhig ? 5 : 0)
        return bild.rot(bild.breite / 2, kante + 2)
    }
}

@MainActor @Observable
private final class Sperre { var an = false }

private struct Sperrknopf: View {
    let druck: Knopfdruck
    let sperre: Sperre
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) { Color.blue.frame(height: 300) }
            .buttonStyle(Mitgelesen(druck: druck))
            .disabled(sperre.an)
    }
}

/// Wie `.eintauchend`, nur mit einem Druck, den der Test sieht.
private struct Mitgelesen: PrimitiveButtonStyle {
    let druck: Knopfdruck

    func makeBody(configuration: Configuration) -> some View {
        EintauchenderKnopf(stil: Eintauchend(form: Capsule(), grund: .blue), knopf: configuration, druck: druck)
    }
}

/// Bildpunkte zum Nachmessen, 2 je Punkt.
private struct Pixel {
    let breite: Int, hoehe: Int
    private var werte: [UInt8]

    init(_ bild: UIImage) throws {
        let cg = try XCTUnwrap(bild.cgImage)
        (breite, hoehe) = (cg.width, cg.height)
        werte = [UInt8](repeating: 0, count: breite * hoehe * 4)
        let kontext = try XCTUnwrap(CGContext(
            data: &werte, width: breite, height: hoehe, bitsPerComponent: 8, bytesPerRow: breite * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        kontext.draw(cg, in: CGRect(x: 0, y: 0, width: breite, height: hoehe))
    }

    func rot(_ x: Int, _ y: Int) -> Double { Double(werte[(y * breite + x) * 4]) / 255 }
    func gruen(_ x: Int, _ y: Int) -> Double { Double(werte[(y * breite + x) * 4 + 1]) / 255 }
}
