import SwiftUI

struct SectionDoneView: View {
    let freed: Int64
    let removed: Int
    let failed: Int
    let what: String
    let onDone: () -> Void
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            SuccessBadge()
            VStack(spacing: 6) {
                Text(localizer.tr("\(Theme.byteString(freed)) removed"))
                    .font(.system(size: 34, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.accent)
                if failed > 0 {
                    Text(localizer.tr("\(removed) items · \(failed) failed"))
                        .font(.system(size: 13))
                        .foregroundStyle(.orange)
                } else {
                    Text(localizer.tr("\(removed) items"))
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Button(localizer.tr("Done"), action: onDone)
                .controlSize(.large)
                .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .entrance()
    }
}

struct SectionFailureView: View {
    let message: String
    let onRetry: () -> Void
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 52))
                .foregroundStyle(.orange)
            Text(localizer.tr(message))
                .font(.system(size: 16))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 60)
            Button(localizer.tr("Try Again"), action: onRetry)
                .controlSize(.large)
                .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .entrance()
    }
}
