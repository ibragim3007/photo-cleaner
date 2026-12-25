import Foundation
import Testing
@testable import photo_cleaner

struct SupportMailTests {
    @Test func letterGoesToSupportAndNamesTheVersionAndCustomer() throws {
        let url = try #require(AppLinks.supportMail(
            to: "help@example.com", version: "1.0 (20)", system: "26.2", revenueCatID: "$RCAnonymousID:test"
        ))
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.scheme == "mailto")
        #expect(parts.path == "help@example.com")
        let body = try #require(parts.queryItems?.first { $0.name == "body" }?.value)
        #expect(body.hasSuffix("CleanMe 1.0 (20) · iOS 26.2\nRevenueCat ID: $RCAnonymousID:test"))
        // Mail reads a bare «+» literally, so spaces must be percent-encoded.
        #expect(!url.absoluteString.contains("+"))
    }

    @Test func letterWithoutACustomerIDLeavesTheLineOut() throws {
        let url = try #require(AppLinks.supportMail(
            to: "help@example.com", version: "1.0 (20)", system: "26.2", revenueCatID: nil
        ))
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let body = try #require(parts.queryItems?.first { $0.name == "body" }?.value)
        #expect(body.hasSuffix("CleanMe 1.0 (20) · iOS 26.2"))
    }
}
