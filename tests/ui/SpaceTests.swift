import XCTest

final class SpaceTests: XCTestCase {
  let app = XCUIApplication(bundleIdentifier: "app.reflect.spacesurvey")
  override func setUpWithError() throws {
    continueAfterFailure = false
    app.launch()
  }
  override func tearDownWithError() throws { app.terminate() }
  func find(_ text: String) -> XCUIElement {
    let item = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS[c] %@", text)
    ).firstMatch
    if !item.waitForExistence(timeout: 8) {
      print(app.debugDescription)
      XCTFail("Missing \(text)")
    }
    return item
  }
  func openSample() {
    find("Explore").tap()
    XCTAssertTrue(app.segmentedControls.firstMatch.waitForExistence(timeout: 5))
  }
  func testUnsupportedCamera() {
    find("Start Scan").tap()
    _ = find("Scan unavailable")
    find("Back to spaces").tap()
    _ = find("Start Scan")
  }
  func testInspect() {
    openSample()
    app.segmentedControls.buttons["Plan"].tap()
    XCTAssertTrue(app.segmentedControls.buttons["Plan"].isSelected)
    find("Studio,").tap()
    find("Wall 1").tap()
    _ = find("6.00 m")
    _ = find("3.00 m")
  }
  func testHandoff() {
    openSample()
    find("Export").tap()
    find("Compact handoff").tap()
    _ = find("space_spec.json")
    _ = find("dollhouse.png")
    _ = find("Share all 5 files")
    find("Full archive").tap()
    _ = find("Space-Survey-sample")
  }
}
