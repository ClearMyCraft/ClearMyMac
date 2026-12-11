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
        let applications = await mapper.locateApplications(sink: Self.scope(sink, 0.02, 0.5))

        await sink.report(0.55, "Searching for leftovers…")
        let installed = Set(applications.compactMap(\.bundleID))
        let leftovers = await locator.locateLeftovers(
            installedBundleIDs: installed,
            sink: Self.scope(sink, 0.55, 0.4)
        )

        await sink.report(1, "Scan complete")
        return UninstallScanResults(applications: applications, leftovers: leftovers)
    }

    static func scope(_ sink: ProgressSink, _ base: Double, _ span: Double) -> ProgressSink {
        ProgressSink { fraction, text in
            await sink.report(base + span * fraction, text)
        }
    }
}
