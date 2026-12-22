import SwiftUI

/// Die Panoramen liegen für alle drei Oberflächen einmal in packages/ui.
enum Vereinsmotiv: String, CaseIterable {
    case fruehling, fest, turnier, arbeit, herbst, clubhaus, sommer, abend, winter, regen, danke, pflege

    static func tag(_ jetzt: Date) -> Self {
        if Zeit.localMinutes(jetzt) >= 17 * 60 { return .abend }
        switch Int(Zeit.berlinDay(jetzt).dropFirst(5).prefix(2)) ?? 1 {
        case 3...5: return .fruehling
        case 6...8: return .sommer
        case 9...11: return .herbst
        default: return .winter
        }
    }

    static func veranstaltung(_ e: MitgliedEvent) -> Self {
        if e.art == "arbeitseinsatz" { return .arbeit }
        let titel = (e.titel ?? "").lowercased()
        if titel.contains("turnier") || titel.contains("meisterschaft") || titel.contains("medenspiel") || titel.hasSuffix("cup") { return .turnier }
        if titel.contains("saisoneröffnung") || titel.contains("saisonstart") || titel.contains("anspielen") { return .fruehling }
        if titel.contains("saisonabschluss") || titel.contains("saisonende") || titel.contains("abspielen") { return .herbst }
        if titel.contains("versammlung") || titel.contains("sitzung") { return .clubhaus }
        return e.art == "fest" ? .fest : .sommer
    }
}

struct Vereinsbild: View {
    let motiv: Vereinsmotiv
    var format: CGFloat = 25.0 / 9
    var licht = false
    @Environment(\.accessibilityReduceMotion) private var ruhig
    @State private var hell = false

    var body: some View {
        Color.clear.aspectRatio(format, contentMode: .fit)
            .overlay {
                Image(uiImage: UIImage(named: "tcm_\(motiv.rawValue).jpg", in: .main, compatibleWith: nil) ?? UIImage())
                    .resizable().scaledToFill()
            }
            .overlay {
                if licht && !ruhig {
                    LinearGradient(colors: [.white.opacity(0.18), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .opacity(hell ? 1 : 0)
                        .task(id: motiv) {
                            withAnimation(.easeInOut(duration: 1.6)) { hell = true }
                            try? await Task.sleep(for: .seconds(1.6))
                            guard !Task.isCancelled else { return }
                            withAnimation(.easeInOut(duration: 2.2)) { hell = false }
                        }
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}
