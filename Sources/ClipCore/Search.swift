import Foundation

public enum Search {
    /// Every word typed must appear, in any order, ignoring case and accents. Image text counts too.
    public static func filter(_ items: [ClipItem], query: String, kind: ClipKind?) -> [ClipItem] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        return items.filter { item in
            guard kind == nil || item.kind == kind else { return false }
            return words.allSatisfy { word in
                [item.text, item.ocr ?? ""].contains {
                    $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                }
            }
        }
    }
}
