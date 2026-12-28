#if os(macOS)
import AppKit
import SwiftUI

/// Compact About window displaying app icon, name, installed version,
/// short description, and a link to the GitHub repository.
struct AboutView: View {
    private static let repositoryURL = URL(string: "https://github.com/senppie/BatteryBack")!

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "BatteryBack"
    }

    private var versionText: String {
        let shortVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String

        switch (shortVersion, buildNumber) {
        case let (version?, build?) where !version.isEmpty && !build.isEmpty:
            return "Version \(version) (\(build))"
        case let (version?, _) where !version.isEmpty:
            return "Version \(version)"
        case let (_, build?) where !build.isEmpty:
            return "Build \(build)"
        default:
            return "Version Unknown"
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 80, height: 80)
                .accessibilityLabel("\(appName) app icon")

            VStack(spacing: 4) {
                Text(appName)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)

                Text(versionText)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Text("A macOS menu bar app that brings back the classic battery icon and adds quick power controls.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)

            Link(destination: Self.repositoryURL) {
                Label("github.com/senppie/BatteryBack", systemImage: "arrow.up.right.square")
                    .font(.system(size: 12, weight: .medium))
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(width: 300)
    }
}

#Preview {
    AboutView()
}
#endif
