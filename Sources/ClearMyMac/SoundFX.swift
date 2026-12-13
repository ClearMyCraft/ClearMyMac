import AppKit
import SwiftUI

/// Sound effects built from sounds macOS already ships (Siri, Glass, Dock
/// "poof", Finder's empty-trash crumple). They are read from the system at
/// runtime rather than bundled, and played through NSSound so nothing keeps
/// an audio engine running.
@MainActor
enum SoundFX {
    enum Effect: Hashable {
        /// A scan starts: Siri's "listening" chime.
        case launch
        /// A scan finished and results are ready: Glass.
        case scanComplete
        /// Cleaning / removing starts: the Dock "poof".
        case action
        /// A clean-up or uninstall finished: Finder's empty-trash crumple.
        case success

        var path: String {
            let base = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/"
            switch self {
            case .launch: return base + "siri/jbl_begin.caf"
            case .scanComplete: return "/System/Library/Sounds/Glass.aiff"
            case .action: return base + "dock/poof item off dock.aif"
            case .success: return base + "finder/empty trash.aif"
            }
        }
    }

    static let enabledKey = "soundEffectsEnabled"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? false
    }

    private static var lastPlayed: [Effect: Date] = [:]
    /// Keeps sounds alive until they finish (NSSound stops if deallocated).
    private static var playing: [NSSound] = []

    static func play(_ effect: Effect, volume: Float = 0.8) {
        guard isEnabled else { return }
        // Swallow accidental double-triggers of the same sound.
        let now = Date()
        if let last = lastPlayed[effect], now.timeIntervalSince(last) < 0.15 { return }
        lastPlayed[effect] = now

        // Missing on some future macOS? Then just stay quiet.
        guard let sound = NSSound(contentsOfFile: effect.path, byReference: true) else { return }
        sound.volume = volume
        playing.removeAll { !$0.isPlaying }
        playing.append(sound)
        sound.play()
    }

    /// Plays the matching sound when an engine moves between phases. Engines
    /// share case names: scanning → review/browsing/mapped → cleaning/removing/
    /// uninstalling → done/cleaned.
    static func phaseChanged<P>(from old: P, to new: P) {
        let from = caseName(old), to = caseName(new)
        guard from != to else { return }
        switch to {
        case "scanning":
            play(.launch)
        case "review", "browsing", "mapped":
            if from == "scanning" { play(.scanComplete) }
        case "cleaning", "removing", "uninstalling", "removingLeftovers":
            play(.action)
        case "done", "cleaned":
            play(.success)
        default:
            break
        }
    }

    private static func caseName<P>(_ value: P) -> String {
        let text = String(describing: value)
        return String(text.prefix { $0 != "(" })
    }
}

// MARK: - Header toggle

struct SoundToggle: View {
    @AppStorage(SoundFX.enabledKey) private var enabled = false
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        Button {
            enabled.toggle()
            if enabled { SoundFX.play(.scanComplete) }
        } label: {
            Image(systemName: enabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 22, height: 24)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glassPill)
        .help(localizer.tr("Sound effects on/off"))
    }
}
