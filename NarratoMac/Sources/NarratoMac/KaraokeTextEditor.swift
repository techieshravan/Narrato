import AppKit
import SwiftUI

struct KaraokeTextEditor: NSViewRepresentable {
    @Binding var text: String
    var highlightedRange: NSRange?

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        let textView = NSTextView()
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.font = NSFont.systemFont(ofSize: 16)
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.heightTracksTextView = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.string = text

        scrollView.documentView = textView
        context.coordinator.textView = textView
        applyHighlight(in: textView, range: highlightedRange)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        context.coordinator.isProgrammaticUpdate = true
        if textView.string != text {
            textView.string = text
        }
        applyHighlight(in: textView, range: highlightedRange)
        context.coordinator.isProgrammaticUpdate = false
    }

    private func applyHighlight(in textView: NSTextView, range: NSRange?) {
        let fullRange = NSRange(location: 0, length: (textView.string as NSString).length)
        let selectedRanges = textView.selectedRanges.filter { value in
            guard let range = value.rangeValue as NSRange? else { return false }
            return range.location + range.length <= fullRange.length
        }

        textView.textStorage?.beginEditing()
        textView.textStorage?.setAttributes(
            [
                .font: NSFont.systemFont(ofSize: 16),
                .foregroundColor: NSColor.labelColor
            ],
            range: fullRange
        )

        if let range,
           range.location >= 0,
           range.length > 0,
           range.location + range.length <= fullRange.length {
            textView.textStorage?.addAttributes(
                [
                    .backgroundColor: NSColor.systemGreen.withAlphaComponent(0.28),
                    .foregroundColor: NSColor.labelColor,
                    .font: NSFont.boldSystemFont(ofSize: 16)
                ],
                range: range
            )
            textView.scrollRangeToVisible(range)
        }

        textView.textStorage?.endEditing()
        if !selectedRanges.isEmpty {
            textView.selectedRanges = selectedRanges
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        @Binding var text: String
        weak var textView: NSTextView?
        var isProgrammaticUpdate = false

        init(text: Binding<String>) {
            _text = text
        }

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate,
                  let textView = notification.object as? NSTextView else {
                return
            }
            text = textView.string
        }
    }
}
