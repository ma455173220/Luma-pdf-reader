import PDFKit

/// Sticky notes (PDF text annotations) on screen and on paper.
///
/// The system engine draws a sticky note as a large icon of its own, which cannot be made smaller.
/// 知白 hides that icon wherever it paints a page, and the main page view draws the note itself at
/// the size of a note sign; thumbnails, previews and the magnifier show no notes. 知白 prints no
/// sticky notes. Both are flags of the document read into memory only: saving writes notes from the
/// file and the reader's changes, never these flags. Used on the main thread, where pages are painted.
public enum StickyNotes {
    /// The notes whose engine icon 知白 hid, kept weakly: a note let go of is forgotten.
    private static let hidden = NSHashTable<PDFAnnotation>.weakObjects()

    static func isStickyNote(_ annotation: PDFAnnotation) -> Bool { annotation.type == "Text" }

    /// Hides the engine's icon of each sticky note on the page the first time the page is painted
    /// anywhere, so that every view shows the page the same way. A note the file already hides, and a
    /// reply in a discussion, which readers show inside the discussion, are not drawn by 知白 either.
    public static func takeOver(_ page: PDFPage) {
        for annotation in page.annotations where isStickyNote(annotation) && annotation.shouldDisplay && !hidden.contains(annotation)
            && annotation.value(forAnnotationKey: PDFAnnotationKey(rawValue: "/IRT")) == nil {
            annotation.shouldDisplay = false
            hidden.add(annotation)
        }
    }

    /// Whether 知白 draws this note itself on the main page view.
    public static func isDrawnByLuma(_ annotation: PDFAnnotation) -> Bool { hidden.contains(annotation) }

    /// Before printing: no sticky note of the document goes on paper, hidden or not, reply or not.
    /// Hiding alone does not keep a note off paper (tried on the Mac); only the print flag does.
    /// What the screen shows is not changed.
    public static func keepOffPaper(_ document: PDFDocument) {
        for index in 0..<document.pageCount {
            for annotation in document.page(at: index)?.annotations ?? [] where isStickyNote(annotation) {
                annotation.shouldPrint = false
            }
        }
    }
}
