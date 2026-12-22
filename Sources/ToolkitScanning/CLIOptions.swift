import Foundation

/// What `--cli` was asked to do. An option that is misspelled or missing its value is an error, so
/// a typo next to `--clean` never runs with settings the person did not ask for.
public struct CLIOptions: Equatable, Sendable {
    public var json = false
    public var clean = false
    public var projectPurge = false
    public var notify = false
    public var lowStorageGB: Int?
    public var roots: [URL]?

    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case unknownOption(String)
        case missingValue(String)
        case invalidNumber(option: String, value: String)
        case folderNotFound(String)
        case rootsWithoutProjectPurge

        public var description: String {
            switch self {
            case .unknownOption(let option): return "unknown option \(option)"
            case .missingValue(let option): return "\(option) needs a value"
            case .invalidNumber(let option, let value): return "\(option) needs a whole number above 0, not \(value)"
            case .folderNotFound(let path): return "no folder at \(path)"
            case .rootsWithoutProjectPurge: return "--roots only works together with --project-purge"
            }
        }
    }

    public init(arguments: [String]) throws {
        var dryRun = false
        var index = 0

        func values(after option: String) throws -> [String] {
            let found = arguments[(index + 1)...].prefix { !$0.hasPrefix("--") }
            guard !found.isEmpty else { throw ParseError.missingValue(option) }
            index += found.count
            return Array(found)
        }

        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--cli": break
            case "--dry-run": dryRun = true
            case "--json": json = true
            case "--clean": clean = true
            case "--project-purge": projectPurge = true
            case "--notify": notify = true
            case "--low-storage-gb":
                let found = try values(after: argument)
                guard found.count == 1, let number = Int(found[0]), number > 0 else {
                    throw ParseError.invalidNumber(option: argument, value: found.joined(separator: " "))
                }
                lowStorageGB = number
            case "--roots":
                roots = try values(after: argument).map(Self.existingFolder)
            default:
                throw ParseError.unknownOption(argument)
            }
            index += 1
        }

        guard roots == nil || projectPurge else { throw ParseError.rootsWithoutProjectPurge }
        if dryRun { clean = false }
    }

    private static func existingFolder(_ path: String) throws -> URL {
        let url = URL(fileURLWithPath: NSString(string: path).expandingTildeInPath, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ParseError.folderNotFound(path)
        }
        return url.standardizedFileURL
    }
}
