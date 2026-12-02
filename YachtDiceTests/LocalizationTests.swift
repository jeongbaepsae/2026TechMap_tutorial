import XCTest
import Observation
import TabletopKit
@testable import YachtDice

@MainActor
final class LocalizationTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        try await super.setUp()
        suite = "LocalizationTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try await super.tearDown()
    }

    func testSystemDefaultAndUnsupportedLanguageFallback() {
        let l10n = AppLocalization(defaults: defaults, systemLanguages: ["ko-KR", "en-US"])
        XCTAssertEqual(l10n.selection, .system)
        XCTAssertEqual(l10n.languageCode, "ko")
        XCTAssertEqual(l10n.text("settings.title"), "설정")
        l10n.refreshSystemLanguages(["en-GB", "ko-KR"])
        XCTAssertEqual(l10n.languageCode, "en")
        l10n.refreshSystemLanguages(["fr-FR"])
        XCTAssertEqual(l10n.languageCode, "en")
    }

    func testOverridePersistsAndReturningToSystemUsesCurrentPreferences() {
        let l10n = AppLocalization(defaults: defaults, systemLanguages: ["ko-KR"])
        l10n.selection = .en
        XCTAssertEqual(l10n.text("settings.title"), "Settings")
        let relaunched = AppLocalization(defaults: defaults, systemLanguages: ["ko-KR"])
        XCTAssertEqual(relaunched.selection, .en)
        relaunched.selection = .system
        XCTAssertEqual(relaunched.text("settings.title"), "설정")
        defaults.set("invalid", forKey: AppLocalization.preferenceKey)
        XCTAssertEqual(AppLocalization(defaults: defaults).selection, .system)
    }

    func testBothResourcesContainSameKeysAndFormatArguments() throws {
        func strings(_ language: String) throws -> [String: String] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: language))
            return try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: String])
        }
        let ko = try strings("ko"), en = try strings("en")
        XCTAssertEqual(Set(ko.keys), Set(en.keys))
        XCTAssertGreaterThan(ko.count, 100)
        let regex = try NSRegularExpression(pattern: "%@|%ld")
        func placeholders(_ text: String) -> [String] {
            regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map {
                String(text[Range($0.range, in: text)!])
            }
        }
        for key in ko.keys {
            XCTAssertEqual(placeholders(ko[key]!), placeholders(en[key]!), key)
            XCTAssertNil(en[key]!.range(of: "[가-힣]", options: .regularExpression), key)
        }
    }

    func testRequestedCopyAndInterpolatedValues() {
        let l10n = AppLocalization(defaults: defaults, systemLanguages: ["ko-KR"])
        XCTAssertEqual(l10n.text("launch.loading"), "게임판 세팅 중...")
        XCTAssertEqual(l10n.text("cup.idle"), "통을 흔들어 주사위를 섞어 주세요")
        XCTAssertEqual(l10n.text("cup.ready"), "손을 멈추거나 놓아 주사위를 굴려 주세요.")
        XCTAssertEqual(l10n.text("dice.rolls", arguments: [2, 3]), "굴림 2 / 3")
        l10n.selection = .en
        XCTAssertEqual(l10n.text("dice.selected", arguments: [2, 6]), "Die 2, 6, selected")
        XCTAssertEqual(l10n.text("player.number", arguments: [4]), "Player 4")
    }

    func testSwitchUpdatesCompletedResultNamesAndRanksWithoutChangingScores() {
        let l10n = AppLocalization.shared
        let previous = l10n.selection
        defer { l10n.selection = previous }
        let result = YachtGameResult(scores: [.init(seat: 0, total: 200), .init(seat: 1, total: 200)], localSeat: 0)
        let id = result.id
        l10n.selection = .ko
        XCTAssertEqual(result.standings[1].name, "플레이어 2")
        XCTAssertEqual(result.standings[0].rankLabel, "공동 1위")
        l10n.selection = .en
        XCTAssertEqual(result.standings[1].name, "Player 2")
        XCTAssertEqual(result.standings[0].rankLabel, "Tied #1")
        XCTAssertEqual(result.title, "Joint Winners!")
        XCTAssertEqual(result.id, id)
        XCTAssertEqual(result.standings.map(\.score), [200, 200])
    }

    func testGameLanguageChangesDuringRollWithoutResettingIt() {
        let l10n = AppLocalization.shared
        let previous = l10n.selection
        defer { l10n.selection = previous }
        let game = makeReadyGame()
        XCTAssertTrue(game.beginCupRoll(for: .init(900)))
        settleGame(game)
        let generation = game.sharedGeneration
        l10n.selection = .en
        XCTAssertTrue(game.cupInstruction.hasPrefix("Shake the cup"))
        XCTAssertEqual(game.playerName(forSeat: game.localSeat!), "You")
        l10n.selection = .ko
        XCTAssertTrue(game.cupInstruction.hasPrefix("통을 좌우로"))
        XCTAssertEqual(game.playerName(forSeat: game.localSeat!), "나")
        XCTAssertEqual(game.sharedGeneration, generation)
        XCTAssertTrue(game.ownsRoll(.init(900)))
        game.cancelRoll(for: .init(900))
        settleGame(game)
    }

    func testExistingErrorRetranslatesWithoutLeakingSystemLanguage() async {
        let l10n = AppLocalization.shared
        let previous = l10n.selection
        defer { l10n.selection = previous }
        let status = SharePlayStatus()
        l10n.selection = .ko
        await status.start(isEligible: true) {
            throw NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet,
                          userInfo: [NSLocalizedDescriptionKey: "기기 언어 오류 설명"])
        }
        XCTAssertEqual(status.issue, "네트워크 연결을 확인한 뒤 다시 시도해 주세요.")
        l10n.selection = .en
        XCTAssertEqual(status.issue, "Check your network connection and try again.")
        XCTAssertEqual(status.phase, .failed)
    }
}
