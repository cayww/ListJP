import SwiftUI
import WebKit

/// 在 App 内用 WKWebView 打开在线词典结果，支持前进/后退/刷新与站内新窗口跳转。
struct OnlineDictionaryWebView: View {
    let title: String
    let url: URL?
    @StateObject private var model = WebViewModel()

    var body: some View {
        Group {
            if let url {
                DictionaryWebView(url: url, model: model)
                    .overlay(alignment: .center) {
                        if model.isLoading {
                            ProgressView()
                                .padding(14)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .overlay {
                        if let errorText = model.errorText {
                            VStack(spacing: 10) {
                                Image(systemName: "wifi.exclamationmark")
                                    .font(.system(size: 30))
                                    .foregroundColor(.secondary)
                                Text(errorText)
                                    .font(.system(size: 15))
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.center)
                                Button("重试") { model.reload() }
                                    .buttonStyle(.bordered)
                            }
                            .padding(24)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color(.systemBackground))
                        }
                    }
            } else {
                ContentUnavailableView("链接无效", systemImage: "exclamationmark.triangle")
            }
        }
        .navigationTitle((model.pageTitle?.isEmpty == false ? model.pageTitle : nil) ?? title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                Button {
                    model.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!model.canGoBack)

                Button {
                    model.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!model.canGoForward)

                Spacer()

                Button {
                    model.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
    }
}

private final class WebViewModel: ObservableObject {
    weak var webView: WKWebView?
    private var loadedURL: URL?

    @Published var isLoading = false
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var pageTitle: String?
    @Published var errorText: String?

    func setWebView(_ webView: WKWebView) {
        self.webView = webView
    }

    func loadIfNeeded(url: URL) {
        guard loadedURL != url else { return }
        loadedURL = url
        DispatchQueue.main.async { [weak self] in
            self?.load(url)
        }
    }

    func load(_ url: URL) {
        errorText = nil
        isLoading = true
        webView?.load(URLRequest(url: url))
    }

    func goBack() {
        webView?.goBack()
    }

    func goForward() {
        webView?.goForward()
    }

    func reload() {
        if let webView, webView.url != nil {
            errorText = nil
            isLoading = true
            webView.reload()
        } else if let loadedURL {
            load(loadedURL)
        }
    }

    func refreshState() {
        guard let webView else { return }
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        if let title = webView.title, !title.isEmpty {
            pageTitle = title
        }
    }
}

private struct DictionaryWebView: UIViewRepresentable {
    let url: URL
    let model: WebViewModel

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.keyboardDismissMode = .onDrag
        model.setWebView(webView)
        model.loadIfNeeded(url: url)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        model.setWebView(webView)
        model.loadIfNeeded(url: url)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let model: WebViewModel

        init(model: WebViewModel) {
            self.model = model
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            model.isLoading = true
            model.errorText = nil
            model.refreshState()
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            model.refreshState()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            model.isLoading = false
            model.errorText = nil
            model.refreshState()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handle(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handle(error)
        }

        private func handle(_ error: Error) {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                return
            }
            model.isLoading = false
            model.refreshState()
            model.errorText = "网页加载失败：\(error.localizedDescription)"
        }

        /// 处理 target="_blank" 或 window.open，在当前 WebView 内打开。
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }
    }
}
