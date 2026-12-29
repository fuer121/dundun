import SwiftUI

private struct Challenge: Decodable {
    let round: String
    let state: String
    let deadline: TimeInterval
    let mine: Int
    let theirs: Int
}

private struct FriendCard: Decodable {
    let number: String
    let nickname: String
    let avatar: String?
    let link: String?
    let state: String?
    let challenge: Challenge?
}

private struct FriendList: Decodable {
    let discoverable: Bool
    let people: [FriendCard]
    let match: FriendCard?
}

private struct FriendCommand: Encodable {
    let action: String
    var number: String?
    var link: String?
    var enabled: Bool?
    var round: String?
}

struct FriendsView: View {
    @EnvironmentObject private var store: WorkoutStore
    @Environment(\.scenePhase) private var phase
    let session: LoginSession
    @State private var data: FriendList?
    @State private var number = ""
    @State private var searched = ""
    @State private var loading = false
    @State private var message: String?
    @State private var removing: FriendCard?
    @State private var selected: FriendCard?
    @State private var copied = false
    @FocusState private var editing: Bool

    private var mine: String? { store.accounts.active.member?.number }
    private func people(_ state: String) -> [FriendCard] {
        data?.people.filter { $0.state == state } ?? []
    }

    var body: some View {
        challengeList
        .confirmationDialog("移除好友「\(removing?.nickname ?? "")」？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { person in
            Button("移除好友", role: .destructive) { send(.init(action: "remove", link: person.link)) }
            Button("取消", role: .cancel) {}
        }
        .alert("好友", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var challengeList: some View {
        friendList
        .confirmationDialog("与\(selected?.nickname ?? "")进行 7 天挑战", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), titleVisibility: .visible, presenting: selected) { person in
            if person.challenge?.state == "received" {
                Button("接受并开始计时") { send(.init(action: "join", link: person.link, round: person.challenge?.round)) }
            } else {
                Button("发出挑战邀请") { send(.init(action: "invite", link: person.link)) }
            }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("接受后连续计时 7 天。只计期间开始且截止前已同步的训练。双方可见累计次数，不共享训练明细。")
        }
    }

    private var friendList: some View {
        contents
        .buttonStyle(.plain).disabled(loading)
        .overlay { if loading { ProgressView().padding(20).background(Color.canvas) } }
        .task { await perform(.init(action: "list")) }
        .refreshable { await perform(.init(action: "list")) }
        .onChange(of: phase) { _, value in if value == .active { send(.init(action: "list")) } }
        .onChange(of: store.syncing) { _, syncing in
            if !syncing && people("friend").contains(where: { $0.challenge?.state == "active" }) {
                send(.init(action: "list"))
            }
        }
    }

    private var contents: some View {
        Page(title: "我的好友") {
            if let data, store.login == session {
                challenges
                VStack(alignment: .leading, spacing: 12) {
                    if let mine {
                        Button {
                            UIPasteboard.general.string = mine
                            copied = true
                        } label: {
                            HStack(spacing: Spacing.inline) {
                                Text(copied ? "已复制" : "我的蹲蹲号")
                                Spacer(minLength: 0)
                                Text(mine).monospacedDigit()
                                Image(systemName: "doc.on.doc")
                            }
                        }.frame(minHeight: 44).task(id: copied) {
                            if copied { try? await Task.sleep(for: .seconds(2)); copied = false }
                        }
                    }
                    Toggle("允许通过蹲蹲号找到我", isOn: Binding(get: { data.discoverable }, set: {
                        send(.init(action: "visibility", enabled: $0))
                    }))
                    .tint(Color.volt)
                    Note("开启后，知道完整蹲蹲号的用户可查看你的头像和昵称并申请加好友。关闭后保留已有好友和申请。发送申请会向对方展示你的头像、昵称和蹲蹲号。")
                }
                VStack(alignment: .leading, spacing: 12) {
                    Subhead(title: "添加好友", code: "SEARCH")
                    HStack(spacing: Spacing.related) {
                        TextField("对方的 9 位蹲蹲号", text: $number)
                            .keyboardType(.numberPad).focused($editing)
                            .onChange(of: number) { _, value in
                                number = String(value.filter { $0.isASCII && $0.isNumber }.prefix(9))
                                searched = ""
                            }
                        Button("查找") { send(.init(action: "search", number: number)) }
                            .disabled(number.count != 9 || number.first == "0" || number == mine)
                    }.fieldSurface()
                    if number == mine {
                        Text("这是你自己的蹲蹲号。")
                    } else if !searched.isEmpty && searched == number {
                        if let existing = data.people.first(where: { $0.number == number }) {
                            Text(existing.state == "friend" ? "你们已经是好友了。" : (existing.state == "incoming" ? "对方已申请，请在下方处理。" : "申请已发送，等待对方接受。"))
                        } else if let match = data.match {
                            row(match)
                        } else {
                            Text("未找到用户，请核对号码并确认对方已开启搜索。")
                        }
                    }
                }
                group("收到的申请", "incoming")
                group("我的好友", "friend")
                group("已发出的申请", "outgoing")
            } else if !loading {
                Button("重新加载好友") { send(.init(action: "list")) }
            }
        }
    }

    @ViewBuilder private var challenges: some View {
        let games = people("friend").filter { $0.challenge != nil }
        if !games.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Subhead(title: "7 天挑战", code: "VS")
                ForEach(games, id: \.number) { person in
                    if let game = person.challenge {
                        VStack(alignment: .leading, spacing: Spacing.related) {
                            HStack(spacing: Spacing.related) {
                                Text(person.nickname).font(.headline).lineLimit(1)
                                Spacer(minLength: 0)
                                if game.state == "received" {
                                    Button("拒绝", role: .destructive) { dismissInvite(person) }
                                    Button("接受") { prepare(person) }.buttonStyle(FriendAction())
                                } else if game.state == "sent" {
                                    Button("撤回") { dismissInvite(person) }
                                } else if game.state == "finished" {
                                    Button("再来一局") { prepare(person) }
                                }
                            }
                            if game.state == "active" || game.state == "finished" {
                                ChallengeScore(game: game, opponent: person.nickname)
                            } else {
                                Text(game.state == "sent" ? "等待对方接受" : "邀请你一起挑战")
                                    .font(.subheadline)
                            }
                            HStack(spacing: Spacing.inline) {
                                Text(game.state == "active" ? "截止" : game.state == "finished" ? "结束于" : "邀请有效至")
                                Text(Date(timeIntervalSince1970: game.deadline), format: .dateTime.month().day().hour().minute())
                            }.font(.caption).foregroundStyle(Color.muted)
                        }
                        Rule()
                    }
                }
                Note(store.accounts.active.backup ? "按已同步的深蹲次数排名，下拉刷新成绩。" : "云备份已关闭。请到「账户管理」开启备份，截止前同步的训练才会计分。")
            }
        }
    }

    private func prepare(_ person: FriendCard) {
        guard store.accounts.active.backup else {
            message = "挑战按已同步的训练计分。请先到「账户管理」开启云备份。"
            return
        }
        selected = person
    }

    private func dismissInvite(_ person: FriendCard) {
        send(.init(action: "dismiss", link: person.link, round: person.challenge?.round))
    }

    @ViewBuilder private func group(_ title: String, _ state: String) -> some View {
        let items = people(state)
        if !items.isEmpty || state == "friend" {
            VStack(alignment: .leading, spacing: 12) {
                Subhead(title: title, code: String(format: "%02ld", items.count))
                if items.isEmpty { Text("还没有好友，试试分享你的蹲蹲号。").foregroundStyle(Color.muted) }
                ForEach(items, id: \.number) { person in row(person) }
            }
        }
    }

    private func row(_ person: FriendCard) -> some View {
        HStack(spacing: Spacing.related) {
            MemberAvatar(value: person.avatar).frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: Spacing.related) {
                Text(person.nickname).font(.headline).lineLimit(2)
                Text(person.number).font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
            switch person.state {
            case "incoming":
                Button("拒绝", role: .destructive) { send(.init(action: "reject", link: person.link)) }
                Button("接受") { send(.init(action: "accept", link: person.link)) }.buttonStyle(FriendAction())
            case "outgoing":
                Button("撤回") { send(.init(action: "cancel", link: person.link)) }
            case "friend":
                if person.challenge == nil {
                    Button("挑战 7 天") { prepare(person) }.buttonStyle(FriendAction())
                }
                Button { removing = person } label: { Image(systemName: "ellipsis").frame(width: 40, height: 40) }
                    .accessibilityLabel("移除好友")
            default:
                Button("申请添加") { send(.init(action: "request", number: person.number)) }.buttonStyle(FriendAction())
            }
        }.frame(minHeight: 52).overlay(alignment: .bottom) { Rule() }
    }

    private func send(_ command: FriendCommand) {
        Task { await perform(command) }
    }

    @MainActor private func perform(_ command: FriendCommand) async {
        guard !loading, store.login == session else { return }
        loading = true
        editing = false
        defer { loading = false }
        do {
            let result: FriendList = try await AccountAPI.post("friends", command, session)
            guard store.login == session else { return }
            data = result
            searched = command.action == "search" ? command.number ?? "" : ""
            if command.action == "request" { number = ""; message = "好友申请已发送。" }
        } catch AccountError.expired {
            store.syncAccount(checkSession: true)
            message = "登录已过期，请重新登录。"
        } catch AccountError.limited {
            message = "操作太频繁，请稍后再试。"
        } catch AccountError.conflict {
            data = try? await AccountAPI.post("friends", FriendCommand(action: "list"), session)
            searched = ""
            message = "好友或挑战状态已变化，请查看最新列表。"
        } catch {
            if !Task.isCancelled { message = "暂时无法连接，请下拉刷新后重试。" }
        }
    }
}

