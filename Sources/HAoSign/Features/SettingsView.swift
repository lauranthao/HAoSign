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
            VStack(alignment: .leading, spacing: 16) {
                Text("HAoSign 的代码是自己写的。签名等底层能力来自下面这些开源项目，按它们的许可证使用，完整许可证文本见各自的仓库。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                LicenceEntry(
                    name: "zsign",
                    detail: "MIT License\nCopyright (c) 2026 zhlynn\n\n手机上的 IPA 签名引擎。HAoSign 以依赖的形式使用它，不改它的代码。"
                )
                LicenceEntry(
                    name: "OpenSSL",
                    detail: "Apache License 2.0\n\nzsign 依赖的加密库，负责证书与签名运算。"
                )
                LicenceEntry(
                    name: "Zip",
                    detail: "MIT License\nCopyright (c) 2015 Roy Marmelstein\n\nIPA 的解包与打包。"
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("开源许可与致谢")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LicenceEntry: View {
    let name: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name)
                .font(.headline)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}
