import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 数据备份导出/导入与重置全部数据。
struct DataSettingsView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var sync = SyncService.shared
    let onClose: () -> Void

    @State private var exportDocument: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingImportData: Data?
    @State private var confirmImport = false
    @State private var confirmReset = false
    @State private var importMessage: String?
    @State private var showSyncFolderImporter = false

    var body: some View {
        Form {
            syncSection

            Section {
                Button {
                    if let data = store.exportBackup() {
                        exportDocument = BackupDocument(data: data)
                        showExporter = true
                    }
                } label: {
                    Label("导出数据备份", systemImage: "square.and.arrow.up")
                }
                Button {
                    showImporter = true
                } label: {
                    Label("导入数据备份", systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("数据备份")
            }

            Section {
                Toggle("自动备份到「文件」", isOn: Binding(
                    get: { store.settings.autoBackupEnabled },
                    set: { enabled in
                        store.updateSettings { $0.autoBackupEnabled = enabled }
                    }
                ))
            } header: {
                Text("自动备份")
            }

            Section {
                Button("重置全部数据", role: .destructive) {
                    confirmReset = true
                }
            } header: {
                Text("重置")
            }
        }
        .navigationTitle("备份与重置")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "重置全部数据？",
            isPresented: $confirmReset,
            titleVisibility: .visible
        ) {
            Button("重置全部数据", role: .destructive) {
                store.resetAllData()
                onClose()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("所有词库的学习计划、打卡记录、考试记录、练习作答、学习统计、生词本、手动添加的单词与设置都会被清空，且无法恢复。")
        }
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .json,
            defaultFilename: backupFileName
        ) { result in
            switch result {
            case .success:
                importMessage = "备份已导出。"
            case .failure(let error):
                importMessage = "导出失败：\(error.localizedDescription)"
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    pendingImportData = data
                    confirmImport = true
                } else {
                    importMessage = "无法读取所选文件。"
                }
            case .failure(let error):
                importMessage = "导入失败：\(error.localizedDescription)"
            }
        }
        .confirmationDialog(
            "导入备份并覆盖当前数据？",
            isPresented: $confirmImport,
            titleVisibility: .visible
        ) {
            Button("导入并覆盖", role: .destructive) {
                if let data = pendingImportData, store.importBackup(from: data) {
                    importMessage = "导入成功，已恢复学习数据。"
                } else {
                    importMessage = "该文件不是有效的备份文件。"
                }
                pendingImportData = nil
            }
            Button("取消", role: .cancel) { pendingImportData = nil }
        } message: {
            Text("当前的全部学习数据、练习作答与设置将被备份文件中的内容替换。")
        }
        .alert("数据备份", isPresented: Binding(
            get: { importMessage != nil },
            set: { if !$0 { importMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(importMessage ?? "")
        }
        .sheet(isPresented: $showSyncFolderImporter) {
            FolderPicker(
                onPick: { url in
                    sync.connect(to: url)
                    showSyncFolderImporter = false
                },
                onCancel: {
                    showSyncFolderImporter = false
                }
            )
            .ignoresSafeArea()
        }
    }

    private var syncSection: some View {
        Section {
            Toggle("iCloud 同步", isOn: Binding(
                get: { sync.enabled },
                set: { on in
                    if on {
                        if !sync.enableFromSavedFolder() {
                            showSyncFolderImporter = true
                        }
                    } else {
                        sync.forgetFolder()
                    }
                }
            ))
            if sync.enabled {
                if sync.connected {
                    LabeledContent("同步文件夹") {
                        Text(sync.folderName)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if let last = sync.lastSyncedAt {
                        LabeledContent("上次同步", value: syncStatusText(last))
                    }
                    Button {
                        sync.syncNow()
                    } label: {
                        HStack(spacing: 8) {
                            Text("立即同步")
                            Spacer(minLength: 8)
                            ZStack {
                                if sync.isSyncing {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                            }
                            .frame(width: 18, height: 18)
                        }
                    }
                    .disabled(sync.isSyncing)
                    Button("更换文件夹") { showSyncFolderImporter = true }
                } else {
                    Button("选择同步文件夹") { showSyncFolderImporter = true }
                }
                if let error = sync.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundColor(.red)
                }
            } else if let error = sync.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundColor(.red)
                Button("选择同步文件夹") { showSyncFolderImporter = true }
            }
        } header: {
            Text("iCloud 同步")
        } footer: {
            Text("首次使用先在「文件」App 的 iCloud Drive 新建一个文件夹并选择它；其他设备（同账号或共享文件夹）都选择包含 Devices 的同一层父目录，不要选 Devices 本身或各自账号里的同名副本。")
        }
    }

    private func syncStatusText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = Calendar.current.isDateInToday(date) ? "今天 HH:mm" : "MM-dd HH:mm"
        let time = formatter.string(from: date)
        if let outcome = sync.lastOutcome, !outcome.isEmpty {
            return "\(time) · \(outcome)"
        }
        return time
    }

    private var backupFileName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return "NihonList-backup-\(formatter.string(from: Date()))"
    }
}


/// 系统文件夹选择器：独立用 sheet 承载，iPad 与 iPhone 上都能稳定弹出。
private struct FolderPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let parent: FolderPicker

        init(_ parent: FolderPicker) {
            self.parent = parent
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first {
                parent.onPick(url)
            } else {
                parent.onCancel()
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}
