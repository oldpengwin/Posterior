import Foundation

/// Correlates WebKit navigation callbacks with the page that was requested. A
/// cancelled or replaced `loadFileURL` can still deliver its late `didFinish`
/// or failure; without this gate that callback would mark the newer page ready
/// (or failed) before it had actually finished.
struct ReaderNavigationGate {
    private var active: ObjectIdentifier?

    mutating func begin(_ navigation: AnyObject) {
        active = ObjectIdentifier(navigation)
    }

    mutating func reset() {
        active = nil
    }

    func accepts(_ navigation: AnyObject) -> Bool {
        active == ObjectIdentifier(navigation)
    }

    @discardableResult
    mutating func finish(_ navigation: AnyObject) -> Bool {
        guard accepts(navigation) else { return false }
        active = nil
        return true
    }
}
