import SwiftUI

struct SettingsView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("关于") {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text(appVersion)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    NavigationLink("开源许可与致谢") {
                        LicenceView()
                    }
                }
            }
            .navigationTitle("设置")
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

struct LicenceView: View {
    var body: some View {
        ScrollView {
            Text("HAoSign 后续版本会在这里列出用到的第三方开源声明。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("开源许可与致谢")
        .navigationBarTitleDisplayMode(.inline)
    }
}
