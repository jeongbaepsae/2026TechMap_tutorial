//
//  YachtCategory.swift
//  YachtDice
//
//  Created by 김한슬 on 8/7/26.
//

import Foundation

enum YachtCategory: String, CaseIterable, Identifiable, Hashable {
    case aces
    case deuces
    case threes
    case fours
    case fives
    case sixes

    case choice
    case fourOfAKind
    case fullHouse
    case smallStraight
    case largeStraight
    case yacht

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .aces:
            L10n.tr("category.aces")
        case .deuces:
            L10n.tr("category.deuces")
        case .threes:
            L10n.tr("category.threes")
        case .fours:
            L10n.tr("category.fours")
        case .fives:
            L10n.tr("category.fives")
        case .sixes:
            L10n.tr("category.sixes")
        case .choice:
            L10n.tr("category.choice")
        case .fourOfAKind:
            L10n.tr("category.fourOfAKind")
        case .fullHouse:
            L10n.tr("category.fullHouse")
        case .smallStraight:
            L10n.tr("category.smallStraight")
        case .largeStraight:
            L10n.tr("category.largeStraight")
        case .yacht:
            L10n.tr("category.yacht")
        }
    }

    var targetFace: Int? {
        switch self {
        case .aces:
            1
        case .deuces:
            2
        case .threes:
            3
        case .fours:
            4
        case .fives:
            5
        case .sixes:
            6
        default:
            nil
        }
    }

    var section: Section {
        switch self {
        case .aces, .deuces, .threes, .fours, .fives, .sixes:
            .upper
        default:
            .lower
        }
    }
}

extension YachtCategory {
    enum Section {
        case upper
        case lower
    }
}
