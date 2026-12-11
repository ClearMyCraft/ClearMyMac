import Foundation

public struct FileAttributes: Sendable {
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let size: Int64
    public let modified: Date?

    public init(url: URL, name: String, isDirectory: Bool, size: Int64, modified: Date?) {
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
    }
}

public protocol ScanPredicate: Sendable {
    func evaluate(_ attributes: FileAttributes) -> Bool
}

public struct AlwaysTruePredicate: ScanPredicate {
    public init() {}
    public func evaluate(_ attributes: FileAttributes) -> Bool { true }
}

public struct FileSizePredicate: ScanPredicate {
    public let minimumBytes: Int64
    public init(minimumBytes: Int64) { self.minimumBytes = minimumBytes }
    public func evaluate(_ attributes: FileAttributes) -> Bool {
        attributes.size >= minimumBytes
    }
}

public struct FileAgePredicate: ScanPredicate {
    public let olderThan: TimeInterval
    public init(olderThan: TimeInterval) { self.olderThan = olderThan }
    public func evaluate(_ attributes: FileAttributes) -> Bool {
        guard let modified = attributes.modified else { return false }
        return Date().timeIntervalSince(modified) >= olderThan
    }
}

public struct FileNamePredicate: ScanPredicate {
    public let matches: @Sendable (String) -> Bool
    public init(matches: @escaping @Sendable (String) -> Bool) {
        self.matches = matches
    }
    public func evaluate(_ attributes: FileAttributes) -> Bool {
        matches(attributes.name)
    }
}

public struct CompoundPredicate: ScanPredicate {
    public enum Mode: Sendable { case all, any }
    public let mode: Mode
    public let predicates: [any ScanPredicate]

    public init(mode: Mode = .all, predicates: [any ScanPredicate]) {
        self.mode = mode
        self.predicates = predicates
    }

    public func evaluate(_ attributes: FileAttributes) -> Bool {
        switch mode {
        case .all: return predicates.allSatisfy { $0.evaluate(attributes) }
        case .any: return predicates.contains { $0.evaluate(attributes) }
        }
    }
}
