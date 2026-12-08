import SwiftUI

@main
struct KlingPoolApp: App {
    @StateObject private var store = PoolStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .task { await store.refreshAll() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: PoolStore
    @State private var tab = 0

    var body: some View {
        ZStack {
            TabView(selection: $tab) {
                NavigationStack { AccountsView() }
                    .tabItem { Label("账号", systemImage: "person.2.fill") }
                    .tag(0)

                NavigationStack { GenerateView() }
                    .tabItem { Label("生成", systemImage: "sparkles") }
                    .tag(1)

                NavigationStack { TasksView() }
                    .tabItem { Label("任务", systemImage: "list.bullet.rectangle") }
                    .tag(2)
            }
            .tint(.accentColor)

            if let t = store.toast {
                VStack {
                    Spacer()
                    Text(t)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(Color.black.opacity(0.85))
                        .clipShape(Capsule())
                        .padding(.bottom, 92)
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: store.toast)
    }
}