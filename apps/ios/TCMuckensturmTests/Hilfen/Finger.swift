import UIKit
import XCTest

/**
 * Ein Finger auf dem Fenster
 *
 * Legt die Ereignisse des Bildschirms selbst in die Warteschlange der App. Den
 * Rest macht UIKit wie bei einer echten Beruehrung, auch die 150 ms, die ein
 * Scrollbereich abwartet. Die Aufrufe sind privat und stehen deshalb nur in
 * den Tests; fehlt einer, wird der Test uebersprungen.
 */
@MainActor
final class Finger {
    private let ort: CGPoint
    private let fenster: UIWindow

    /// Setzt den Finger auf.
    init(auf ort: CGPoint, in fenster: UIWindow) throws {
        (self.ort, self.fenster) = (ort, fenster)
        try sende(liegt: true)
    }

    func hoch() throws { try sende(liegt: false) }

    private func sende(liegt: Bool) throws {
        typealias Hand = @convention(c) (CFAllocator?, UInt64, UInt32, UInt32, UInt32, UInt32, UInt32, Double, Double, Double, Double, Double, Bool, Bool, UInt32) -> Unmanaged<CFTypeRef>
        typealias Spitze = @convention(c) (CFAllocator?, UInt64, UInt32, UInt32, UInt32, Double, Double, Double, Double, Double, Bool, Bool, UInt32) -> Unmanaged<CFTypeRef>
        typealias Anhaengen = @convention(c) (CFTypeRef, CFTypeRef, UInt32) -> Void
        typealias Zahl = @convention(c) (CFTypeRef, UInt32, Int) -> Void
        typealias Ziel = @convention(c) (CFTypeRef, UInt32, Bool, Bool, CFString?, Double, Float) -> Void
        let handEreignis = try funktion("IOKit", "IOHIDEventCreateDigitizerEvent", Hand.self)
        let spitzenEreignis = try funktion("IOKit", "IOHIDEventCreateDigitizerFingerEvent", Spitze.self)
        let anhaengen = try funktion("IOKit", "IOHIDEventAppendEvent", Anhaengen.self)
        let setze = try funktion("IOKit", "IOHIDEventSetIntegerValue", Zahl.self)
        let richteAn = try funktion("BackBoardServices", "BKSHIDEventSetDigitizerInfo", Ziel.self)

        let jetzt = mach_absolute_time()
        // 3: eine Hand. 2: aufgesetzt oder abgehoben, bei der Fingerspitze zusaetzlich 1: in Reichweite.
        let hand = handEreignis(nil, jetzt, 3, 0, 0, 2, 0, 0, 0, 0, 0, 0, false, liegt, 0).takeRetainedValue()
        let spitze = spitzenEreignis(nil, jetzt, 1, 2, 3, ort.x, ort.y, 0, 0, 0, liegt, liegt, 0).takeRetainedValue()
        // Vom Bildschirm selbst, nicht von einem Tablett daneben.
        for ereignis in [hand, spitze] { setze(ereignis, 0xB0019, 1) }
        anhaengen(hand, spitze, 0)
        richteAn(hand, try XCTUnwrap(fenster.value(forKey: "_contextId") as? UInt32), false, false, nil, 0, 0)
        UIApplication.shared.perform(NSSelectorFromString("_enqueueHIDEvent:"), with: hand)
    }

    private func funktion<T>(_ bibliothek: String, _ name: String, _ typ: T.Type) throws -> T {
        let ort = bibliothek == "IOKit" ? "Frameworks" : "PrivateFrameworks"
        guard let griff = dlopen("/System/Library/\(ort)/\(bibliothek).framework/\(bibliothek)", RTLD_NOW), let zeiger = dlsym(griff, name),
              UIApplication.shared.responds(to: NSSelectorFromString("_enqueueHIDEvent:"))
        else { throw XCTSkip("\(name) fehlt in dieser iOS-Version.") }
        return unsafeBitCast(zeiger, to: typ)
    }
}
