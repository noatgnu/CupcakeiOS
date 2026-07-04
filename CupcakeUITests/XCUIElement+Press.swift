import XCTest

extension XCUIElement {
    func press() {
        #if os(macOS)
        click()
        #else
        tap()
        #endif
    }
}

extension XCUICoordinate {
    func press() {
        #if os(macOS)
        click()
        #else
        tap()
        #endif
    }
}
