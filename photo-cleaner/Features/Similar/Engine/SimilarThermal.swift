import Foundation

/// How hard the «Похожие» scan may push the phone.
///
/// Vision runs on the Neural Engine, which handles one request at a time anyway, so more
/// than a few threads mostly add CPU heat (decoding thumbnails) rather than speed.
/// As the phone warms up the scan narrows to fewer threads and, when it's hot, rests
/// between batches.
nonisolated enum SimilarThermal {
    /// Threads for the next batch.
    static func workers() -> Int {
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let cap = switch ProcessInfo.processInfo.thermalState {
        case .nominal: 3
        case .fair: 2
        default: 1
        }
        if case .critical = ProcessInfo.processInfo.thermalState {
            // Let the phone cool down a little before every batch.
            Thread.sleep(forTimeInterval: 2)
        }
        // One core short of all: with a request per core Vision can lock itself up for good
        // (see `JunkScanner`, Checking).
        return max(1, min(cores - 1, cap))
    }

    /// The phone is warm enough that the scan has slowed down — worth telling the user.
    static var isHot: Bool {
        switch ProcessInfo.processInfo.thermalState {
        case .serious, .critical: true
        default: false
        }
    }
}
