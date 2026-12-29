import SwiftUI

struct FriendRaces: View {
    let games: [FriendRace]
    let hasFriends: Bool
    let backup: Bool
    let add: () -> Void
    let compose: (String?) -> Void
    let send: (FriendCommand) -> Void
    let settle: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.page) {
            HStack {
                Subhead(title: "7 天竞赛", code: "")
                if hasFriends && backup {
                    Button { compose(nil) } label: { Label("发起竞赛", systemImage: "plus") }
                        .buttonStyle(FriendButton(fill: games.isEmpty ? .volt : .ink))
                }
            }
            if games.isEmpty {
                Note("邀请 1 位或 2 位好友一起比。开赛当天算第 1 天，7 个自然日内累计深蹲次数最多的人获胜。")
                if !hasFriends { Button("添加好友", action: add).buttonStyle(PillStyle(fill: .volt)) }
            }
            if !backup && hasFriends {
                Note("开启云备份后可发起或接受竞赛。只有截止前同步的训练才会计分。")
                AccountRow()
            }
            ForEach(games) { game in
                Rule()
                RaceSummary(game: game, backup: backup, compose: compose, send: send, settle: settle)
            }
        }
    }
}

private struct RaceSummary: View {
    private enum Choice: String { case join, start, withdraw }
    let game: FriendRace
    let backup: Bool
    let compose: (String?) -> Void
    let send: (FriendCommand) -> Void
    let settle: (String) -> Void
    @State private var choice: Choice?

    private var joined: Int { game.members.filter(\.joined).count }
    private var status: String {
        switch game.state {
        case .received: return "邀请你参赛"
        case .sent: return game.isGroup ? "已就绪 \(joined)/\(game.total) 人" : "等待对方接受"
        case .waiting: return "等待发起人开赛"
        case .active, .finished:
            let finished = game.state == .finished
            let mine = game.myScore
            let others = game.members.filter { !$0.mine }.map(\.score)
            let gap = mine - (others.max() ?? 0)
            if !game.isGroup {
                if finished { return gap == 0 ? "已结束 · 平局" : gap > 0 ? "已结束 · 你赢了" : "已结束 · 对方获胜" }
                return gap == 0 ? "进行中 · 暂时并列" : "进行中 · 你\(gap > 0 ? "领先" : "落后") \(abs(gap)) 次"
            }
            return "\(finished ? "已结束" : "进行中") · 你\(game.tied ? "并列" : "")第 \(game.myRank) 名"
        }
    }

