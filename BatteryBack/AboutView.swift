#if os(macOS)
import AppKit
import SwiftUI

/// Compact About window displaying app icon, name, installed version,
/// short description, a link to the GitHub repository, and copyright.
struct AboutView: View {
    private static let repositoryURL = URL(string: "https://github.com/senppie/BatteryBack")!

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "BatteryBack"
    }

    private var versionText: String {
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !version.isEmpty {
            return "Version \(version)"
        }
        return "Version Unknown"
    }

    private var copyrightText: String? {
        guard let copyright = Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String,
              !copyright.isEmpty else {
            return nil
        }
        return copyright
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

            Text("A macOS menu bar app that brings back the classic battery icon, plus battery details and power controls.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)

            Link(destination: Self.repositoryURL) {
                Label("GitHub", systemImage: "arrow.up.right.square")
                    .font(.system(size: 12, weight: .medium))
            }
            .padding(.top, 4)

            if let copyrightText {
                Text(copyrightText)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
            }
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
