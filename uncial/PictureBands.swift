import AppKit

/// A picture too large for one bitmap: a table of thousands of points, which at a screen's two
/// pixels a point is hundreds of megabytes. It is kept as a coarse picture of the whole, the `NSImage`
/// everything else knows it by (its size is the table's, so the text is laid out around it as around
/// any picture), and as sharp bands across it that are drawn when they show and given up when others
/// are needed more: `InlineLayoutManager` draws the coarse picture and the bands that are here over
/// it, and asks for the ones that are not. `DiagramWebRenderer` makes them.
@MainActor
final class PictureBands {
    /// Posted with the bands as its object when one of them has been drawn.
    static let landed = Notification.Name("PictureBands.landed")

    /// What the picture is of, and the table as the page has it, staged again for a band.
    let request: DiagramRequest
    let html: String
    /// The whole picture in points.
    let size: NSSize
    /// A band's height in points (the last one is what is left), and its pixels per point.
    let height: CGFloat
    let pixels: CGFloat
    private var images: [Int: NSImage] = [:]
    /// The bands wanted now: those that show and one beyond at either end. One asked for earlier
    /// that is no longer among them is not drawn when its turn on the stage comes.
    private(set) var wanted: Set<Int> = []
    /// The bands asked for and not here yet.
    var pending: Set<Int> = []
    /// Has the bands that are wanted and not here drawn.
    var draw: ((PictureBands) -> Void)?

    init(request: DiagramRequest, html: String, size: NSSize, height: CGFloat, pixels: CGFloat) {
        self.request = request
        self.html = html
        self.size = size
        self.height = max(1, height)
        self.pixels = pixels
    }

    var count: Int { max(1, Int((size.height / height).rounded(.up))) }

    /// Where band `index` lies in the picture, in points from its top left corner.
    func rect(of index: Int) -> NSRect {
        let top = CGFloat(index) * height
        return NSRect(x: 0, y: top, width: size.width, height: max(0, min(height, size.height - top)))
    }

    /// The bands that hold any of the picture between `top` and `bottom`, points from its top.
    func bands(from top: CGFloat, to bottom: CGFloat) -> ClosedRange<Int> {
        let first = min(max(Int((top / height).rounded(.down)), 0), count - 1)
        let last = min(max(Int((bottom / height).rounded(.up)) - 1, first), count - 1)
        return first...last
    }

    func image(at index: Int) -> NSImage? {
        images[index]
    }

    /// Says which bands show; they, and one beyond at either end, are drawn if they are not here.
    func show(_ shown: ClosedRange<Int>) {
        let next = Set(max(shown.lowerBound - 1, 0)...min(shown.upperBound + 1, count - 1))
        guard next != wanted else { return }
        wanted = next
        if next.contains(where: { images[$0] == nil && !pending.contains($0) }) { draw?(self) }
    }

    func keep(_ image: NSImage, at index: Int) {
        images[index] = image
    }

    func drop(_ index: Int) {
        images[index] = nil
    }

    private nonisolated(unsafe) static var key: UInt8 = 0

    /// The bands of the picture `image` is the coarse whole of; nil for any other picture.
    static func of(_ image: NSImage) -> PictureBands? {
        objc_getAssociatedObject(image, &key) as? PictureBands
    }

    /// Makes `image` the coarse whole these bands are of: they live as long as it does.
    func attach(to image: NSImage) {
        objc_setAssociatedObject(image, &Self.key, self, .OBJC_ASSOCIATION_RETAIN)
    }
}
