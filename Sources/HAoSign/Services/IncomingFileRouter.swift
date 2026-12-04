import Foundation

/// Routes files opened from outside the app ("Open in HAoSign", share
/// sheet, Files) to the tab that handles them.
///
/// A certificate import needs a .p12 + .mobileprovision pair, so a single
/// incoming file only pre-selects its half; the import sheet asks for the
/// other half. An incoming .ipa goes straight to the app library.
@MainActor
final class IncomingFileRouter: ObservableObject {
    enum PendingImport: Equatable {
        case ipa(URL)
        case p12(URL)
        case mobileprovision(URL)
    }

    /// Set when a file arrives; the owning view consumes it and clears it.
    @Published var pending: PendingImport?

    func receive(_ url: URL) {
        switch url.pathExtension.lowercased() {
        case "ipa":
            pending = .ipa(url)
        case "p12", "pfx":
            pending = .p12(url)
        case "mobileprovision":
            pending = .mobileprovision(url)
        default:
            break
        }
    }

    func consume() {
        pending = nil
    }
}
