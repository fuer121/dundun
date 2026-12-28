import SwiftUI

struct RacerButton: View {
    let name: String
    let contact: FriendRace.Contact
    let round: String
    let send: (FriendCommand) -> Void
    @State private var confirming = false

    private var pending: Bool { contact.state == .outgoing }
    private var incoming: Bool { contact.state == .incoming }

    var body: some View {
        Button { confirming = true } label: {
            Image(systemName: "plus.circle.fill").font(.title3)
                .foregroundStyle(pending ? Color.captionInk : Color.ink)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .disabled(pending)
        .accessibilityLabel(pending ? "已申请，等待\(name)通过" : incoming ? "接受\(name)的好友申请" : "添加\(name)为好友")
        .alert(incoming ? "接受「\(name)」的好友申请？" : "添加「\(name)」为好友？", isPresented: $confirming) {
            Button("取消", role: .cancel) {}
            if incoming {
                Button("接受申请") { send(.init(action: "accept", link: contact.link)) }
            } else {
                Button("发送申请") { send(.init(action: "requestRacer", round: round, ticket: contact.ticket)) }
            }
        } message: {
            Text(incoming ? "成为好友后，双方可见彼此的蹲蹲号。" : "对方将看到你的昵称和蹲蹲号。")
        }
    }
}

struct RaceScores: View {
    let game: FriendRace
    let showDays: Bool
    let send: (FriendCommand) -> Void
    @State private var expanded = true

    private var ranked: [FriendRace.Member] { game.members.sorted { $0.score > $1.score } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Subhead(title: "累计次数", code: "TOTAL")
            ScoreTable(scores: game.members.map {
                FriendScore(name: $0.label, mine: $0.mine, count: $0.score, contact: $0.contact)
            }, round: game.round, send: send)
            if showDays {
                Button { expanded.toggle() } label: {
                    HStack {
                        Subhead(title: "每日次数", code: "7 DAYS")
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption.bold())
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityValue(expanded ? "已展开" : "已收起")
                if expanded {
                    if game.naturalDays, ranked.allSatisfy({ $0.days?.count == 7 }) {
                        DailyScores(game: game, members: ranked)
                    } else {
                        Note("本场竞赛只有累计成绩，暂无每日明细。")
                    }
                }
            }
        }
    }
}

private struct DailyScores: View {
    let game: FriendRace
    let members: [FriendRace.Member]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("日期").frame(width: 88, alignment: .leading)
                ForEach(members.indices, id: \.self) { i in
                    Text(members[i].label).lineLimit(1).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .foregroundStyle(members[i].mine ? Color.volt : Color.muted)
                }
            }.font(.caption.bold()).foregroundStyle(Color.muted).padding(.bottom, 8)
            ForEach(0..<7, id: \.self) { day in
                Rule()
                let date = game.date(forDay: day)
                let future = game.state == .active && date > .now
                HStack(spacing: 4) {
                    HStack(spacing: 6) {
                        Text("第\(day + 1)天").font(.caption.bold())
                        Text(date, format: .dateTime.month(.twoDigits).day(.twoDigits))
                            .font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
                    }.lineLimit(1).minimumScaleFactor(0.7).frame(width: 88, alignment: .leading)
                    ForEach(members.indices, id: \.self) { i in
                        let member = members[i]
                        let count = member.days?[day] ?? 0
                        Text(future ? "—" : String(count))
                            .font(.result(22)).lineLimit(1).minimumScaleFactor(0.6)
                            .foregroundStyle(future ? Color.captionInk : member.mine ? Color.volt : Color.ink)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .accessibilityLabel(future ? "\(member.label)未开始" : "\(member.label)\(count)次")
                    }
                }.frame(minHeight: 36).accessibilityElement(children: .combine)
            }
        }.environment(\.timeZone, FriendRace.zone)
    }
}
