import Foundation

/// Finds the link that joins an online meeting in the text of a calendar event.
///
/// Anyone can send an invitation, so only join pages of known services count. Other links in
/// the text, such as phone numbers and meeting options, are left out.
public enum MeetingLink {
    /// Returns the first join link in the given texts, in order.
    public static func find(in texts: [String?]) -> URL? {
        for text in texts {
            guard let text = text?.replacingOccurrences(of: "&amp;", with: "&") else { continue }
            var rest = text[...]
            // Brackets and letters outside ASCII end a link, because text can follow it without a space.
            let pattern = #"https://[A-Za-z0-9._~:/?#@!$&+,;=%-]+"#
            while let range = rest.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                let link = rest[range].trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!"))
                if let url = URL(string: link).map(unwrapped), isJoinPage(url) { return url }
                rest = rest[range.upperBound...]
            }
        }
        return nil
    }

    /// Outlook can replace links with ones that pass through its Safe Links check.
    private static func unwrapped(_ url: URL) -> URL {
        guard isHost(url, "safelinks.protection.outlook.com"),
              let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                  .queryItems?.first(where: { $0.name == "url" })?.value else { return url }
        return URL(string: target) ?? url
    }

    private static func isJoinPage(_ url: URL) -> Bool {
        // A user name before the host can make a link look like it goes somewhere else.
        guard url.scheme?.lowercased() == "https", url.user == nil else { return false }
        let path = url.path.lowercased()
        func starts(_ prefixes: String...) -> Bool { prefixes.contains { path.hasPrefix($0) && path != $0 } }
        switch url.host?.lowercased() {
        case "teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft", "gov.teams.microsoft.us":
            return starts("/l/meetup-join/", "/meet/")
        case "meet.google.com":
            return path.range(of: "^/[a-z]{3}-[a-z]{4}-[a-z]{3}$", options: .regularExpression) != nil
        default:
            if isHost(url, "zoom.us") || isHost(url, "zoomgov.com") { return starts("/j/", "/my/", "/w/") }
            if isHost(url, "webex.com") {
                return starts("/meet/", "/join/") || path.hasSuffix("/j.php")
            }
            return false
        }
    }

    private static func isHost(_ url: URL, _ domain: String) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == domain || host.hasSuffix(".\(domain)")
    }
}
