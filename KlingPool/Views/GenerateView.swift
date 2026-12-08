import SwiftUI

struct GenerateView: View {
    @EnvironmentObject private var store: PoolStore

    @State private var prompt = ""
    @State private var kind: TaskKind = .video
    @State private var hq = false
    @State private var model = "1.6"
    @State private var duration = 5
    @State private var imageURL = ""
    @State private var negative = ""

    private let models = ["1.0", "1.5", "1.6", "2.1"]

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    StatChip(icon: "bolt.fill", label: "可用点数",
                             value: String(format: "%.1f", store.totalPoints),
                             tint: Color(red: 0.96, green: 0.62, blue: 0.2))
                    StatChip(icon: "person.2.fill", label: "可用号",
                             value: "\(store.usableCount)", tint: .accentColor)
                }

                Card {
                    Text("提示词").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    PromptField(text: $prompt, placeholder: "描述你想要的画面和动作…")

                    Picker("类型", selection: $kind) {
                        ForEach(TaskKind.allCases, id: \.self) { k in
                            Text(k.label).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if kind == .video {
                    Card {
                        Text("视频参数").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)

                        HStack {
                            Text("模型").font(.system(size: 14))
                            Spacer()
                            Picker("", selection: $model) {
                                ForEach(models, id: \.self) { Text($0).tag($0) }
                            }
                            .pickerStyle(.menu)
                        }

                        HStack {
                            Text("时长").font(.system(size: 14))
                            Spacer()
                            Picker("", selection: $duration) {
                                Text("5 秒").tag(5)
                                Text("10 秒").tag(10)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 160)
                        }

                        Toggle("高质量模式", isOn: $hq)

                        TextField("首帧图片地址（图生视频，可留空）", text: $imageURL, axis: .vertical)
                            .lineLimit(2...4)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .font(.system(size: 13))
                    }
                }

                Card {
                    Text("反向提示词").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("不要出现的内容（可留空）", text: $negative, axis: .vertical)
                        .lineLimit(2...4)
                        .font(.system(size: 14))
                }

                Button {
                    Task {
                        await store.generate(prompt: prompt, kind: kind,
                                             imageURL: imageURL.trimmingCharacters(in: .whitespaces),
                                             hq: hq, model: model, duration: duration,
                                             negative: negative)
                    }
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(LinearGradient(colors: [.accentColor, .accentColor.opacity(0.8)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(height: 50)
                        if store.busy {
                            VStack(spacing: 2) {
                                ProgressView().tint(.white)
                                if let p = store.progress {
                                    Text(p).font(.system(size: 10)).foregroundStyle(.white.opacity(0.85))
                                }
                            }
                        } else {
                            Label("开始生成", systemImage: "sparkles")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(store.busy)

                Text(store.usableCount == 0
                     ? "没有可用账号，先去「账号」页添加并刷新额度"
                     : "自动挑剩余点数最高的账号，失败会换下一个")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)

                if store.busy, let p = store.progress {
                    Text(p).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("生成")
        .hideKeyboard()
    }
}