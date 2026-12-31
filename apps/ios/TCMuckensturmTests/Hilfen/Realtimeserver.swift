import Foundation
import Network

/**
 * Der Realtime-Kanal auf diesem Rechner
 *
 * Laesst das echte supabase-swift laufen, nur die Gegenstelle ist nachgebaut.
 * Sie antwortet wie der Server: erst der Beitritt, etwas spaeter "Subscribed
 * to PostgreSQL". Erst ab da kommen Aenderungen an.
 */
final class Realtimeserver: @unchecked Sendable {
    private let lauscher: NWListener
    private let schlange = DispatchQueue(label: "realtimeserver")
    private let schloss = NSLock()
    private var leitung: NWConnection?
    private var thema = ""
    private var gemeldet = 0
    private var versucht = 0
    private var gegangen = 0
    private var tut = Verhalten.nimmtAn

    init() throws {
        let tcp = NWParameters.tcp
        tcp.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        tcp.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0)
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
            schloss.withLock { leitung = verbindung }
            verbindung.start(queue: schlange)
            lies(verbindung)
        }
        lauscher.start(queue: schlange)
        guard bereit.wait(timeout: .now() + 10) == .success, case .ready = lauscher.state else {
            lauscher.cancel()
            throw URLError(.cannotConnectToHost)
        }
    }

    deinit {
        lauscher.cancel()
        leitung?.cancel()
    }

    var adresse: URL { URL(string: "http://127.0.0.1:\(lauscher.port!.rawValue)")! }

    /// Wie oft der Server schon gesagt hat, dass er Aenderungen schickt.
    var abonniert: Int { schloss.withLock { gemeldet } }

    /// Wie oft jemand beitreten wollte.
    var beitritte: Int { schloss.withLock { versucht } }

    /// Wie oft sich jemand abgemeldet hat.
    var abmeldungen: Int { schloss.withLock { gegangen } }

    enum Verhalten {
        case nimmtAn
        /// Dann gibt supabase-swift sofort auf, nicht erst nach fuenf Versuchen.
        case lehntAb
        case schweigt
    }

    /// Was auf einen Beitritt folgt.
    var verhalten: Verhalten {
        get { schloss.withLock { tut } }
        set { schloss.withLock { tut = newValue } }
    }

    /// Die Leitung reisst, ohne dass sich jemand verabschiedet.
    func reisst() { schloss.withLock { leitung }?.forceCancel() }

    /// Auch von sich aus: Der Server hat seine Datenbank verloren und wieder gefunden.
    func abonniere() {
        schicke("system", #"{"extension":"postgres_changes","status":"ok","message":"Subscribed to PostgreSQL","channel":"plan"}"#)
        schloss.withLock { gemeldet += 1 }
    }

    /// Eine neue Zeile in belegungen.
    func neueZeile(_ id: String, _ beginn: String, _ ende: String) {
        let zeile = #"{"id":"\#(id)","sorte":"sperrung","storniert_am":null,"zeit":"[\"\#(beginn)\",\"\#(ende)\")"}"#
        schicke("postgres_changes", """
        {"ids":[7],"data":{"schema":"public","table":"belegungen","type":"INSERT","columns":[],\
        "commit_timestamp":"2026-10-29T09:00:00.000Z","record":\(zeile),"errors":null}}
        """)
    }

    private func schicke(_ ereignis: String, _ inhalt: String, ref: String? = nil, thema: String? = nil) {
        let (leitung, eigenes) = schloss.withLock { (self.leitung, self.thema) }
        let nummer = ref.map { "\"\($0)\"" } ?? "null"
        let text = "[null,\(nummer),\"\(thema ?? eigenes)\",\"\(ereignis)\",\(inhalt)]"
        let rahmen = NWConnection.ContentContext(identifier: "text", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        leitung?.send(content: Data(text.utf8), contentContext: rahmen, completion: .contentProcessed { _ in })
    }

    private func lies(_ verbindung: NWConnection) {
        verbindung.receiveMessage { [weak self] daten, _, _, fehler in
            guard let self, fehler == nil, let daten else { return }
            // [join_ref, ref, topic, event, payload]
            if let teile = (try? JSONSerialization.jsonObject(with: daten)) as? [Any], teile.count == 5,
               let ref = teile[1] as? String, let ziel = teile[2] as? String {
                let beitritt = teile[3] as? String == "phx_join"
                if beitritt { schloss.withLock { (thema, versucht) = (ziel, versucht + 1) } }
                if beitritt, verhalten != .nimmtAn {
                    if verhalten == .lehntAb { schicke("phx_error", "{}", thema: ziel) }
                    return lies(verbindung)
                }
                let abo = beitritt ? #""postgres_changes":[{"id":7,"schema":"public","table":"belegungen","event":"*"}]"# : ""
                schicke("phx_reply", #"{"status":"ok","response":{\#(abo)}}"#, ref: ref, thema: ziel)
                // Ohne das Schliessen wartete der Client beim Abmelden zehn Sekunden.
                if teile[3] as? String == "phx_leave" {
                    schloss.withLock { gegangen += 1 }
                    schicke("phx_close", "{}", thema: ziel)
                }
                if beitritt { schlange.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.abonniere() } }
            }
            lies(verbindung)
        }
    }
}
