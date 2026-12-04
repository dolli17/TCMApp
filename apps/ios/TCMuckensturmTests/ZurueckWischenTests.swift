import UIKit
import XCTest
@testable import TCMuckensturm

/// Zurueckwischen: nur die eigenen Stacks schalten es ein, Ansichten von iOS
/// (Kalender, Teilen …) behalten ihre eigene Geste.
@MainActor
final class ZurueckWischenTests: XCTestCase {
    func testFremderNavigationscontrollerBleibtUnberuehrt() {
        let nav = UINavigationController(rootViewController: UIViewController())
        nav.loadViewIfNeeded()
        let delegat = nav.interactivePopGestureRecognizer?.delegate
        XCTAssertFalse(delegat === nav, "Die App hat sich in einen fremden Navigationscontroller eingehaengt")
        XCTAssertFalse(delegat === ZurueckWischen.delegat, "Die App hat sich in einen fremden Navigationscontroller eingehaengt")
    }

    func testEigenerStackWischtNurMitVorgaenger() {
        let nav = UINavigationController(rootViewController: UIViewController())
        nav.loadViewIfNeeded()
        ZurueckWischen.einschalten(nav)
        let geste = try! XCTUnwrap(nav.interactivePopGestureRecognizer)
        XCTAssertTrue(geste.delegate === ZurueckWischen.delegat)
        XCTAssertFalse(ZurueckWischen.delegat.gestureRecognizerShouldBegin(geste), "Auf der ersten Seite gibt es nichts zurueck")
        nav.pushViewController(UIViewController(), animated: false)
        XCTAssertTrue(ZurueckWischen.delegat.gestureRecognizerShouldBegin(geste))
        ZurueckWischen.sperren += 1
        defer { ZurueckWischen.sperren -= 1 }
        XCTAssertFalse(ZurueckWischen.delegat.gestureRecognizerShouldBegin(geste), "Gesperrt bei ungesicherten Änderungen")
    }
}
