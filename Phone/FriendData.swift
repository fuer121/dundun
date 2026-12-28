import Foundation

struct FriendCard: Decodable, Identifiable {
    let number: String
    let nickname: String
    let link: String?
    let state: String?
    let remark: String?
    let challenge: Duel?
    var id: String { number }
    var name: String { remark ?? nickname }

    // Older clients also receive these one-on-one invitations on the friendship.
    struct Duel: Decodable {
        let round: String
        let state: FriendRace.Status
        let deadline: TimeInterval
        let mine: Int
        let theirs: Int
    }

    var duel: FriendRace? {
        guard let game = challenge, let link else { return nil }
        return FriendRace(round: game.round, deadline: game.deadline, state: game.state,
                          total: 2, members: [
                            .init(name: "我", mine: true, host: false, joined: true, score: game.mine),
                            .init(name: name, mine: false, host: false, joined: true, score: game.theirs)
                          ], link: link)
    }
}

struct FriendRace: Decodable, Identifiable {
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
        var label: String { mine ? "我" : name }
    }
    let round: String
    let deadline: TimeInterval
    let state: Status
    let total: Int
    let members: [Member]
    var link: String?
    var id: String { round }
    var isGroup: Bool { link == nil }
    var end: Date { Date(timeIntervalSince1970: deadline) }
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
    let discoverable: Bool
    let people: [FriendCard]
    let match: FriendCard?
    // Older account services can still manage friends and play duels.
    let races: [FriendRace]?
    let ranking: Bool?
    let board: [Totals]?
    var friends: [FriendCard] { people.filter { $0.state == "friend" } }
    var competitions: [FriendRace] {
        ((races ?? []) + friends.compactMap(\.duel)).sorted {
            if $0.state.priority != $1.state.priority { return $0.state.priority < $1.state.priority }
            return $0.state == .finished ? $0.deadline > $1.deadline : $0.deadline < $1.deadline
        }
    }
}

struct FriendCommand: Encodable {
    let action: String
    var number: String?
    var link: String?
    var enabled: Bool?
    var round: String?
    var remark: String?
    var links: [String]?
}
