import SwiftUI

struct AccountsView: View {
    @EnvironmentObject private var store: PoolStore
    @State private var showAdd = false
    @State private var pendingDelete: KlingAccount?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    StatChip(icon: "bolt.fill", label: "合计点数",
                             value: String(format: "%.1f", store.totalPoints),
                             tint: Color(red: 0.96, green: 0.62, blue: 0.2))
                    StatChip(icon: "checkmark.seal.fill", label: "可用账号",
                             value: "\(store.usableCount)/\(store.accounts.count)",
                             tint: Color(red: 0.2, green: 0.72, blue: 0.55))
                }

                Card {
                    HStack(spacing: 10) {
                        Button {
                            Task { await store.refreshAll() }
                        } label: {
                            Label("刷新额度", systemImage: "arrow.clockwise")
                                .font(.system(size: 14, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color.accentColor.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 11))
                        }
                        .buttonStyle(.plain)
                        .disabled(store.refreshing)

                        Button {
                            Task { await store.claimDailyAll() }
                        } label: {
                            Label("领免费点", systemImage: "gift")
                                .font(.system(size: 14, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color(red: 0.2, green: 0.72, blue: 0.55).opacity(0.14))
                                .clipShape(RoundedRectangle(cornerRadius: 11))
                        }
                        .buttonStyle(.plain)
                        .disabled(store.busy)
                    }
                }

                if store.accounts.isEmpty {
                    EmptyState(icon: "person.badge.plus", text: "还没有账号，点右上角添加")
                } else {
                    ForEach(store.accounts) { acc in
                        accountRow(acc)
                    }
                }

                Text("额度用完或提交失败会自动冷却 30 分钟\n生成时按剩余点数从高到低自动选号")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 6)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("号池")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showAdd = true } label: { Image(systemName: "plus.circle.fill") }
            }
        }
        .refreshable { await store.refreshAll() }
        .sheet(isPresented: $showAdd) { AddAccountView() }
        .alert("删除账号", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )) {
            Button("取消", role: .cancel) { pendingDelete = nil }
            Button("删除", role: .destructive) {
                if let a = pendingDelete { store.deleteAccount(a) }
                pendingDelete = nil
            }
        } message: {
            Text(pendingDelete?.email ?? "")
        }
    }

    private func accountRow(_ acc: KlingAccount) -> some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(statusColor(acc).opacity(0.16))
                        .frame(width: 40, height: 40)
                    Text(String(acc.email.prefix(1)).uppercased())
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(statusColor(acc))
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(acc.email)
                            .font(.system(size: 14.5, weight: .semibold))
                            .lineLimit(1)
                        Text(acc.region == "intl" ? "国际" : "国内")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color(uiColor: .tertiarySystemFill))
                            .clipShape(Capsule())
                    }

                    HStack(spacing: 10) {
                        Text("\(acc.pointsText) 点")
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundStyle(statusColor(acc))
                        if acc.isCooling {
                            Label("冷却 \(acc.coolingMinutes)分", systemImage: "snowflake")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        if !acc.lastError.isEmpty {
                            Text(acc.lastError)
                                .font(.system(size: 11))
                                .foregroundStyle(.red.opacity(0.8))
                                .lineLimit(1)
                        }
                    }

                    if !acc.note.isEmpty {
                        Text(acc.note)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)
            }
        }
        .contextMenu {
            Button(role: .destructive) { pendingDelete = acc } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                pendingDelete = acc
            } label: { Label("删除", systemImage: "trash") }
        }
    }

    private func statusColor(_ acc: KlingAccount) -> Color {
        if acc.isCooling { return .orange }
        if (acc.points ?? 0) <= 0 { return .red }
        return Color(red: 0.2, green: 0.72, blue: 0.55)
    }
}

// MARK: - 添加账号

struct AddAccountView: View {
    @EnvironmentObject private var store: PoolStore
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var password = ""
    @State private var cookie = ""
    @State private var note = ""
    @State private var region = "auto"
    @State private var mode = 0          // 0 邮箱密码 / 1 cookie
    @State private var working = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Picker("登录方式", selection: $mode) {
                    Text("邮箱密码").tag(0)
                    Text("Cookie").tag(1)
                }
                .pickerStyle(.segmented)

                Section {
                    if mode == 0 {
                        TextField("邮箱", text: $email)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.emailAddress)
                        SecureField("密码", text: $password)
                    } else {
                        TextField("粘贴整段 cookie", text: $cookie, axis: .vertical)
                            .lineLimit(3...8)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("账号标识（随便填，用于区分）", text: $email)
                    }
                } header: {
                    Text(mode == 0 ? "账号" : "Cookie")
                }

                Section {
                    Picker("地区", selection: $region) {
                        Text("自动").tag("auto")
                        Text("国内版").tag("cn")
                        Text("国际版").tag("intl")
                    }
                    TextField("备注（可选）", text: $note)
                }

                Section {
                    Text("密码只存在本机的钥匙串里，不会上传。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("添加账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        save()
                    } label: {
                        if working { ProgressView() } else { Text("添加").bold() }
                    }
                    .disabled(working || email.isEmpty)
                }
            }
            .alert("提示", isPresented: Binding(
                get: { errorText != nil },
                set: { if !$0 { errorText = nil } }
            )) {
                Button("好", role: .cancel) { errorText = nil }
            } message: {
                Text(errorText ?? "")
            }
        }
    }

    private func save() {
        working = true
        Task {
            defer { working = false }
            let ok = await store.addAccount(
                email: email.trimmingCharacters(in: .whitespaces),
                password: password,
                cookieString: mode == 1 ? cookie : "",
                region: region,
                note: note
            )
            if ok {
                store.show("已添加")
                dismiss()
            } else {
                let msg = store.accounts.first(where: {
                    $0.email == email.trimmingCharacters(in: .whitespaces)
                })?.lastError ?? "登录失败"
                errorText = msg
            }
        }
    }
}