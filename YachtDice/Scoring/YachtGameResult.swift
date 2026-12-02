import Foundation

/// A snapshot of the completed game, retained even if participants leave afterward.
struct YachtGameResult: Identifiable {
    struct Score {
        let seat: Int
        let name: String
        let total: Int
    }

    struct Standing: Identifiable, Equatable {
        let seat: Int
        let name: String
        let score: Int
        let rank: Int
        let isTied: Bool
        var id: Int { seat }
        var rankLabel: String { "\(isTied ? "공동 " : "")\(rank)위" }
    }

    enum Outcome { case solo, win, tiedWin, loss, overview }

    let id = UUID()
    let standings: [Standing]
    var localSeat: Int?

    init(scores: [Score], localSeat: Int?) {
        self.localSeat = localSeat
        standings = scores.sorted {
            $0.total == $1.total ? $0.seat < $1.seat : $0.total > $1.total
        }.map { score in
            Standing(seat: score.seat, name: score.name, score: score.total,
                     rank: 1 + scores.filter { $0.total > score.total }.count,
                     isTied: scores.filter { $0.total == score.total }.count > 1)
        }
    }

    var localStanding: Standing? { standings.first { $0.seat == localSeat } }
    var isMultiplayer: Bool { standings.count > 1 }
    var outcome: Outcome {
        guard isMultiplayer else { return .solo }
        guard let localStanding else { return .overview }
        guard localStanding.rank == 1 else { return .loss }
        return localStanding.isTied ? .tiedWin : .win
    }
    var title: String {
        switch outcome {
        case .solo: "게임 완료!"
        case .win: "승리!"
        case .tiedWin: "공동 우승!"
        case .loss: "패배"
        case .overview: "최종 순위"
        }
    }
}
