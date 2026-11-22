import Testing
@testable import StudioCore

struct AppIconStyleTests {
    @Test func offersDefaultDarkTintedInOrder() {
        #expect(AppIconStyle.allCases.map(\.title) == ["Default", "Dark", "Tinted"])
    }

    @Test func defaultUsesTheBundleIcon() {
        #expect(AppIconStyle.standard.resource == nil)
        #expect(AppIconStyle.dark.resource == "AppIcon-Dark.png")
        #expect(AppIconStyle.tinted.resource == "AppIcon-Tinted.png")
    }

    @Test func unknownStoredValueFallsBackToDefault() {
        #expect(AppIconStyle(stored: "dark") == .dark)
        #expect(AppIconStyle(stored: "sparkly") == .standard)
        #expect(AppIconStyle(stored: nil) == .standard)
    }
}
