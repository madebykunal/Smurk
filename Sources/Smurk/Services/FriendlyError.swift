import Foundation

nonisolated struct FriendlyError: Error {
    let message: String

    init(message: String) { self.message = message }

    /// Turns yt-dlp’s technical errors into plain language.
    init(ytdlpOutput: String) {
        let errorLines = ytdlpOutput.split(separator: "\n").filter { $0.contains("ERROR") }
        let text = (errorLines.isEmpty ? ytdlpOutput : errorLines.joined(separator: "\n")).lowercased()
        let rules: [(needles: [String], message: String)] = [
            (["unsupported url"], "Smurk couldn’t find a video on this page."),
            (["private video", "this video is private"], "This video is private."),
            (["confirm your age", "age-restricted", "inappropriate for some users"],
             "This video is age-restricted. Turn on “Use sign-ins from” in Settings and try again."),
            (["not a bot", "sign in to confirm", "login required", "log in", "logged-in", "requires authentication", "cookies"],
             "This site wants you to be signed in. Pick your browser under “Use sign-ins from” in Settings."),
            (["video unavailable", "has been removed", "no longer available", "does not exist", "http error 404", "not found"],
             "This video isn’t available anymore."),
            (["not available in your country", "geo restrict", "geo-restrict"], "This video isn’t available in your country."),
            (["members-only", "join this channel", "premium", "subscriber"], "This video is only for paying members."),
            (["live event will begin", "premieres in", "is upcoming"], "This video hasn’t started yet."),
            (["unable to download webpage", "nodename nor servname", "timed out", "connection", "network is unreachable", "getaddrinfo"],
             "Couldn’t reach the site. Check your internet connection."),
            (["requested format is not available", "no video formats"], "No downloadable video was found at this link."),
            (["drm"], "This video is copy-protected and can’t be downloaded."),
            (["no space left"], "Your Mac is out of storage space."),
            (["permission denied", "operation not permitted"], "Smurk isn’t allowed to save to that folder. Pick another folder in Settings."),
            (["http error 403"], "The site refused the download. Try updating the tools in Settings."),
        ]
        for rule in rules where rule.needles.contains(where: text.contains) {
            message = rule.message
            return
        }
        message = "Something went wrong with this link. Try updating the tools in Settings, then try again."
    }
}
