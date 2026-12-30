import Foundation
import XCTest
@testable import TCMuckensturm

/// Ein letzter Stand aus den Beispielantworten: Noah mit zwei Terminen, zwei offenen Spielen und den Veranstaltungen.
func testStand(
    nutzer: UUID = Beispiel.sitzung().user.id, ich: Ich = testIch(volleRechte: true), termine: [MeineBuchung]? = nil,
    offen: [OffenesSpiel]? = nil, geladen: Date = Date()
) throws -> LetzterStand {
    func zeilen<T: Decodable>(_ rpc: String) throws -> [T] {
        try JSONDecoder().decode([T].self, from: Data(XCTUnwrap(Beispiel.text(rpc)).utf8))
    }
    return try XCTUnwrap(LetzterStand(
        nutzer: nutzer, ich: ich, termine: termine ?? zeilen("meine_buchungen"), offen: offen ?? zeilen("offene_spiele"),
        events: zeilen("veranstaltungen_fuer_mich"), geladen: geladen
    ))
}

extension XCTestCase {
    /// Eine Ablage in einem eigenen Ordner, der mit dem Test verschwindet.
    func testAblage() -> StandAblage {
        let ordner = FileManager.default.temporaryDirectory.appending(path: "Stand-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: ordner) }
        return StandAblage(ordner: ordner)
    }
}

extension StandAblage {
    var da: Bool { FileManager.default.fileExists(atPath: datei.path) }
}
