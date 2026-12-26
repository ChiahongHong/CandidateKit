// Copyright (c) 2026 and onwards Chiahong Hong.
//
// Permission is hereby granted, free of charge, to any person
// obtaining a copy of this software and associated documentation
// files (the "Software"), to deal in the Software without
// restriction, including without limitation the rights to use,
// copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the
// Software is furnished to do so, subject to the following
// conditions:
//
// The above copyright notice and this permission notice shall be
// included in all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
// OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
// NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
// HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
// WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
// FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
// OTHER DEALINGS IN THE SOFTWARE.
import Foundation

/// The run of candidates that the key labels currently number. Drawing, key selection and
/// VoiceOver all ask it, so a label always names the candidate that its key selects.
internal struct CandidateNumbering {
    var range: Range<Int>
    var keyLabels: [CandidateKeyLabel]

    func candidateIndex(atSlot slot: Int) -> Int? {
        (0..<range.count).contains(slot) ? range.lowerBound + slot : nil
    }

    func candidateIndex(forKey key: Character) -> Int? {
        keyLabels.firstIndex { $0.key.count == 1 && $0.key.first == key }
            .flatMap(candidateIndex(atSlot:))
    }

    /// Nil when no label is shown beside the candidate.
    func label(for candidateIndex: Int) -> String? {
        let slot = candidateIndex - range.lowerBound
        guard range.contains(candidateIndex), keyLabels.indices.contains(slot),
            !keyLabels[slot].displayedText.isEmpty
        else { return nil }
        return keyLabels[slot].displayedText
    }
}
