import Foundation
import Testing
@testable import photo_cleaner

struct SupportMailTests {
    @Test func letterGoesToSupportAndNamesTheVersion() throws {
        let url = try #require(AppLinks.supportMail(to: "help@example.com", version: "1.0 (20)", system: "26.2"))
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.scheme == "mailto")
        #expect(parts.path == "help@example.com")
        #expect(parts.queryItems?.first { $0.name == "body" }?.value?.contains("CleanMe 1.0 (20) · iOS 26.2") == true)
        // Mail reads a bare «+» literally, so spaces must be percent-encoded.
        #expect(!url.absoluteString.contains("+"))
    }
}
