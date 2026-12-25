import Foundation

/// Cuts what is said into pieces that can be read at a glance: two short lines, one thought each.
enum Subtitle {
    /// Letters in a line.
    static let line = 40

    /// Pieces of one or two lines, in order.
    static func pieces(_ text: String) -> [String] {
        var thoughts: [String] = []
        for sentence in sentences(text) {
            // Two short sentences belong together.
            if let last = thoughts.last, last.count + sentence.count + 1 <= line * 2, last.count < line {
                thoughts[thoughts.count - 1] = last + " " + sentence
            } else {
                thoughts += fitting(sentence)
            }
        }
        return thoughts.map(balanced)
    }

    /// Seconds a piece stays: thirteen letters a second and a moment to find it.
    static func time(_ piece: String) -> Float { min(6.5, max(2, Float(piece.count) / 13 + 0.5)) }

    private static func sentences(_ text: String) -> [String] {
        var found: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { part, _, _, _ in
            if let part { found.append(part.trimmingCharacters(in: .whitespaces)) }
        }
        return found
    }

    /// Halves a sentence that is too long, after a comma where there is one near the middle.
    private static func fitting(_ sentence: String) -> [String] {
        guard sentence.count > line * 2 || !holds(sentence) else { return [sentence] }
        let (first, second) = cut(sentence, commas: 18)
        return second.isEmpty ? [sentence] : fitting(first) + fitting(second)
    }

    private static func holds(_ text: String) -> Bool {
        guard text.count > line else { return true }
        let (first, second) = cut(text, commas: 5)
        return max(first.count, second.count) <= line + 3
    }

    private static func balanced(_ text: String) -> String {
        guard text.count > line else { return text }
        let (first, second) = cut(text, commas: 5)
        return second.isEmpty ? first : first + "\n" + second
    }

    /// Cuts at the space nearest the middle. One after a comma counts as so many letters nearer.
    private static func cut(_ text: String, commas: Int) -> (String, String) {
        let letters = Array(text)
        let middle = letters.count / 2
        let place = letters.indices.filter { letters[$0] == " " }.min { a, b in
            func away(_ index: Int) -> Int {
                abs(index - middle) - (",;:.".contains(letters[max(0, index - 1)]) ? commas : 0)
            }
            return away(a) < away(b)
        }
        guard let place else { return (text, "") }
        return (String(letters[..<place]), String(letters[(place + 1)...]))
    }
}
