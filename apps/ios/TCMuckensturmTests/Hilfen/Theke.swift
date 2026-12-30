import Foundation
@testable import TCMuckensturm

/// Die Datenbank hinter den Getraenken: Sie bucht, nimmt zurueck und zeigt die Entnahmen, egal was davon als Antwort ankommt.
final class Theke: @unchecked Sendable {
    static let (still, spritzig, schorle) = (
        "30eb5556-c037-4d4a-9fb0-e55868dcd836", "1bc950b0-f738-4641-959f-aacca79e9595", "866008e0-f04d-4836-b5f5-902060d7a02e"
    )
    static let gekappt = Attrappe.Antwort.netzfehler(.networkConnectionLost)

    private let a: Attrappe
    private let schloss = NSLock()
    private var zeilen: [[String: Any]] = []

    init(_ a: Attrappe) {
        self.a = a
        a.setze("entnahme_buchen") { [self] in .json("\"\(buche($0))\"") }
        a.setze("entnahme_stornieren") { [self] in nimmZurueck($0); return .leer }
        a.setze("meine_entnahmen") { [self] _ in liste }
    }

    var liste: Attrappe.Antwort {
        .json(String(decoding: try! JSONSerialization.data(withJSONObject: schloss.withLock { zeilen }), as: UTF8.self))
    }

    /// Die Kennungen, neueste zuerst.
    var gebucht: [String] { schloss.withLock { zeilen.map { $0["id"] as! String } } }
    var zurueckgenommen: [String] { schloss.withLock { zeilen.filter { $0["storniert_am"] is String }.map { $0["id"] as! String } } }

    @discardableResult
    func buche(_ anfrage: Attrappe.Anfrage) -> String {
        buche(anfrage.text("p_getraenk")!, menge: anfrage.werte["p_menge"] as! Int)
    }

    /// Wie lange sich eine Entnahme zuruecknehmen laesst, haengt am Getraenk.
    @discardableResult
    func buche(_ getraenk: String, menge: Int = 1) -> String {
        let (name, preis) = [Self.still: ("Wasser still", 150), Self.spritzig: ("Wasser spritzig", 150), Self.schorle: ("Apfelschorle", 180)][getraenk]!
        let id = UUID().uuidString.lowercased()
        schloss.withLock {
            zeilen.insert([
                "id": id, "getraenk_name": name, "menge": menge, "einzelpreis_cent": preis, "summe_cent": preis * menge, "quelle": "app",
                "angelegt_am": Zeit.iso(Date()), "storniert_am": NSNull(), "stornierbar_bis": Zeit.iso(Date() + (getraenk == Self.still ? 600 : 900)),
            ], at: 0)
        }
        return id
    }

    func nimmZurueck(_ anfrage: Attrappe.Anfrage) { nimmZurueck(anfrage.text("p_id")!) }

    func nimmZurueck(_ id: String) {
        schloss.withLock {
            guard let i = zeilen.firstIndex(where: { $0["id"] as? String == id }) else { return }
            (zeilen[i]["storniert_am"], zeilen[i]["stornierbar_bis"]) = (Zeit.iso(Date()), NSNull())
        }
    }
}
