import Foundation
@preconcurrency import GameKit
import Observation
import UIKit

/// Signing in to Game Center, finding and inviting players, and accepting invitations.
@MainActor
@Observable
final class GameCenter: NSObject {
    enum Access: Equatable {
        case checking
        case ready
        case signedOut
        /// Screen Time or parental controls do not allow online play.
        case restricted
        /// This build was made without Game Center (see Config/Shared.xcconfig).
        case notInBuild
    }

    enum Origin {
        /// Searched or invited yourself: a new game.
        case matchmaker
        /// An invitation from this player; it can also be an invitation to come back.
        case invite(from: String)
        /// "Back to the table".
        case rejoin
    }

    private(set) var access: Access
    /// The last error from Game Center, to show to the player.
    private(set) var problem: String?
    /// A connection is being made at this moment.
    private(set) var isBusy = false
    @ObservationIgnored var onMatch: ((GKMatch, Origin) -> Void)?
    /// An invitation was accepted: show the online screen.
    @ObservationIgnored var onInvite: (() -> Void)?
    /// The Game Center sign-in screen; we only show it once you want to play online.
    @ObservationIgnored private var loginScreen: UIViewController?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var listening = false

    @ObservationIgnored private let achievements: AchievementTracker?
    /// The player whose achievements are being fetched.
    @ObservationIgnored private var fetching: String?

    init(achievements: AchievementTracker? = nil) {
        self.achievements = achievements
        access = Self.isInBuild ? .checking : .notInBuild
        super.init()
    }

    /// Whether this build has the `com.apple.developer.game-center` entitlement (the build setting JOKEREN_GAME_CENTER).
    static var isInBuild: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "JokerenGameCenter") as? String) == "YES"
    }

    // MARK: Signing in

    /// Signs in silently as soon as the app starts, so that an invitation also arrives if it is what opens the app.
    /// A sign-in screen never appears by itself.
    func start() {
        guard !started, access != .notInBuild else { return }
        started = true
        GKLocalPlayer.local.authenticateHandler = { [weak self] screen, error in
            MainActor.assumeIsolated { self?.authenticationChanged(screen, error) }
        }
    }

    private func authenticationChanged(_ screen: UIViewController?, _ error: Error?) {
        loginScreen = screen
        problem = screen == nil ? error?.localizedDescription : nil
        let me = GKLocalPlayer.local
        guard me.isAuthenticated else {
            access = .signedOut
            achievements?.signedOut()
            return
        }
        problem = nil
        access = me.isMultiplayerGamingRestricted ? .restricted : .ready
        if !listening {
            listening = true
            me.register(self)
        }
        syncAchievements(of: me.gamePlayerID)
    }

    // MARK: Achievements

    /// Fetches what this player already has, after which new achievements go straight to Game Center. If this fails,
    /// everything stays on the device until the next time GameKit reports the sign-in.
    private func syncAchievements(of player: String) {
        guard let achievements, fetching != player else { return }
        fetching = player
        achievements.signedOut()
        Task {
            do {
                let known = try await GKAchievement.loadAchievements().compactMap { item in
                    Achievement(id: item.identifier).map { ($0, item.percentComplete) }
                }
                guard fetching == player, GKLocalPlayer.local.isAuthenticated,
                      GKLocalPlayer.local.gamePlayerID == player else { return }
                achievements.signedIn(as: player, known: Dictionary(known, uniquingKeysWith: max)) { Self.report($0) }
            } catch {
                print("Achievements could not be loaded: \(error)")
            }
            if fetching == player { fetching = nil }
        }
    }

    /// If this fails, the achievements follow at the next sign-in, because the device keeps them.
    private static func report(_ percentages: [Achievement: Double]) {
        let items = percentages.map { achievement, percentage in
            let item = GKAchievement(identifier: achievement.id)
            item.percentComplete = percentage
            item.showsCompletionBanner = true
            return item
        }
        GKAchievement.report(items) { error in
            if let error { print("Achievements could not be reported: \(error)") }
        }
    }

    var canShowLogin: Bool { loginScreen != nil }

    func showLogin() {
        guard let loginScreen else { return }
        present(loginScreen)
    }

    // MARK: Finding players

    /// The Game Center screen for inviting friends or finding other players.
    func findPlayers(inviting players: [GKPlayer] = []) {
        guard access == .ready else { return }
        problem = nil
        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = 4
        request.defaultNumberOfPlayers = 2
        // Only apps that know the same messages are matched.
        request.playerGroup = Wire.version
        request.inviteMessage = L.inviteMessage
        if !players.isEmpty { request.recipients = Array(players.prefix(3)) }
        guard let screen = GKMatchmakerViewController(matchRequest: request) else {
            problem = L.noMatch
            return
        }
        screen.matchmakerDelegate = self
        present(screen)
    }

    /// Back to a table where you dropped out: the host searches in the same group (see `GameKitTransport`).
    func rejoin(table: String) {
        guard access == .ready, !isBusy else { return }
        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = 2
        request.playerGroup = GameKitTransport.group(for: table)
        request.playerAttributes = GameKitTransport.returningAttributes
        connect(.rejoin) { try await GKMatchmaker.shared().findMatch(for: request) }
    }

    func cancelSearch() {
        GKMatchmaker.shared().cancel()
        isBusy = false
    }

    private func connect(_ origin: Origin, _ find: @escaping () async throws -> GKMatch) {
        isBusy = true
        problem = nil
        Task {
            do {
                let match = try await find()
                isBusy = false
                onMatch?(match, origin)
            } catch {
                isBusy = false
                if (error as? GKError)?.code != .cancelled { problem = error.localizedDescription }
            }
        }
    }

    // MARK: GameKit screens

    private func present(_ screen: UIViewController) {
        guard var top = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        guard top !== screen else { return }
        top.present(screen, animated: true)
    }
}

extension GameCenter: GKMatchmakerViewControllerDelegate {
    nonisolated func matchmakerViewControllerWasCancelled(_ viewController: GKMatchmakerViewController) {
        MainActor.assumeIsolated { viewController.dismiss(animated: true) }
    }

    nonisolated func matchmakerViewController(_ viewController: GKMatchmakerViewController, didFailWithError error: Error) {
        MainActor.assumeIsolated {
            viewController.dismiss(animated: true)
            problem = error.localizedDescription
        }
    }

    nonisolated func matchmakerViewController(_ viewController: GKMatchmakerViewController, didFind match: GKMatch) {
        MainActor.assumeIsolated {
            viewController.dismiss(animated: true)
            onMatch?(match, .matchmaker)
        }
    }
}

extension GameCenter: GKLocalPlayerListener {
    /// You accepted an invitation (in Messages or Game Center), perhaps while the app was still closed.
    nonisolated func player(_ player: GKPlayer, didAccept invite: GKInvite) {
        nonisolated(unsafe) let invite = invite
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.onInvite?()
                self.connect(.invite(from: invite.sender.gamePlayerID)) {
                    try await GKMatchmaker.shared().match(for: invite)
                }
            }
        }
    }

    /// You chose in Game Center to play with these players.
    nonisolated func player(_ player: GKPlayer, didRequestMatchWithRecipients recipientPlayers: [GKPlayer]) {
        nonisolated(unsafe) let recipientPlayers = recipientPlayers
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.onInvite?()
                self.findPlayers(inviting: recipientPlayers)
            }
        }
    }
}
