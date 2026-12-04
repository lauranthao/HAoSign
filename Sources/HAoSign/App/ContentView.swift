import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            CertificatesView()
                .tabItem { Label("证书", systemImage: "key.fill") }
            AppsView()
                .tabItem { Label("应用", systemImage: "square.stack.3d.up.fill") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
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
