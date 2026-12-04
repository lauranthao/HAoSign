import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var router: IncomingFileRouter
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            CertificatesView()
                .tabItem { Label("证书", systemImage: "key.fill") }
                .tag(0)
            AppsView()
                .tabItem { Label("应用", systemImage: "square.stack.3d.up.fill") }
                .tag(1)
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
                .tag(2)
        }
        .onChange(of: router.pending) { pending in
            // A file opened from outside jumps to the tab that handles it.
            switch pending {
            case .ipa:
                selectedTab = 1
            case .p12, .mobileprovision:
                selectedTab = 0
            case .none:
                break
            }
        }
    }
}

/// Placeholder empty state shared by the Phase 1 tabs.
/// No buttons here on purpose: nothing behind them works yet,
// and a dead button is worse than an honest empty screen.
struct PlaceholderView: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
