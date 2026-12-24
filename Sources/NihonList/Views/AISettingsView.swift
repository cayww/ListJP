import SwiftUI

/// AI 释义设置：选择服务商后自动填入接口地址与常用模型；API Key 仅保存在系统钥匙串。
struct AISettingsView: View {
    @EnvironmentObject var store: AppStore

    @State private var provider: AIProvider = .deepseek
    @State private var endpoint = ""
    @State private var model = ""
    @State private var apiKey = ""
    @State private var hasKey = false
    @State private var loaded = false
    @State private var note = ""
    @State private var testing = false
    @State private var balance: AIBalance?
    @State private var balanceLoading = false
    @State private var balanceError: String?
    @State private var showClearKeyConfirm = false

    private let customModelTag = "自定义"

    var body: some View {
        Form {
            Section {
                Picker("服务商", selection: $provider) {
                    ForEach(AIProvider.selectable) { item in
                        Text(item.title).tag(item)
                    }
                }
                .onChange(of: provider) { _, newValue in
                    note = ""
                    balance = nil
                    balanceError = nil
                    if let ep = newValue.defaultEndpoint, let md = newValue.defaultModel {
                        endpoint = ep
                        model = md
                    }
                }
            }

            apiSection
            if AIService.supportsBalance(provider), hasKey || !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                balanceSection
            }

            Section {
                Button("保存") { save() }
                    .disabled(!canSave)
                Button {
                    testConnection()
                } label: {
                    HStack(spacing: 8) {
                        Text("测试连接")
                        Spacer(minLength: 8)
                        ZStack {
                            if testing {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                        .frame(width: 18, height: 18)
                    }
                }
                .disabled(!canSave || testing || !hasKeyInput)
                if hasKey {
                    Button("清除 API Key", role: .destructive) {
                        showClearKeyConfirm = true
                    }
                }
                if !note.isEmpty {
                    Text(note)
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .navigationTitle("AI 释义")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            load()
            if AIService.supportsBalance(provider), hasKey, balance == nil, !balanceLoading {
                fetchBalance()
            }
        }
        .alert("清除 API Key？", isPresented: $showClearKeyConfirm) {
            Button("清除", role: .destructive) {
                KeychainStore.deleteAIKey()
                apiKey = ""
                hasKey = false
                balance = nil
                balanceError = nil
                note = "已清除 API Key"
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将从系统钥匙串移除当前 AI 服务的 API Key，可随时重新填写。")
        }
    }

    private var balanceSection: some View {
        Section {
            HStack(spacing: 12) {
                Group {
                    if let balance {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(balance.formattedAmount)
                                .font(.system(size: 20, weight: .semibold))
                                .monospacedDigit()
                            if let detail = balance.detail, !detail.isEmpty {
                                Text(detail)
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                            }
                        }
                    } else if let balanceError {
                        Text(balanceError)
                            .font(.system(size: 14))
                            .foregroundColor(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("未查询")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                }
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    Button {
                        fetchBalance()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .buttonStyle(.borderless)
                    .disabled(balanceLoading || !(hasKey || !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    .accessibilityLabel("刷新余额")
                    ZStack {
                        if balanceLoading {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    .frame(width: 18, height: 18)
                }
            }
        } header: {
            Text("账户余额")
        }
    }

    private func fetchBalance() {
        let entered = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = entered.isEmpty ? (KeychainStore.readAIKey() ?? "") : entered
        guard !key.isEmpty else {
            balanceError = "请先填写并保存 API Key"
            return
        }
        let targetProvider = provider
        balanceLoading = true
        Task {
            do {
                let result = try await AIService.fetchBalance(provider: targetProvider, apiKey: key)
                if provider == targetProvider {
                    balance = result
                    balanceError = nil
                }
            } catch {
                if provider == targetProvider {
                    balanceError = error.localizedDescription
                }
            }
            balanceLoading = false
        }
    }

    private var apiSection: some View {
        Group {
            Section {
                TextField("接口地址", text: $endpoint)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if provider.models.isEmpty {
                    TextField("模型名称", text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } else {
                    Picker("模型", selection: modelSelection) {
                        ForEach(provider.models, id: \.self) { name in
                            Text(name).tag(name)
                        }
                        Text(customModelTag).tag(customModelTag)
                    }
                    if !provider.models.contains(model) {
                        TextField("模型名称", text: $model)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }
            } header: {
                Text(provider == .custom ? "OpenAI 兼容接口" : "\(provider.title) 接口")
            }

            Section {
                SecureField(hasKey ? "已保存，输入新 Key 可替换" : "API Key", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if let url = provider.keyPageURL {
                    Link(destination: url) {
                        Label("获取 \(provider.title) API Key", systemImage: "arrow.up.right.square")
                    }
                }
            } header: {
                Text("API Key")
            }
        }
    }

    private var modelSelection: Binding<String> {
        Binding(
            get: { provider.models.contains(model) ? model : customModelTag },
            set: { value in
                if value == customModelTag {
                    if provider.models.contains(model) { model = "" }
                } else {
                    model = value
                }
            }
        )
    }

    private var canSave: Bool {
        !endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasKeyInput: Bool {
        hasKey || !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let settings = store.settings
        provider = settings.aiProvider
        endpoint = settings.aiEndpoint
        model = settings.aiModel
        hasKey = KeychainStore.hasAIKey()
    }

    private func save() {
        let ep = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let md = model.trimmingCharacters(in: .whitespacesAndNewlines)
        store.updateSettings { s in
            s.aiEndpoint = ep
            s.aiModel = md
        }
        if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            KeychainStore.saveAIKey(apiKey)
            apiKey = ""
            balance = nil
            balanceError = nil
        }
        hasKey = KeychainStore.hasAIKey()
        note = "已保存"
        if AIService.supportsBalance(provider), hasKey, balance == nil, !balanceLoading {
            fetchBalance()
        }
    }

    private func testConnection() {
        save()
        testing = true
        note = ""
        let settings = store.settings
        Task {
            do {
                let reply = try await AIService.testConnection(settings: settings)
                note = "连接正常：\(reply.prefix(20))"
            } catch {
                note = "连接失败：\(error.localizedDescription)"
            }
            testing = false
        }
    }
}
