import Testing
import Foundation
@testable import StudioCore

@Suite struct BookmarksTests {
    // Bookmarking is a deliberate toggle: a second click undoes it and never duplicates.
    @Test func toggleAddsOnceAndRemoves() {
        var marks = Bookmarks()
        marks.toggle("/v/a.md"); marks.toggle("/v/b.md"); marks.toggle("/v/a.md")
        #expect(marks.paths == ["/v/b.md"])
        marks.toggle("/v/a.md")
        #expect(marks.paths == ["/v/b.md", "/v/a.md"])
        #expect(marks.contains("/v/a.md"))
    }

    @Test func remapFollowsFileRename() {
        var marks = Bookmarks(paths: ["/v/a.md", "/v/b.md"])
        marks.remap(from: "/v/a.md", to: "/v/c.md")
        #expect(marks.paths == ["/v/c.md", "/v/b.md"])
    }

    // Renaming or moving a folder must keep bookmarks of the files inside it, but not of a sibling sharing the prefix.
    @Test func remapFollowsFolderRename() {
        var marks = Bookmarks(paths: ["/v/d/a.md", "/v/dx/b.md"])
        marks.remap(from: "/v/d", to: "/v/e")
        #expect(marks.paths == ["/v/e/a.md", "/v/dx/b.md"])
    }

    @Test func removeDropsFilesUnderFolder() {
        var marks = Bookmarks(paths: ["/v/d/a.md", "/v/d", "/v/dx/b.md", "/v/c.md"])
        marks.remove(under: "/v/d")
        #expect(marks.paths == ["/v/dx/b.md", "/v/c.md"])
    }

    // Files deleted or moved outside the app must not leave dead rows in the sidebar.
    @Test func shownSkipsMissingFiles() {
        let marks = Bookmarks(paths: ["/v/a.md", "/v/gone.md", "/v/b.md"])
        #expect(marks.shown(among: ["/v/a.md", "/v/b.md"]) == ["/v/a.md", "/v/b.md"])
    }
}
