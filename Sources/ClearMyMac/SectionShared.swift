import SwiftUI

struct SectionDoneView: View {
    let freed: Int64
    let removed: Int
    let failed: Int
    let what: String
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            SuccessBadge()
            VStack(spacing: 8) {
                Text("\(Theme.byteString(freed)) removed")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textGradient)
                if failed > 0 {
                    Text("\(removed) \(what) removed · \(failed) couldn't be (permission denied).")
                        .font(.system(size: 14))
                        .foregroundStyle(.orange)
                } else {
                    Text("All \(what) removed.")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Button("Done", action: onDone)
                .controlSize(.large)
                .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SectionFailureView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 52))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 60)
            Button("Try Again", action: onRetry)
                .controlSize(.large)
                .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
