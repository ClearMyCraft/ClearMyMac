import Foundation
import ScanningCore

public struct UninstallScanResults: Sendable {
    public let applications: [InstalledApplication]
    public let leftovers: [Leftover]

    public init(applications: [InstalledApplication], leftovers: [Leftover]) {
        self.applications = applications
        self.leftovers = leftovers
    }
}

public struct UninstallScanner: Sendable {
    public let mapper: ApplicationsMapper
    public let locator: LeftoverLocator

    public init(mapper: ApplicationsMapper = ApplicationsMapper(), locator: LeftoverLocator = LeftoverLocator()) {
        self.mapper = mapper
        self.locator = locator
    }

    public func scan(sink: ProgressSink) async throws -> UninstallScanResults {
        await sink.report(0.02, "Listing applications…")
        // Fast ~3 ms Info.plist pass lets leftover scanning and .app bundle sizing run 100% in parallel!
        let preinstalledIDs = ApplicationsMapper.quickInstalledBundleIDs()

        async let appsTask = mapper.locateApplications(sink: Self.scope(sink, 0.05, 0.65))
        async let leftoversTask = locator.locateLeftovers(
            installedBundleIDs: preinstalledIDs,
            sink: Self.scope(sink, 0.70, 0.28)
        )

        let (applications, rawLeftovers) = await (appsTask, leftoversTask)
        let finalIDs = preinstalledIDs.union(applications.compactMap(\.bundleID))
        let leftovers = finalIDs.count == preinstalledIDs.count
            ? rawLeftovers
            : rawLeftovers.filter { !LeftoverLocator.belongsToInstalledApp($0.bundleID, installed: finalIDs) }

        await sink.report(1, "Scan complete")
        return UninstallScanResults(applications: applications, leftovers: leftovers)
    }

    static func scope(_ sink: ProgressSink, _ base: Double, _ span: Double) -> ProgressSink {
        ProgressSink(minInterval: 0.06) { fraction, text in
            await sink.report(base + span * fraction, text)
        }
    }
}
