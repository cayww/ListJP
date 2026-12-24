import SwiftUI

/// 搜索输入框：放大镜 + 输入框 + 清空按钮，统一单词 / 例句 / 真题 / 阅读筛选的样式。
struct SearchField: View {
    let placeholder: String
    @Binding var text: String
    var fontSize: CGFloat = 16
    var verticalPadding: CGFloat = 7

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundColor(.secondary)
            TextField(placeholder, text: $text)
                .font(.system(size: fontSize))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, verticalPadding)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.card))
    }
}
