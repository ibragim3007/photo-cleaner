import Foundation

extension ProcessInfo {
    /// Running for an Xcode preview or as the host of unit tests: no store, no launch counting.
    nonisolated static var isPreviewOrTest: Bool {
        let environment = processInfo.environment
        return environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
            || environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }
}
