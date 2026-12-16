import SwiftUI

struct AboutView: View {
    private let donateURL = URL(string: "https://paypal.me/lbenh")!

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)

            VStack(spacing: 4) {
                Text("LaunchWarden").font(.title).fontWeight(.semibold)
                Text("Version \(version)").font(.callout).foregroundStyle(.secondary)
            }

            Text("See and control everything that starts with your Mac: login items, launch agents, daemons and background items, with their real target and signature.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text("by blckdvc").font(.headline)

            VStack(spacing: 8) {
                Text("Free & open-source — if you feel like it, buy me a few tokens:")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Link(destination: donateURL) {
                    Image("BuyMeTokens")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 240)
                }
                .buttonStyle(.plain)
                .help("paypal.me/lbenh")
                .pointerStyle(.link)
            }
        }
        .padding(28)
        .frame(width: 380)
    }
}
