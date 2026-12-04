import SwiftUI

struct AppsView: View {
    var body: some View {
        NavigationStack {
            PlaceholderView(
                systemImage: "square.stack.3d.up.fill",
                title: "还没有应用",
                message: "从“文件”导入 IPA，签好名装到手机上。每个应用都有自己的工作区。"
            )
            .navigationTitle("应用")
        }
    }
}
