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
    let send: (FriendCommand) -> Void
    @State var expanded = true
    @State private var selectedDay: Int?

    private var latestDay: Int {
        if game.state == .finished { return 6 }
        let now = Date.now
        return (0..<7).last { game.date(forDay: $0) <= now } ?? 0
    }

    var body: some View {
        let latest = latestDay
        let day = min(selectedDay ?? latest, latest)
        VStack(alignment: .leading, spacing: Spacing.related) {
            if game.naturalDays, game.members.allSatisfy({ $0.days?.count == 7 }) {
                Button { expanded.toggle() } label: {
                    HStack {
                        Subhead(title: "每日次数").foregroundStyle(Color.ink)
                        if expanded {
                            HStack(spacing: 4) {
                                Text("第\(day + 1)天 ·")
                                if game.state == .active && day == latest {
                                    Text("今天")
                                } else {
                                    Text(game.date(forDay: day), format: .dateTime.month().day())
                                }
                            }.font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                        }
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption.bold())
                    }.frame(minHeight: 44).foregroundStyle(Color.muted).contentShape(Rectangle())
                }.accessibilityValue(expanded ? "已展开" : "已收起")
                if expanded {
                    // Keep the columns in seat order, independent of changes in the overall standings.
                    DailyScores(game: game, members: game.members.sorted { $0.mine && !$1.mine },
                                day: day, latest: latest, send: send) { selectedDay = $0 == latest ? nil : $0 }
                        .padding(.bottom, 8)
                }
            } else {
                Note("本场竞赛只有累计成绩，暂无每日明细。")
            }
            Subhead(title: "累计次数", code: "TOTAL")
            ScoreTable(scores: game.members.map {
                FriendScore(name: $0.label, mine: $0.mine, count: $0.score, contact: $0.contact)
            }, round: game.round, send: send)
        }.environment(\.timeZone, FriendRace.zone)
    }
}

private struct DailyScores: View {
    let game: FriendRace
    let members: [FriendRace.Member]
    let day: Int
    let latest: Int
    let send: (FriendCommand) -> Void
    let select: (Int) -> Void
    private let plotHeight: CGFloat = 116

    private var ceiling: Int {
        let peak = members.compactMap { $0.days?.max() }.max() ?? 0
        let step = peak < 10 ? 2 : peak < 100 ? 10 : 20
        return max(1, (peak + step - 1) / step) * step
    }

    private func color(_ index: Int) -> Color {
        if members[index].mine { return .volt }
        return index == 1 ? .ink : .muted
    }

    var body: some View {
        let top = ceiling
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                ForEach(members.indices, id: \.self) { i in
                    let member = members[i]
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 6) {
                            color(i).frame(width: 9, height: 9)
                            Text(member.label).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
                                .accessibilityHidden(true)
                            if let contact = member.contact {
                                RacerButton(name: member.name, contact: contact, round: game.round, send: send)
                                    .padding(-10)
                            }
                        }.frame(minHeight: 24)
                        Text(String(member.days?[day] ?? 0)).font(.result(34)).foregroundStyle(color(i))
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .accessibilityLabel("\(member.label) \(member.days?[day] ?? 0) 次")
                    }.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(String(top))
                    Spacer()
                    Text(String(top / 2))
                    Spacer()
                    Text("0")
                }.font(.system(size: 11).monospacedDigit()).foregroundStyle(Color.muted)
                    .frame(height: plotHeight + 14).offset(y: -7).accessibilityHidden(true)
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { index in
                        column(index, top: top)
                    }
                }.background(alignment: .top) {
                    VStack(spacing: 0) {
                        Rule()
                        Spacer()
                        Rule()
                        Spacer()
                        Rule(color: .captionInk)
                    }.frame(height: plotHeight)
                }
            }
        }
    }

    @ViewBuilder private func column(_ index: Int, top: Int) -> some View {
        let date = game.date(forDay: index)
        let selected = index == day
        let future = index > latest
        let counts = members.map { $0.days?[index] ?? 0 }
        let label = VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 2) {
                if future || counts.allSatisfy({ $0 == 0 }) {
                    Text(future ? "—" : "0").font(.caption.bold()).foregroundStyle(Color.muted).padding(.bottom, 4)
                } else {
                    ForEach(counts.indices, id: \.self) { i in
                        color(i).frame(height: plotHeight * CGFloat(counts[i]) / CGFloat(top))
                    }
                }
            }
            .padding(.horizontal, 5)
            .frame(maxWidth: .infinity, minHeight: plotHeight, alignment: .bottom)
            .background(selected ? Color.ink.opacity(0.09) : .clear)
            Text(date, format: .dateTime.month(.twoDigits).day(.twoDigits))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(selected ? Color.canvas : Color.muted)
                .frame(maxWidth: .infinity, minHeight: 24)
                .background(selected ? Color.ink : .clear)
        }.frame(minWidth: 0, maxWidth: .infinity).contentShape(Rectangle())
        let title = Text(date, format: .dateTime.month().day())
        if future {
            label.accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue("未开始")
        } else {
            let values = members.indices.map { "\(members[$0].label) \(counts[$0]) 次" }
            Button { select(index) } label: { label }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityValue(values.joined(separator: "，"))
                .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}
