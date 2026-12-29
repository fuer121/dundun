import SwiftUI

struct RaceAvatar: View {
    let value: String?
    var size: CGFloat = 30

    var body: some View {
        Group {
            if let value {
                MemberAvatar(value: value)
            } else {
                Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(Color.muted)
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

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
            Text(incoming ? "成为好友后，双方可见彼此的头像和蹲蹲号。" : "对方将看到你的头像、昵称和蹲蹲号。")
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
                FriendScore(name: $0.label, mine: $0.mine, count: $0.score, avatar: $0.avatar, contact: $0.contact)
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

    private func color(_ index: Int) -> Color {
        if members[index].mine { return .volt }
        return index == 1 ? .ink : index == 2 ? .muted : Color(rgb: 0x72B9FF)
    }

    var body: some View {
        let peak = max(1, members.compactMap { $0.days?.max() }.max() ?? 0)
        VStack(spacing: 12) {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: members.count == 4 ? 2 : max(1, members.count))
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(members.indices, id: \.self) { i in
                    let member = members[i]
                    HStack(spacing: 6) {
                        RaceAvatar(value: member.avatar, size: 22)
                            .overlay(Circle().stroke(color(i), lineWidth: 2))
                        Text(member.label).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
                        if members.count == 4 {
                            Spacer(minLength: 0)
                            Text(String(member.days?[day] ?? 0)).font(.result(18)).fixedSize()
                                .accessibilityLabel("当天 \(member.days?[day] ?? 0) 次")
                        }
                        if let contact = member.contact {
                            RacerButton(name: member.name, contact: contact, round: game.round, send: send)
                                .padding(-10)
                        }
                    }.frame(minWidth: 0, maxWidth: .infinity, minHeight: 24, alignment: .leading)
                }
            }
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(0..<7, id: \.self) { index in
                    column(index, top: peak)
                }
            }
        }
    }

    private func bar(count: Int, top: Int, tint: Color) -> some View {
        let value = String(count)
        return VStack(spacing: 3) {
            if members.count < 4 {
                if count < 100 {
                    Text(value).font(.result(members.count == 2 ? 15 : 13))
                        .lineLimit(1).minimumScaleFactor(0.55)
                } else {
                    ViewThatFits(in: .horizontal) {
                        Text(value).font(.result(12))
                        Text(value).font(.system(size: 10, weight: .bold).width(.compressed).monospacedDigit())
                        // Keep longer values legible without pushing adjacent days off screen.
                        Text(value).font(.result(11)).fixedSize().rotationEffect(.degrees(-90))
                            .frame(width: 10, height: CGFloat(value.count) * 6.5)
                    }
                }
            }
            tint.frame(height: plotHeight * CGFloat(count) / CGFloat(top))
        }.foregroundStyle(tint).frame(minWidth: 0, maxWidth: .infinity)
    }

    @ViewBuilder private func column(_ index: Int, top: Int) -> some View {
        let date = game.date(forDay: index)
        let selected = index == day
        let future = index > latest
        let counts = members.map { $0.days?[index] ?? 0 }
        let label = VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 1.5) {
                if future {
                    Text("—").font(.caption.bold()).foregroundStyle(Color.muted).padding(.bottom, 4)
                } else {
                    ForEach(counts.indices, id: \.self) { i in
                        bar(count: counts[i], top: top, tint: color(i))
                    }
                }
            }
            .padding(.horizontal, 3.5)
            .frame(maxWidth: .infinity, minHeight: plotHeight + 24, alignment: .bottom)
            .background(selected ? Color.ink.opacity(0.09) : .clear)
            .overlay(alignment: .bottom) { Rule(color: .captionInk) }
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
