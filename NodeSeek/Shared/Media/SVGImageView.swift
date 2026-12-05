import SwiftUI
import WebKit

/// An SVG the reader cannot decode with ImageIO, drawn in a web view instead.
struct SVGImageView: View {
    let svg: String

    private var aspect: CGFloat { Self.aspectRatio(of: svg) ?? 1.6 }

    var body: some View {
        SVGWebView(svg: svg)
            .frame(maxWidth: .infinity)
            .aspectRatio(aspect, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 12))
    }

    /// Reads the drawing's own proportions so the view can give the web view a height.
    static func aspectRatio(of svg: String) -> CGFloat? {
        guard let tag = svg.range(of: "<svg[^>]*>", options: .regularExpression) else { return nil }
        let root = String(svg[tag])
        if let box = root.range(of: "viewBox\\s*=\\s*[\"']([^\"']+)[\"']", options: .regularExpression) {
            let numbers = String(root[box])
                .replacingOccurrences(of: "[^0-9.\\- ]", with: " ", options: .regularExpression)
                .split(separator: " ")
                .compactMap { Double($0) }
            if numbers.count >= 4, numbers[2] > 0, numbers[3] > 0 {
                return CGFloat(numbers[2] / numbers[3])
            }
        }
        if let width = number(in: root, attribute: "width"), let height = number(in: root, attribute: "height"),
           width > 0, height > 0 {
            return CGFloat(width / height)
        }
        return nil
    }

    private static func number(in root: String, attribute: String) -> Double? {
        guard let range = root.range(of: "\(attribute)\\s*=\\s*[\"']([0-9.]+)", options: .regularExpression) else { return nil }
        return Double(root[range].replacingOccurrences(of: "[^0-9.]", with: "", options: .regularExpression))
    }
}

private struct SVGWebView: UIViewRepresentable {
    let svg: String

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.scrollView.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        view.loadHTMLString("""
        <!DOCTYPE html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>html,body{margin:0;padding:0;background:transparent}svg{display:block;width:100%;height:100%}</style>
        </head><body>\(svg)</body></html>
        """, baseURL: nil)
    }
}
