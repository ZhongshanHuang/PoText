//
//  PoLabelDemoUITests.swift
//  PoLabelDemoUITests
//
//  Created by HzS on 2024/3/11.
//

import XCTest

final class PoLabelDemoUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testExpandCustomToken() {
        let app = XCUIApplication()
        app.launch()
        app.cells["customTailTruncationToken"].tap()
        let label = app.descendants(matching: .any)["example-Custom tail"].firstMatch
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        let collapsed = NSPredicate(format: "label ENDSWITH 'more'")
        expectation(for: collapsed, evaluatedWith: label)
        waitForExpectations(timeout: 4)
        let originalHeight = label.frame.height
        label.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        expectation(for: NSPredicate(format: "label ENDSWITH 'END'"), evaluatedWith: label)
        waitForExpectations(timeout: 4)
        XCTAssertGreaterThan(label.frame.height, originalHeight)
    }

    @MainActor
    func testAttachmentCanToggle() {
        let app = XCUIApplication()
        app.launch()
        app.cells["attachment"].tap()
        let toggle = app.switches.firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 4))
        let before = toggle.value as? String
        toggle.tap()
        XCTAssertNotEqual(toggle.value as? String, before)
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, before)
    }

    @MainActor
    func testHighlightTapAndLongPress() {
        let app = XCUIApplication()
        app.launch()
        app.cells["highlight"].tap()
        let result = app.staticTexts["highlight-result"]
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        for title in ["Soft tint", "Solid fill", "Outline", "Underline"] {
            let example = app.descendants(matching: .any)["highlight-\(title)"].firstMatch
            XCTAssertTrue(example.waitForExistence(timeout: 4))
            example.tap()
            XCTAssertEqual(result.label, "Tapped \(title)")
        }
        app.descendants(matching: .any)["highlight-Solid fill"].firstMatch.press(forDuration: 0.8)
        XCTAssertEqual(result.label, "Held Solid fill")
    }

    @MainActor
    func testSelectionHandleInsideScrollView() {
        let app = XCUIApplication()
        app.launch()
        app.cells["editing"].tap()
        let article = app.staticTexts["editing-article"]
        XCTAssertTrue(article.waitForExistence(timeout: 5))
        let origin = article.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: 25, dy: 13)).press(forDuration: 0.8)
        let inspect = app.descendants(matching: .any)["Inspect"].firstMatch
        XCTAssertTrue(inspect.waitForExistence(timeout: 4))
        let handle = origin.withOffset(CGVector(dx: 55, dy: 26))
        handle.press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: 160, dy: 12)))
        XCTAssertTrue(inspect.waitForExistence(timeout: 4))
        inspect.tap()
        let result = app.staticTexts["editing-selection"].label
        XCTAssertTrue(result.hasPrefix("Selected · Swift gives"), result)
    }

    @MainActor
    func testSelectionMenu() {
        let app = XCUIApplication()
        app.launch()
        app.cells["editing"].tap()
        let article = app.staticTexts["editing-article"]
        XCTAssertTrue(article.waitForExistence(timeout: 5))
        let word = article.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 25, dy: 13))
        word.press(forDuration: 0.8)
        let inspect = app.descendants(matching: .any)["Inspect"].firstMatch
        XCTAssertTrue(inspect.waitForExistence(timeout: 4))
        inspect.tap()
        let result = app.staticTexts["editing-selection"]
        XCTAssertEqual(result.label, "Selected · Swift")
        word.press(forDuration: 0.8)
        app.descendants(matching: .any)["Select All"].firstMatch.tap()
        XCTAssertTrue(inspect.waitForExistence(timeout: 4))
        inspect.tap()
        XCTAssertTrue(result.label.hasSuffix("preview."))
    }

    @MainActor
    func testGradientScopes() {
        let app = XCUIApplication()
        app.launch()
        app.cells["gradient"].tap()
        let detail = app.staticTexts["gradient-detail"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        let initialFrame = app.buttons["Span"].frame
        let span = detail.label
        app.buttons["Line"].tap()
        let line = detail.label
        XCTAssertNotEqual(line, span)
        app.buttons["Text"].tap()
        XCTAssertNotEqual(detail.label, line)
        XCTAssertEqual(app.buttons["Span"].frame, initialFrame)
        app.buttons["Span"].tap()
        XCTAssertEqual(detail.label, span)
        app.buttons["Stroke"].tap()
        XCTAssertTrue(app.buttons["Stroke"].isSelected)
        let outline = XCTAttachment(screenshot: app.screenshot())
        outline.name = "PoText and Chinese glyph outlines"
        outline.lifetime = .keepAlways
        add(outline)
        app.buttons["Radial"].tap()
        let radial = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'RADIAL GRADIENT'")).firstMatch
        XCTAssertTrue(radial.waitForExistence(timeout: 4))
        for target in ["Background", "Stroke", "Combined", "Fill"] {
            app.buttons[target].tap()
            XCTAssertTrue(app.buttons[target].isSelected)
        }
    }

    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
