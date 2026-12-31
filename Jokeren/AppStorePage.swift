import Foundation

/// The page of this app in the App Store.
enum AppStorePage {
    /// The numeric Apple ID of the app (App Store Connect → App Information → Apple ID).
    /// As long as this is nil, the app shows no button to the App Store.
    static let appID: String? = "6850865130"

    static var url: URL? { appID.flatMap(url(for:)) }

    static func url(for id: String) -> URL? {
        guard !id.isEmpty, id.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return URL(string: "https://apps.apple.com/app/id\(id)")
    }
}
