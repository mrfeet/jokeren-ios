import Foundation
@preconcurrency import GameKit
import Observation
import UIKit

/// Aanmelden bij Game Center, spelers zoeken en uitnodigen, en uitnodigingen aannemen.
@MainActor
@Observable
final class GameCenter: NSObject {
    enum Access: Equatable {
        case checking
        case ready
        case signedOut
        /// Schermtijd of ouderlijk toezicht staat online spelen niet toe.
        case restricted
        /// Deze build is gemaakt zonder Game Center (zie Config/Shared.xcconfig).
        case notInBuild
    }

    enum Origin {
        /// Zelf gezocht of uitgenodigd: een nieuw spel.
        case matchmaker
        /// Een uitnodiging van deze speler; dat kan ook een uitnodiging zijn om terug te komen.
        case invite(from: String)
        /// "Terug naar tafel".
        case rejoin
    }

    private(set) var access: Access
    /// De laatste fout van Game Center, om te tonen.
    private(set) var problem: String?
    /// Er wordt op dit moment verbinding gemaakt.
    private(set) var isBusy = false
    @ObservationIgnored var onMatch: ((GKMatch, Origin) -> Void)?
    /// Er is een uitnodiging aangenomen: laat het online scherm zien.
    @ObservationIgnored var onInvite: (() -> Void)?
    /// Het inlogscherm van Game Center; tonen we pas als je online wilt spelen.
    @ObservationIgnored private var loginScreen: UIViewController?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var listening = false

    override init() {
        access = Self.isInBuild ? .checking : .notInBuild
        super.init()
    }

    /// Of deze build het recht `com.apple.developer.game-center` heeft (de bouwinstelling JOKEREN_GAME_CENTER).
    static var isInBuild: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "JokerenGameCenter") as? String) == "YES"
    }

    // MARK: Aanmelden

    /// Meldt zich stil aan zodra de app start, zodat een uitnodiging ook aankomt als die de app opent.
    /// Er verschijnt nooit vanzelf een inlogscherm.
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
            return
        }
        problem = nil
        access = me.isMultiplayerGamingRestricted ? .restricted : .ready
        if !listening {
            listening = true
            me.register(self)
        }
    }

    var canShowLogin: Bool { loginScreen != nil }

    func showLogin() {
        guard let loginScreen else { return }
        present(loginScreen)
    }

    // MARK: Spelers zoeken

    /// Het scherm van Game Center om vrienden uit te nodigen of andere spelers te zoeken.
    func findPlayers(inviting players: [GKPlayer] = []) {
        guard access == .ready else { return }
        problem = nil
        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = 4
        request.defaultNumberOfPlayers = 2
        // Alleen apps die dezelfde berichten kennen, komen bij elkaar.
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

    /// Terug naar een tafel waar je wegviel: de gastheer zoekt in dezelfde groep (zie `GameKitTransport`).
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

    // MARK: Schermen van GameKit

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
    /// Je nam een uitnodiging aan (in Berichten of Game Center), misschien terwijl de app nog dicht was.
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

    /// Je koos in Game Center om met deze spelers te spelen.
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
