import Foundation

struct FriendCard: Decodable, Identifiable {
    let number: String
    let nickname: String
    let avatar: String?
    let link: String?
    let state: String?
    let remark: String?
    let challenge: Duel?
    let history: History?
    var id: String { link ?? number }
    var name: String { remark ?? nickname }

    struct History: Decodable {
        let wins: Int
        let losses: Int
        let draws: Int
        var games: Int { wins + losses + draws }
    }

    // Older clients also receive these one-on-one invitations on the friendship.
    struct Duel: Decodable {
        let round: String
        let state: FriendRace.Status
        let deadline: TimeInterval
        let mine: Int
        let theirs: Int
        let myDays: [Int]?
        let theirDays: [Int]?
    }

    var duel: FriendRace? {
        guard let game = challenge, let link else { return nil }
        return FriendRace(round: game.round, deadline: game.deadline, state: game.state,
                          total: 2, members: [
                            .init(name: "我", mine: true, host: false, joined: true, score: game.mine, days: game.myDays),
                            .init(name: name, mine: false, host: false, joined: true, score: game.theirs, days: game.theirDays, friendLink: link)
                          ], link: link)
    }
}

struct FriendRace: Decodable, Identifiable {
    enum Outcome { case victory, defeat, draw, placed }
    struct Contact: Decodable {
        enum State: String, Decodable { case available, outgoing, incoming }
        let ticket: String
        let state: State
        let link: String?
    }
    enum Status: String, Decodable {
        case received, sent, waiting, active, finished
        var priority: Int {
            switch self {
            case .received: 0
            case .active: 1
            case .sent, .waiting: 2
            case .finished: 3
            }
        }
    }
    struct Member: Decodable {
        let name: String
        let mine: Bool
        let host: Bool
        let joined: Bool
        let score: Int
        let days: [Int]?
        var friendLink: String?
        var avatar: String?
        var contact: Contact?
        var label: String { mine ? "我" : name }
    }
    let round: String
    let deadline: TimeInterval
    let state: Status
    let total: Int
    var members: [Member]
    var link: String?
    var id: String { round }
    var isGroup: Bool { link == nil }
    var end: Date { Date(timeIntervalSince1970: deadline) }
    static let zone = TimeZone(secondsFromGMT: 8 * 3600)!
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }()
    var finalDay: Date { end.addingTimeInterval(-1) }
    var naturalDays: Bool { Self.calendar.startOfDay(for: end) == end }
    func date(forDay index: Int) -> Date { Self.calendar.date(byAdding: .day, value: index - 7, to: end)! }
    var myScore: Int { members.first(where: \.mine)?.score ?? 0 }
    var myRank: Int { members.filter { $0.score > myScore }.count + 1 }
    var tied: Bool { members.contains { !$0.mine && $0.score == myScore } }
    var outcome: Outcome {
        if members.allSatisfy({ $0.score == myScore }) { return .draw }
        if myRank == 1 { return .victory }
        if members.allSatisfy({ $0.score >= myScore }) { return .defeat }
        return .placed
    }
    var title: String {
        if !isGroup { return members.last?.name ?? "双人赛" }
        return "\(total) 人赛 · \(members.first(where: \.host)?.label ?? "好友")发起"
    }
}

struct FriendList: Decodable {
    struct Totals: Decodable {
        let number: String
        let day: Int
        let week: Int
        let month: Int
    }
    let myNumber: String?
    let people: [FriendCard]
    let match: FriendCard?
    // Older account services can still manage friends and play duels.
    let races: [FriendRace]?
    let ranking: Bool?
    let board: [Totals]?
    var friends: [FriendCard] { people.filter { $0.state == "friend" } }
    func competitions(myAvatar: String? = nil) -> [FriendRace] {
        let avatars = Dictionary(uniqueKeysWithValues: friends.map { ($0.id, $0.avatar) })
        var games = (races ?? []) + friends.compactMap(\.duel)
        for i in games.indices {
            for j in games[i].members.indices {
                let member = games[i].members[j]
                games[i].members[j].avatar = member.mine ? myAvatar : member.friendLink.flatMap { avatars[$0] ?? nil }
            }
        }
        return games.sorted {
            if $0.state.priority != $1.state.priority { return $0.state.priority < $1.state.priority }
            return $0.state == .finished ? $0.deadline > $1.deadline : $0.deadline < $1.deadline
        }
    }
}

struct FriendCommand: Encodable {
    let action: String
    var number: String?
    var link: String?
    var round: String?
    var remark: String?
    var enabled: Bool?
    var links: [String]?
    var ticket: String?
}
