import SwiftUI

extension AttributedString {
    /// Paints every link with the client's accent.
    ///
    /// Otherwise a mention inside a quote or a list can inherit the surrounding secondary colour and read as
    /// plain grey text, while the same mention outside a quote is green. Giving the link run its own foreground
    /// keeps mentions consistent in every block type.
    var withSeekLinkTint: AttributedString {
        var copy = self
        for run in Array(runs) where run.link != nil {
            copy[run.range].foregroundColor = Color.seekGreen
        }
        return copy
    }
}