    private var withdrawLabel: String {
        switch game.state {
        case .received: "拒绝邀请"
        case .waiting: "退出竞赛"
        default: game.isGroup ? "取消竞赛" : "撤回邀请"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if !game.isGroup, let opponent = game.members.first(where: { !$0.mine }) {
                    RaceAvatar(value: opponent.avatar)
                }
                Text(game.title).font(.heading(20)).lineLimit(2)
                Spacer(minLength: 0)
                CodeLabel(game.isGroup ? "GROUP" : "1 VS 1").foregroundStyle(Color.muted)
            }
            Text(status).font(.subheadline.bold())
            if game.state == .active || game.state == .finished {
                RaceScores(game: game, send: send, expanded: game.state == .active)
            } else if game.isGroup && game.state != .received {
                ForEach(game.members.indices, id: \.self) { i in
                    let person = game.members[i]
                    HStack {
                        RaceAvatar(value: person.avatar)
                        Text(person.label).lineLimit(1)
                        if let contact = person.contact {
                            RacerButton(name: person.name, contact: contact, round: game.round, send: send)
                        }
                        Spacer()
                        Text(person.host ? "发起人" : person.joined ? "已接受" : "待回复").foregroundStyle(Color.muted)
                    }.font(.subheadline)
                }
            }
            HStack(spacing: 4) {
                if game.state == .active || game.state == .finished {
                    if game.naturalDays {
                        Text("最后一天")
                        Text(game.finalDay, format: .dateTime.month().day())
                    } else {
                        Text(game.state == .active ? "截止" : "结束于")
                        Text(game.end, format: .dateTime.month().day().hour().minute())
                    }
                } else {
                    Text("邀请有效至")
                    Text(game.end, format: .dateTime.month().day().hour().minute())
                }
                Text("· 北京时间")
            }.font(.caption).foregroundStyle(Color.muted).environment(\.timeZone, FriendRace.zone)
            actions
        }
        .confirmationDialog(game.title, isPresented: Binding(get: { choice != nil }, set: { if !$0 { choice = nil } }),
                            titleVisibility: .visible, presenting: choice) { action in
            switch action {
            case .join:
                Button(game.isGroup ? "接受邀请" : "接受并开赛") {
                    send(.init(action: game.isGroup ? "joinRace" : "join", link: game.link, round: game.round))
                }
            case .start:
                Button("确认开赛") { send(.init(action: "startRace", round: game.round)) }
            case .withdraw:
                Button(withdrawLabel, role: .destructive) {
                    send(.init(action: game.isGroup ? "leaveRace" : "dismiss", link: game.link, round: game.round))
                }
            }
            Button("取消", role: .cancel) {}
        } message: { action in
            switch action {
            case .join:
                Text(game.isGroup ? "由发起人手动开赛。按北京时间计 7 个自然日，开赛当天算第 1 天。参赛者可查看彼此的昵称、每日和累计次数，也能互发好友申请。" : "接受后立即开赛。按北京时间计 7 个自然日，今天算第 1 天。双方可见每日和累计次数。")
            case .start:
                Text("开赛时仅已接受的好友参赛，未接受的邀请将失效。按北京时间计算，今天算第 1 天，第 7 天结束时结算。")
            case .withdraw:
                Text("确定要\(withdrawLabel)吗？")
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if game.state == .finished {
            HStack {
                Button("查看结算") { settle(game.round) }.buttonStyle(FriendButton())
                Spacer()
                if let link = game.link, backup {
                    Button("再来一局") { compose(link) }.frame(minHeight: 44)
                }
            }
        } else if game.state != .active {
            HStack(spacing: 16) {
                Button(withdrawLabel) { choice = .withdraw }.frame(minHeight: 44)
                Spacer(minLength: 0)
                if game.state == .received {
                    Button("接受") { choice = .join }.buttonStyle(FriendButton()).disabled(!backup)
                } else if game.state == .sent && game.isGroup {
                    Button("开始竞赛") { choice = .start }.buttonStyle(FriendButton()).disabled(!backup || joined < 2)
                }
            }
        }
    }
}

struct RaceDraft: Identifiable {
    let id = UUID()
    let link: String?
}

struct RaceComposer: View {
    @Environment(\.dismiss) private var dismiss
    let friends: [FriendCard]
    let supportsGroups: Bool
    let send: (FriendCommand) -> Void
    @State private var selected: Set<String>

    init(friends: [FriendCard], supportsGroups: Bool, initial: RaceDraft, send: @escaping (FriendCommand) -> Void) {
        self.friends = friends
        self.supportsGroups = supportsGroups
        self.send = send
        _selected = State(initialValue: Set([initial.link].compactMap { $0 }))
    }

    private var picked: [FriendCard] { friends.filter { $0.link.map(selected.contains) == true } }
    private var blocked: Bool {
        guard picked.count == 1, let game = picked.first?.challenge else { return false }
        return game.state != .finished
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SheetHeader(title: "发起竞赛")
            Subhead(title: picked.count > 1 ? "\(picked.count + 1) 人赛" : "双人赛", code: "7 DAYS")
            Note(supportsGroups ? "最多选择 2 位好友。双人赛在对方接受时开始；三人赛由你手动开赛，未接受的好友不参赛。" : "选择一位好友，对方接受后立即开赛。")
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(friends) { person in
                        if let link = person.link {
                            let checked = selected.contains(link)
                            Button {
                                if checked { selected.remove(link) } else { selected.insert(link) }
                            } label: {
                                HStack {
                                    RaceAvatar(value: person.avatar)
                                    Text(person.name).font(.headline).lineLimit(1)
                                    Spacer()
                                    Text(person.number).font(.caption).foregroundStyle(Color.muted)
                                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(checked ? Color.volt : Color.muted).font(.title3)
                                }.frame(minHeight: 56).contentShape(Rectangle())
                            }.disabled(!checked && selected.count >= (supportsGroups ? 2 : 1))
                                .accessibilityAddTraits(checked ? .isSelected : [])
                            Rule()
                        }
                    }
                }
            }
            if blocked {
                Note("与这位好友已有双人赛或待处理的邀请。请更换人选或再选其他好友组成多人赛。")
            } else {
                Note("邀请 7 天内有效。按北京时间计 7 个自然日，开赛当天算第 1 天。参赛者可查看彼此的昵称、每日和累计次数，也能互发好友申请。")
            }
            Button("发出邀请") {
                let links = picked.compactMap(\.link)
                dismiss()
                send(links.count == 1 ? .init(action: "invite", link: links[0]) : .init(action: "createRace", links: links))
            }.buttonStyle(PillStyle(fill: .volt)).disabled(picked.isEmpty || blocked)
        }.padding(Spacing.page).buttonStyle(.plain).presentationBackground(Color.canvas).presentationCornerRadius(0)
    }
}
