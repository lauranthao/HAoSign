import SwiftUI
import UniformTypeIdentifiers

struct AppsView: View {
    @ObservedObject private var library = AppLibrary.shared
    @EnvironmentObject private var router: IncomingFileRouter
    @State private var pickingIPA = false
    @State private var isImporting = false
    @State private var errorMessage: String?
    @State private var showingError = false

    var body: some View {
        NavigationStack {
            Group {
                if library.apps.isEmpty {
                    PlaceholderView(
                        systemImage: "square.stack.3d.up.fill",
                        title: "还没有应用",
                        message: "从“文件”导入 IPA，签好名装到手机上。每个应用都有自己的工作区。"
                    )
                } else {
                    List {
                        ForEach(library.apps) { app in
                            NavigationLink {
                                SignView(app: app)
                            } label: {
                                AppRow(app: app)
                            }
                            .swipeActions {
                                Button("删除", role: .destructive) {
                                    library.delete(app)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("应用")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if isImporting {
                        ProgressView()
                    } else {
                        Button {
                            pickingIPA = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("导入 IPA")
                    }
                }
            }
            .fileImporter(
                isPresented: $pickingIPA,
                allowedContentTypes: [UTType("com.apple.itunes.ipa") ?? .data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    importIPA(from: url)
                }
            }
            .onChange(of: router.pending) { pending in
                if case .ipa(let url) = pending {
                    router.consume()
                    importIPA(from: url)
                }
            }
            .alert("导入失败", isPresented: $showingError) {
                Button("好", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "未知错误。")
            }
        }
    }

    private func importIPA(from url: URL) {
        isImporting = true
        Task {
            do {
                _ = try await library.importIPA(from: url)
            } catch {
                errorMessage = error.localizedDescription
                showingError = true
            }
            isImporting = false
        }
    }
}

private struct AppRow: View {
    @ObservedObject private var library = AppLibrary.shared
    let app: ImportedApp

    var body: some View {
        HStack(spacing: 12) {
            AppIconImage(url: library.iconURL(for: app))
            VStack(alignment: .leading, spacing: 2) {
                Text(app.displayName)
                    .font(.headline)
                    .lineLimit(1)
                Text(app.bundleID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if !app.version.isEmpty {
                        Text(app.version)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if app.isSigned {
                        Text("已签名")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// App icon with a plain placeholder when the IPA carries no loose icon.
struct AppIconImage: View {
    let url: URL?

    var body: some View {
        Group {
            if let url, let data = try? Data(contentsOf: url),
               let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
            } else {
                Image(systemName: "app.fill")
                    .resizable()
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .background(Color.secondary.opacity(0.15))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
