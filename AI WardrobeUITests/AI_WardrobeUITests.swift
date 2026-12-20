import Testing
import XCUIAutomation

@MainActor
struct WardrobeNavigationTests {
    @Test func outfitSheetsReturnToTheTabThatOpenedThem() throws {
        let app = XCUIApplication()
        app.launch()
        let generate = app.buttons["Generate Outfit"].firstMatch
        try #require(generate.waitForExistence(timeout: 8))
        generate.tap()
        let generator = app.navigationBars["Generate Outfit"]
        try #require(generator.waitForExistence(timeout: 5))
        generator.buttons["Close"].tap()
        try #require(app.navigationBars["AI Wardrobe"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Outfits"].tap()
        app.buttons["Generate Outfit"].firstMatch.tap()
        try #require(generator.waitForExistence(timeout: 5))
        generator.buttons["Close"].tap()
        try #require(app.navigationBars["Outfits"].waitForExistence(timeout: 5))

        for title in ["Create Outfit", "Calendar"] {
            app.buttons[title].firstMatch.tap()
            let sheet = app.navigationBars[title]
            try #require(sheet.waitForExistence(timeout: 5))
            sheet.buttons["Close"].tap()
            try #require(app.navigationBars["Outfits"].waitForExistence(timeout: 5))
        }

        app.tabBars.buttons["Wardrobe"].tap()
        #expect(app.navigationBars["Wardrobe"].exists)
        app.navigationBars["Wardrobe"].buttons["Add Clothing"].tap()
        try #require(app.navigationBars["Add Clothing"].waitForExistence(timeout: 5))
        #expect(app.buttons["Choose Photo"].exists)
        #expect(app.buttons["Take Photo"].exists)
        app.navigationBars["Add Clothing"].buttons["Cancel"].tap()

        app.tabBars.buttons["Settings"].tap()
        #expect(app.navigationBars["Settings"].exists)
        #expect(app.staticTexts["Privacy"].exists)
    }
}
