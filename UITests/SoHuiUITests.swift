import XCTest

final class SoHuiUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testLaunchShowsFourMainTabsAndAllowsNavigation() throws {
        let app = XCUIApplication()
        app.launch()

        let homeTab = app.tabBars.buttons["Trang chủ"]
        let groupsTab = app.tabBars.buttons["Dây hụi"]
        let membersTab = app.tabBars.buttons["Hụi viên"]
        let settingsTab = app.tabBars.buttons["Cài đặt"]

        XCTAssertTrue(homeTab.waitForExistence(timeout: 5))
        XCTAssertTrue(groupsTab.exists)
        XCTAssertTrue(membersTab.exists)
        XCTAssertTrue(settingsTab.exists)

        // Mở Cài đặt -> Bật dữ liệu mẫu -> Kiểm tra dây hụi mẫu xuất hiện
        settingsTab.tap()
        let demoSwitch = app.switches.firstMatch
        if demoSwitch.waitForExistence(timeout: 3), (demoSwitch.value as? String) == "0" {
            demoSwitch.tap()
        }

        groupsTab.tap()
        XCTAssertTrue(app.staticTexts["Hụi tháng 1 triệu"].waitForExistence(timeout: 4))
    }
}
