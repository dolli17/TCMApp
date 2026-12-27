import Foundation
import Network

/**
 * Ein HTTP-Server auf diesem Rechner, der jede Anfrage ganz liest, sie zaehlt
 * und dann antwortet oder ohne Antwort auflegt
 *
 * Anders als die Attrappe laesst er die echte Netzschicht laufen: Was sie von
 * selbst noch einmal schickt, sieht nur der Server.
 */
final class Testserver: @unchecked Sendable {
    struct Anfrage: Sendable {
        let methode: String
        /// Mit Abfrage, etwa /auth/v1/token?grant_type=password
        let pfad: String
        let kopf: String
        let koerper: String
    }

    /// Die rohe Antwort; nil legt ohne Antwort auf. Laeuft nacheinander, `angekommen` zaehlt die Anfrage schon mit.
    typealias Regel = @Sendable (Anfrage) -> String?

    private let lauscher: NWListener
    private let schlange = DispatchQueue(label: "testserver")
    private let schloss = NSLock()
    private var gesehen: [Anfrage] = []
    private var regel: Regel = { _ in nil }

    init() throws {
        let tcp = NWParameters.tcp
        tcp.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        lauscher = try NWListener(using: tcp)
        let bereit = DispatchSemaphore(value: 0)
        lauscher.stateUpdateHandler = { zustand in
            switch zustand {
            case .ready, .failed, .cancelled: bereit.signal()
            default: break
            }
        }
        lauscher.newConnectionHandler = { [weak self] verbindung in
            guard let self else { return }
            verbindung.start(queue: schlange)
            lies(verbindung, Data())
        }
        lauscher.start(queue: schlange)
        guard bereit.wait(timeout: .now() + 10) == .success, case .ready = lauscher.state else {
            lauscher.cancel()
            throw URLError(.cannotConnectToHost)
        }
    }

    deinit { lauscher.cancel() }

    var adresse: String { "http://127.0.0.1:\(lauscher.port!.rawValue)" }

    func antworte(_ regel: @escaping Regel) { schloss.withLock { self.regel = regel } }

    /// Die Anfragen, deren Pfad so endet, ohne die Abfrage.
    func angekommen(_ ende: String) -> [Anfrage] {
        schloss.withLock { gesehen }.filter { $0.pfad.prefix { $0 != "?" }.hasSuffix(ende) }
    }

    static func antwort(_ text: String, status: Int = 200) -> String {
        """
        HTTP/1.1 \(status) X\r
        Content-Type: application/json\r
        X-Supabase-Api-Version: 2024-01-01\r
        Content-Length: \(text.utf8.count)\r
        \r
        \(text)
        """
    }

    private func lies(_ verbindung: NWConnection, _ bisher: Data) {
        verbindung.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] daten, _, _, _ in
            guard let self, let daten else { return verbindung.cancel() }
            let alles = bisher + daten
            guard let anfrage = Self.anfrage(alles) else { return lies(verbindung, alles) }
            let regel = schloss.withLock { () -> Regel in
                gesehen.append(anfrage)
                return self.regel
            }
            guard let antwort = regel(anfrage) else { return verbindung.cancel() }
            verbindung.send(content: Data(antwort.utf8), completion: .contentProcessed { _ in })
            lies(verbindung, Data())
        }
    }

    /// nil, solange noch etwas fehlt.
    private static func anfrage(_ daten: Data) -> Anfrage? {
        guard let ende = daten.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let kopf = String(decoding: daten[..<ende.lowerBound], as: UTF8.self)
        let laenge = kopf.firstMatch(of: /(?i)content-length: *(\d+)/).flatMap { Int($0.1) } ?? 0
        let koerper = daten[ende.upperBound...]
        guard koerper.count >= laenge else { return nil }
        let teile = kopf.prefix { $0 != "\r\n" }.split(separator: " ")
        return Anfrage(methode: String(teile[0]), pfad: String(teile[1]), kopf: kopf, koerper: String(decoding: koerper, as: UTF8.self))
    }
}
