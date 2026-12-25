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

// MARK: - 搜索防抖

private struct DebouncedSearchModifier: ViewModifier {
    let query: String
    let delay: Duration
    let perform: (String) -> Void

    func body(content: Content) -> some View {
        content.task(id: query) {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            // 输入停顿一会儿再检索；清空搜索时立即生效，不等防抖。
            if !trimmed.isEmpty {
                do {
                    try await Task.sleep(for: delay)
                } catch {
                    return
                }
            }
            guard !Task.isCancelled else { return }
            perform(trimmed)
        }
    }
}

extension View {
    /// 给本地搜索加防抖：输入变化会取消上一次未完成的检索，停顿 `delay` 后再执行 `perform`。
    func onDebouncedSearch(
        _ query: String,
        delay: Duration = .milliseconds(220),
        perform: @escaping (String) -> Void
    ) -> some View {
        modifier(DebouncedSearchModifier(query: query, delay: delay, perform: perform))
    }
}