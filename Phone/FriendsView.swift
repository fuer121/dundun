import SwiftUI

struct FriendsView: View {
    private enum Section: String, CaseIterable {
        case races = "竞赛", ranking = "排行榜", people = "好友管理"
    }
    @EnvironmentObject private var store: WorkoutStore
    @Environment(\.scenePhase) private var phase
    let session: LoginSession
    @State private var data: FriendList?
    @State private var section: Section?
    @State private var adding = false
    @State private var loading = false
    @State private var message: String?
    @State private var draft: RaceDraft?
    @State private var searchResult: FriendSearchResult?
    @State private var resultRound: String?

    var body: some View {
        let cutoff = nextCutoff
        Group {
            if let resultRound, store.login == session,
               let game = data?.competitions(myAvatar: store.accounts.active.member?.avatar).first(where: { $0.round == resultRound && $0.state == .finished }) {
                RaceSettlement(game: game, send: send) { self.resultRound = nil }
            } else {
                home
            }
        }
        .disabled(loading)
        .overlay { if loading && data == nil { ProgressView() } }
        .task { await perform(.init(action: "list")) }
        .task(id: cutoff) {
            guard let cutoff else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, cutoff.timeIntervalSinceNow + 1)))
                refresh()
            } catch {}
        }
        .onChange(of: phase) { _, value in if value == .active { refresh() } }
        .onChange(of: store.syncing) { _, syncing in
            if !syncing && (data?.board != nil || data?.competitions().contains { $0.state == .active } == true) {
                refresh()
            }
        }
        .sheet(item: $draft) { initial in
            if let data {
                RaceComposer(friends: data.friends, supportsGroups: data.races != nil, initial: initial) { command in
                    section = .races
                    send(command)
                }
            }
        }
        .alert("好友", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var nextCutoff: Date? {
        guard let data else { return nil }
        let now = Date.now
        let games = data.competitions()
        var deadlines = games.filter { $0.state != .finished && $0.end > now }.map(\.end)
        if data.board != nil || games.contains(where: { $0.state == .active }),
           let midnight = FriendRace.calendar.dateInterval(of: .day, for: now)?.end {
            deadlines.append(midnight)
        }
        return deadlines.min()
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.horizontal, Spacing.page).padding(.top, Spacing.page)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.group) {
                        if let data, store.login == session {
                            content(data)
                        } else if !loading {
                            Button("重新加载好友") { refresh() }.buttonStyle(PillStyle())
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(Spacing.page).id("top")
                }
                .id(section)
                .scrollDismissesKeyboard(.interactively)
                .refreshable { await perform(.init(action: "list")) }
                .onChange(of: adding) { _, value in
                    if value { proxy.scrollTo("top", anchor: .top) }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                PageTitle("好友")
                if section == .people && adding {
                    Button("收起查找") { adding = false; searchResult = nil }
                        .font(.subheadline.bold()).frame(minHeight: 44)
                } else {
                    Button { showSearch() } label: {
                        Label("添加好友", systemImage: "person.badge.plus").font(.subheadline.bold())
                            .fixedSize().frame(minHeight: 44)
                    }.disabled(data == nil)
                }
            }
            HStack(spacing: 24) {
                ForEach(Section.allCases, id: \.self) { item in
                    Button { section = item } label: {
                        HStack(spacing: 5) {
                            Text(item.rawValue)
                            let count = pendingCount(for: item)
                            if count > 0 {
                                Text(String(count)).font(.caption2.bold()).foregroundStyle(Color.canvas)
                                    .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                                    .background(Color.ink, in: Capsule())
                                    .accessibilityLabel("\(count) 条待处理")
                            }
                        }.lineLimit(1).minimumScaleFactor(0.75).textTab(active: section == item)
                    }
                }
            }
        }
    }

    private func pendingCount(for item: Section) -> Int {
        guard let data else { return 0 }
        switch item {
        case .people: return data.people.filter { $0.state == "incoming" }.count
        case .races: return data.competitions().filter { $0.state == .received }.count
        case .ranking: return 0
        }
    }

    @ViewBuilder private func content(_ data: FriendList) -> some View {
        switch section ?? .ranking {
        case .races:
            FriendRaces(games: data.competitions(myAvatar: store.accounts.active.member?.avatar), hasFriends: !data.friends.isEmpty,
                        add: showSearch, compose: compose, send: send,
                        settle: { resultRound = $0 })
        case .ranking:
            FriendRanking(data: data, mine: data.myNumber ?? store.accounts.active.member?.number, send: send)
        case .people:
            FriendRoster(data: data, adding: adding, result: $searchResult, compose: compose, send: send)
        }
    }

    private func showSearch() {
        section = .people
        adding = true
    }

    private func compose(_ link: String?) {
        draft = RaceDraft(link: link)
    }

    private func refresh() { send(.init(action: "list")) }
    private func send(_ command: FriendCommand) { Task { await perform(command) } }

    @MainActor private func perform(_ command: FriendCommand) async {
        guard !loading, store.login == session else { return }
        loading = true
        defer { loading = false }
        do {
            let result: FriendList = try await AccountAPI.post("friends", command, session)
            guard store.login == session else { return }
            if section == nil {
                section = result.competitions().contains { $0.state == .active } ? .races : .ranking
            }
            data = result
            if command.action == "search", let number = command.number {
                searchResult = FriendSearchResult(number: number, match: result.match)
            } else if command.action == "request" {
                searchResult = nil
                adding = false
                message = "好友申请已发送。"
            }
        } catch AccountError.expired {
            store.syncAccount(checkSession: true)
            message = "登录已过期，请重新登录。"
        } catch AccountError.profileRequired {
            guard store.login == session else { return }
            // Reload the server profile so the app can present the nickname editor.
            try? await store.refreshMember(for: session)
            if store.login == session, store.accounts.hasCompletedProfile {
                message = "请先到「我的 → 账户管理 → 头像与昵称」保存昵称，再使用好友功能。"
            }
        } catch AccountError.limited {
            message = "操作过于频繁或邀请数量已达上限，请稍后再试。"
        } catch AccountError.rejected where command.action == "ranking" {
            message = "服务暂不支持更改排行榜设置，当前状态未变。"
        } catch AccountError.conflict {
            if let latest: FriendList = try? await AccountAPI.post("friends", FriendCommand(action: "list"), session),
               store.login == session { data = latest }
            searchResult = nil
            message = "好友或竞赛状态已变化，请查看最新列表。"
        } catch {
            if !Task.isCancelled { message = "暂时无法连接，请下拉刷新后重试。" }
        }
    }
}

struct FriendButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var fill: Color = .ink
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.bold()).foregroundStyle(Color.canvas)
            .padding(.horizontal, 16).frame(minHeight: 44).background(fill, in: Capsule())
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
    }
}
