import Testing
import Foundation
@testable import StudioCore

@Suite struct RecentFilesTests {
    @Test func openedFileMovesToTheFrontWithoutDuplicates() {
        var recent = RecentFiles(paths: ["/v/a.puml", "/v/b.md"])
        recent.opened("/v/b.md")
        #expect(recent.paths == ["/v/b.md", "/v/a.puml"])
    }

    @Test func keepsOnlyTheNewestUpToTheCap() {
        var recent = RecentFiles()
        for name in ["a", "b", "c", "d", "e", "f"] { recent.opened("/v/\(name).md") }
        #expect(recent.paths == ["/v/f.md", "/v/e.md", "/v/d.md", "/v/c.md", "/v/b.md"])
    }

    // The sidebar must not list the file already open, nor files deleted or moved outside the app.
    @Test func shownSkipsTheOpenFileAndFilesNoLongerInTheVault() {
        let recent = RecentFiles(paths: ["/v/open.puml", "/v/gone.md", "/v/a.md", "/v/b.md", "/v/c.md"])
        let shown = recent.shown(excluding: "/v/open.puml", among: ["/v/open.puml", "/v/a.md", "/v/b.md", "/v/c.md"], limit: 2)
        #expect(shown == ["/v/a.md", "/v/b.md"])
    }
}
