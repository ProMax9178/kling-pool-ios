import SwiftUI
import Photos

struct TasksView: View {
    @EnvironmentObject private var store: PoolStore

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if store.tasks.isEmpty {
                    EmptyState(icon: "tray", text: "还没有生成记录")
                } else {
                    ForEach(store.tasks) { t in
                        taskRow(t)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("任务")
    }

    private func taskRow(_ t: GenTask) -> some View {
        Card {
            HStack {
                Text(t.kind.label)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(t.kind == .video ? Color.accentColor : Color.orange)
                    .clipShape(Capsule())

                Text(stateText(t.state))
                    .font(.system(size: 11))
                    .foregroundStyle(stateColor(t.state))

                Spacer()
                Text(t.createdText)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }

            Text(t.prompt)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .lineLimit(3)

            HStack {
                Label(t.accountEmail, systemImage: "person.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if !t.resultURLs.isEmpty {
                    Button {
                        save(t)
                    } label: {
                        Label("存到相册", systemImage: "square.and.arrow.down")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.plain)
                }
            }

            if !t.error.isEmpty {
                Text(t.error).font(.system(size: 11)).foregroundStyle(.red.opacity(0.85))
            }
        }
    }

    private func stateText(_ s: TaskState) -> String {
        switch s {
        case .queued: return "排队"
        case .running: return "生成中"
        case .done: return "完成"
        case .failed: return "失败"
        }
    }

    private func stateColor(_ s: TaskState) -> Color {
        switch s {
        case .done: return Color(red: 0.2, green: 0.72, blue: 0.55)
        case .failed: return .red
        default: return .secondary
        }
    }

    private func save(_ t: GenTask) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in store.show("没有相册权限") }
                return
            }
            for url in t.resultURLs {
                Task {
                    do {
                        let data = try await KlingAPI.shared.download(url)
                        if t.kind == .video {
                            let tmp = FileManager.default.temporaryDirectory
                                .appendingPathComponent(UUID().uuidString + ".mp4")
                            try data.write(to: tmp)
                            try await PHPhotoLibrary.shared().performChanges {
                                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: tmp)
                            }
                        } else if let img = UIImage(data: data) {
                            try await PHPhotoLibrary.shared().performChanges {
                                PHAssetChangeRequest.creationRequestForAsset(from: img)
                            }
                        }
                        await MainActor.run { store.show("已保存到相册") }
                    } catch {
                        await MainActor.run { store.show("保存失败：\(error.localizedDescription)") }
                    }
                }
            }
        }
    }
}