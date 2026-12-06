import Testing
import Foundation
@testable import StudioCore

struct DiagramStyleTests {
    // A missing or old setting must fall back to stock PlantUML, never to a house style the user did not pick.
    @Test func unknownStoredValueIsStandard() {
        #expect(DiagramStyle(stored: nil) == .standard)
        #expect(DiagramStyle(stored: "neon") == .standard)
        #expect(DiagramStyle(stored: "calm") == .calm)
    }

    @Test func titlesMatchSettingsLabels() {
        #expect(DiagramStyle.allCases.map(\.title) == ["Default", "Calm", "Pastel", "Bold"])
    }

    // Default must leave PlantUML untouched, so no config is passed at all.
    @Test func standardHasNoConfig() {
        #expect(DiagramStyle.standard.config == nil)
    }

    @Test func houseStylesHideFootboxAndSetFont() throws {
        for style in [DiagramStyle.calm, .pastel, .bold] {
            let config = try #require(style.config)
            #expect(config.contains("hide footbox"))
            #expect(config.contains("skinparam defaultFontName \"Helvetica Neue\""))
        }
    }

    @Test func writeConfigSkipsStandard() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #expect(try DiagramStyle.standard.writeConfig(in: dir) == nil)
    }

    // Rewritten every render, so a deleted file or an edited style never leaves a stale config behind.
    @Test func writeConfigWritesAndOverwrites() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = try #require(try DiagramStyle.calm.writeConfig(in: dir))
        #expect(url.lastPathComponent == "diagram-style-calm.config")
        try "stale".write(to: url, atomically: true, encoding: .utf8)
        _ = try DiagramStyle.calm.writeConfig(in: dir)
        #expect(try String(contentsOf: url, encoding: .utf8) == DiagramStyle.calm.config)
    }
}