private struct ChallengeScore: View {
    let game: Challenge
    let opponent: String

    private var summary: String {
        let difference = game.mine - game.theirs
        if game.state == "finished" {
            if difference == 0 { return "已结束 · 平局" }
            return difference > 0 ? "已结束 · 你赢了" : "已结束 · 对方获胜"
        }
        if difference == 0 { return "进行中 · 暂时并列" }
        return "进行中 · 你\(difference > 0 ? "领先" : "落后") \(abs(difference)) 次"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.related) {
            Text(summary).font(.subheadline.weight(.semibold))
            if game.mine >= game.theirs {
                score("我", game.mine, .ink)
                score(opponent, game.theirs, .captionInk)
            } else {
                score(opponent, game.theirs, .captionInk)
                score("我", game.mine, .ink)
            }
        }
    }

    private func score(_ name: String, _ count: Int, _ color: Color) -> some View {
        let highest = max(game.mine, game.theirs)
        return VStack(spacing: Spacing.inline) {
            HStack(spacing: Spacing.related) {
                Text(count == highest ? "1" : "2").font(.caption.bold()).foregroundStyle(Color.muted)
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
                Text("\(count) 次").monospacedDigit().fontWeight(.semibold)
            }.font(.subheadline)
            GeometryReader { proxy in
                color.frame(width: proxy.size.width * CGFloat(count) / CGFloat(max(highest, 1)))
            }.frame(height: 4).background(Color.line).accessibilityHidden(true)
        }.accessibilityElement(children: .combine)
    }
}

private struct FriendAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.bold()).foregroundStyle(Color.canvas)
            .padding(.horizontal, 16).frame(minHeight: 52).background(Color.ink, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
