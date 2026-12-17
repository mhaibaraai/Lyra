import Foundation

enum MediaFilter {
    static func skip(title: String, artist: String, info: String) -> Bool {
        let kind = info.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["spotify:episode:", "spotify:show:", "spotify:ad:", "spotify:advertisement:"].contains(
            where: kind.hasPrefix)
        {
            return true
        }
        if ["podcast", "podcasts", "播客", "有声书", "audiobook", "instrumental", "纯音乐", "广告", "advertisement"].contains(
            kind)
        {
            return true
        }
        let label = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["advertisement", "spotify ad", "广告", "廣告"].contains(label),
            artist.isEmpty || artist.lowercased() == "spotify"
        {
            return true
        }
        return marked(label)
    }

    static func instrumental(_ lines: [Line]) -> Bool {
        let labels = ["纯音乐请欣赏", "純音樂請欣賞", "纯音乐", "純音樂", "instrumental", "music only"]
        let text = lines.filter { !$0.isBlank }
        return !text.isEmpty
            && text.allSatisfy { line in
                let value = TrackInfo.normalized(line.text)
                return labels.contains { TrackInfo.normalized($0) == value }
            }
    }

    private static func marked(_ value: String) -> Bool {
        value.range(
            of:
                #"(?i)(^|[-–—（(\[【]\s*)(instrumental(?: version)?|off vocal|karaoke(?: version)?|纯音乐|純音樂|伴奏(?:版)?|无人声|無人聲|纯音乐版)\s*[)）\]】]?$"#,
            options: .regularExpression) != nil
    }
}
