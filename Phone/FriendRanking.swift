import SwiftUI

struct FriendRanking: View {
    @EnvironmentObject private var store: WorkoutStore
    let data: FriendList
    let mine: String?
    let send: (FriendCommand) -> Void
    @State private var period = Period.week

    private var scores: [FriendScore] {
        let names = Dictionary(uniqueKeysWithValues: data.friends.map { ($0.number, $0.name) })
        return (data.board ?? []).compactMap { totals in
            let me = totals.number == mine
            guard let name = me ? "我" : names[totals.number] else { return nil }
            let count: Int = switch period {
            case .day: totals.day
            case .week: totals.week
            case .month: totals.month
            }
            return FriendScore(name: name, mine: me, count: count)
        }
    }

    var body: some View {
        if let enabled = data.ranking {
            if enabled {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        ForEach(Period.allCases, id: \.self) { item in
                            Button(item.rawValue) { period = item }
                                .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(item == period ? Color.canvas : Color.muted)
                                .background(item == period ? Color.ink : Color.surface, in: Capsule())
                                .accessibilityAddTraits(item == period ? .isSelected : [])
                        }
                    }
                    let rows = scores
                    Subhead(title: "\(period.rawValue)深蹲次数", code: "\(rows.count) / RANK")
                    ScoreTable(scores: rows)
                    if rows.count <= 1 { Note("还没有好友加入榜单。好友开启排行榜后，成绩会显示在这里。") }
                    Note("按北京时间统计，周一开始新一周。次数相同则并列，下拉刷新成绩。")
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                if enabled {
                    Note("仅已加入的好友互相可见，退出后停止展示。")
                    Button("退出排行榜") { send(.init(action: "ranking", enabled: false)) }
                        .frame(minHeight: 44).foregroundStyle(Color.muted)
                } else {
                    Subhead(title: "好友排行榜", code: "RANK")
                    Note("加入后，你和已加入的好友可以互相查看今日、本周、本月已同步的累计次数，不展示训练明细。退出后停止展示。")
                    if store.accounts.active.backup {
                        Button("加入排行榜") { send(.init(action: "ranking", enabled: true)) }.buttonStyle(PillStyle(fill: .volt))
                    }
                }
                if !store.accounts.active.backup {
                    Note(enabled ? "云备份已关闭，已同步的次数仍在榜单上。开启备份后可更新成绩。" : "请先开启云备份，再加入排行榜。")
                    AccountRow()
                }
            }
        } else {
            Note("当前账户服务暂不支持排行榜。")
        }
    }
}

struct FriendScore {
    let name: String
    let mine: Bool
    let count: Int
    var contact: FriendRace.Contact?
}

struct ScoreTable: View {
    let scores: [FriendScore]
    var round: String?
    var send: ((FriendCommand) -> Void)?

    private var standings: [(rank: Int, score: FriendScore)] {
        var rank = 0
        var previous: Int?
        return scores.sorted { $0.count > $1.count }.enumerated().map { index, score in
            if previous != score.count { rank = index + 1 }
            previous = score.count
            return (rank, score)
        }
    }

    var body: some View {
        let sorted = standings
        let leader = max(sorted.first?.score.count ?? 0, 1)
        VStack(spacing: 12) {
            ForEach(sorted.indices, id: \.self) { index in
                let row = sorted[index]
                let score = row.score
                VStack(spacing: 5) {
                    HStack(spacing: 8) {
                        Text(String(format: "%02ld", row.rank)).font(.result(24))
                            .foregroundStyle(score.mine ? Color.volt : Color.muted)
                            .accessibilityLabel("第 \(row.rank) 名")
                        Text(score.name).font(.headline).lineLimit(1)
                        if let contact = score.contact, let round, let send {
                            RacerButton(name: score.name, contact: contact, round: round, send: send)
                        }
                        Spacer(minLength: 0)
                        Text(String(score.count)).font(.result(32)).fixedSize()
                        Text("次").font(.caption).foregroundStyle(Color.muted)
                    }
                    GeometryReader { proxy in
                        (score.mine ? Color.volt : Color.ink)
                            .frame(width: proxy.size.width * CGFloat(score.count) / CGFloat(leader))
                    }.frame(height: 4).background(Color.line)
                }
                .accessibilityElement(children: score.contact == nil ? .combine : .contain)
            }
        }
    }
}

#Preview("并列与排名") {
    ScoreTable(scores: [.init(name: "夏天", mine: false, count: 142),
                        .init(name: "我", mine: true, count: 186),
                        .init(name: "小林", mine: false, count: 186)])
        .padding().preferredColorScheme(.dark)
}
