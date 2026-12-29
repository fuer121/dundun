import SwiftUI

struct FriendSearchResult {
    let number: String
    let match: FriendCard?
}

struct FriendRoster: View {
    @EnvironmentObject private var store: WorkoutStore
    let data: FriendList
    let adding: Bool
    @Binding var result: FriendSearchResult?
    let compose: (String?) -> Void
    let send: (FriendCommand) -> Void
    @State private var number = ""
    @State private var copied = false
    @State private var removing: FriendCard?
    @State private var editing: FriendCard?
    @State private var expanded: String?
    @FocusState private var input: Bool

    private var mine: String? { data.myNumber ?? store.accounts.active.member?.number }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.group) {
            if adding { search }
            group("收到的申请", "incoming")
            group("我的好友", "friend")
            group("已发出的申请", "outgoing")
            identity
        }
        .sheet(item: $editing) { person in
            FriendRemarkEditor(person: person, remark: person.remark ?? "", send: send)
        }
        .confirmationDialog("删除好友「\(removing?.name ?? "")」？", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible,
            presenting: removing) { person in
            Button("删除好友", role: .destructive) { send(.init(action: "remove", link: person.link)) }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("双方的备注和双人赛将被清除，也会退出对方发起的多人赛。") }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let mine {
                Button {
                    UIPasteboard.general.string = mine
                    copied = true
                } label: {
                    HStack {
                        Text(copied ? "已复制" : "我的蹲蹲号")
                        Spacer()
                        Text(mine).monospacedDigit()
                        Image(systemName: "doc.on.doc")
                    }.frame(minHeight: 44)
                }.task(id: copied) {
                    if copied { try? await Task.sleep(for: .seconds(2)); copied = false }
                }
            }
            Toggle("允许通过蹲蹲号找到我", isOn: Binding(get: { data.discoverable }, set: {
                send(.init(action: "visibility", enabled: $0))
            })).tint(Color.volt)
            Note("开启后，知道完整蹲蹲号的用户可以查看你的头像和昵称并申请加好友。关闭后保留已有好友和申请，已参赛的成员仍可在竞赛中向你申请。")
        }
    }

    private var search: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("对方的 9 位蹲蹲号", text: $number)
                    .keyboardType(.numberPad).focused($input)
                    .onChange(of: number) { _, value in
                        number = String(value.filter { $0.isASCII && $0.isNumber }.prefix(9))
                        result = nil
                    }
                Button("查找") {
                    input = false
                    send(.init(action: "search", number: number))
                }.disabled(number.count != 9 || number.first == "0" || number == mine)
            }.fieldSurface()
            if number == mine {
                Note("这是你自己的蹲蹲号。")
            } else if let result, result.number == number {
                if let person = data.people.first(where: { $0.number == number }) {
                    Note(person.state == "friend" ? "你们已经是好友了。" : person.state == "incoming" ? "对方已申请，请在下方处理。" : "申请已发送，等待对方接受。")
                } else if let person = result.match {
                    row(person)
                } else {
                    Note("未找到用户，请核对号码并确认对方已开启搜索。")
                }
            } else {
                Note("发送申请后，对方能看到你的头像、昵称和蹲蹲号。")
            }
        }
    }

    @ViewBuilder private func group(_ title: String, _ state: String) -> some View {
        let items = data.people.filter { $0.state == state }
        if !items.isEmpty || state == "friend" {
            VStack(alignment: .leading, spacing: 8) {
                Subhead(title: title, code: String(format: "%02ld", items.count))
                if items.isEmpty { Note("还没有好友。可以添加好友，或复制下方的蹲蹲号分享给朋友。") }
                ForEach(items) { row($0) }
            }
        }
    }

    private func identity(_ person: FriendCard) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(person.name).font(.headline).lineLimit(2)
                if person.history != nil {
                    Image(systemName: expanded == person.id ? "chevron.up" : "chevron.down")
                        .font(.caption.bold()).foregroundStyle(Color.muted)
                }
            }
            let detail = person.remark == nil ? person.number : "\(person.nickname) · \(person.number)"
            Text(detail.isEmpty ? "竞赛成员 · 等待通过" : detail)
                .font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
        }.frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).contentShape(Rectangle())
    }

    private func row(_ person: FriendCard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if let avatar = person.avatar {
                    MemberAvatar(value: avatar).frame(width: 40, height: 40)
                }
                if person.history != nil {
                    Button {
                        expanded = expanded == person.id ? nil : person.id
                    } label: { identity(person) }
                        .accessibilityHint(expanded == person.id ? "收起交手战绩" : "查看交手战绩")
                } else {
                    identity(person)
                }
                actions(person)
            }.frame(minHeight: 60)
            if expanded == person.id, let history = person.history {
                VStack(alignment: .leading, spacing: 8) {
                    Text("我与\(person.name) · 交手 \(history.games) 场").font(.subheadline.bold())
                    HStack(spacing: 24) {
                        statistic("胜", history.wins, .volt)
                        statistic("负", history.losses, .ink)
                        statistic("平", history.draws, .muted)
                    }
                    Note(history.games == 0 ? "还没有已结束的共同竞赛。" : "含双人赛和三人赛，按每场你和对方的累计次数比较。")
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.surface)
                    .padding(.bottom, 8)
            }
            Rule()
        }
    }

    private func statistic(_ title: String, _ count: Int, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(String(count)).font(.result(34)).foregroundStyle(color)
            Text(title).font(.footnote.bold())
        }.accessibilityElement(children: .combine)
    }

    @ViewBuilder private func actions(_ person: FriendCard) -> some View {
        switch person.state {
        case "incoming":
            Button("拒绝", role: .destructive) { send(.init(action: "reject", link: person.link)) }.frame(minHeight: 44)
            Button("接受") { send(.init(action: "accept", link: person.link)) }.buttonStyle(FriendButton())
        case "outgoing":
            Button("撤回") { send(.init(action: "cancel", link: person.link)) }.frame(minHeight: 44)
        case "friend":
            Menu {
                if data.races != nil {
                    Button(person.remark == nil ? "添加备注" : "修改备注", systemImage: "pencil") {
                        editing = person
                    }
                }
                Button("发起竞赛", systemImage: "flag.checkered") { compose(person.link) }
                Button("删除好友", systemImage: "person.badge.minus", role: .destructive) { removing = person }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("管理好友\(person.name)")
        default:
            Button("申请添加") { send(.init(action: "request", number: person.number)) }.buttonStyle(FriendButton())
        }
    }
}

private struct FriendRemarkEditor: View {
    @Environment(\.dismiss) private var dismiss
    let person: FriendCard
    @State var remark: String
    let send: (FriendCommand) -> Void

    private var value: String {
        remark.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SheetHeader(title: "好友备注")
                Subhead(title: person.nickname, code: person.number)
                TextField("输入备注", text: $remark).autocorrectionDisabled().fieldSurface()
                Note("仅自己可见，最多 24 字。留空保存可清除备注。")
                Button(value.isEmpty && person.remark != nil ? "清除备注" : "保存") {
                    send(.init(action: "remark", link: person.link, remark: value))
                    dismiss()
                }
                .buttonStyle(PillStyle(fill: .volt))
                .disabled(value == (person.remark ?? "") || value.unicodeScalars.count > 24 ||
                          value.rangeOfCharacter(from: .newlines.union(.controlCharacters)) != nil)
            }.padding(Spacing.page)
        }
        .buttonStyle(.plain).presentationDetents([.medium, .large])
        .presentationBackground(Color.canvas).presentationCornerRadius(0)
    }
}
