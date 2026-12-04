import SwiftUI

struct CertificatesView: View {
    var body: some View {
        NavigationStack {
            PlaceholderView(
                systemImage: "key.fill",
                title: "还没有证书",
                message: "在这里导入 .p12 证书和描述文件，之后签名就用它。证书只存在手机本地。"
            )
            .navigationTitle("证书")
        }
    }
}
