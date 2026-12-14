import XCTest
@testable import TCMuckensturm

/// gleichzeitig (Daten/Gleichzeitig.swift): Reihenfolge, wirklich nebeneinander, Abbruch.
final class GleichzeitigTests: XCTestCase {
    /// Zaehlt, wie viele Aufrufe schon laufen.
    private actor Zaehler {
        private(set) var gestartet = 0
        func start() { gestartet += 1 }
    }

    /// Wartet hoechstens fuenf Sekunden, bis `fertig` gilt; liefert, ob es galt.
    private static func warte(_ fertig: @Sendable () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await fertig() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await fertig()
    }

    func testErgebnisseInDerReihenfolgeDerAufrufe() async {
        let (zahl, text, liste) = await gleichzeitig(
            {
                // Der erste Aufruf ist als letzter fertig.
                try? await Task.sleep(for: .milliseconds(50))
                return 1
            },
            { "zwei" },
            { [3.0] }
        )
        XCTAssertEqual(zahl, 1)
        XCTAssertEqual(text, "zwei")
        XCTAssertEqual(liste, [3.0])
    }

    /// Jeder Aufruf sieht den anderen laufen, bevor er fertig ist; nacheinander saehe der erste nur sich.
    func testLaeuftNebeneinander() async {
        let zaehler = Zaehler()
        let beide: @Sendable () async -> Bool = {
            await zaehler.start()
            return await Self.warte { await zaehler.gestartet == 2 }
        }
        let (a, b) = await gleichzeitig(beide, beide)
        XCTAssertTrue(a)
        XCTAssertTrue(b)
    }

    /// Wie bei `async let`: Wird die aufrufende Aufgabe abgebrochen, werden es alle Aufrufe.
    func testAbbruchErreichtAlle() async {
        let abgebrochen: @Sendable () async -> Bool = {
            await Self.warte { Task.isCancelled }
        }
        let aufgabe = Task { await gleichzeitig(abgebrochen, abgebrochen, abgebrochen) }
        aufgabe.cancel()
        let (a, b, c) = await aufgabe.value
        XCTAssertTrue(a)
        XCTAssertTrue(b)
        XCTAssertTrue(c)
    }
}
