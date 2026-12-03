import Testing
@testable import TagwerkKit

@Test("S-001 Die Regel-Bibliothek ist eingebunden")
func kitIsLinked() {
    #expect(TagwerkKit.name == "TagwerkKit")
}
