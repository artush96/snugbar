import AppKit

extension NSPasteboard {
    /// Replaces what is on the clipboard.
    func write(_ clip: SavedClip) {
        clearContents()
        switch clip {
        case .text(let parts):
            for (type, data) in parts { setData(data, forType: PasteboardType(type)) }
        case .image(let picture):
            let item = NSPasteboardItem()
            let type = ClipFiles.type(of: picture) ?? .png
            item.setData(picture, forType: PasteboardType(type.identifier))
            // Older apps know only TIFF. It is large, so it is made when an app asks for it.
            if type != .tiff { item.setDataProvider(TIFFProvider(picture), forTypes: [.tiff]) }
            writeObjects([item])
        case .files(let urls): writeObjects(urls.map { $0 as NSURL })
        case .gone: break
        }
    }
}

private final class TIFFProvider: NSObject, NSPasteboardItemDataProvider {
    private let picture: Data

    init(_ picture: Data) { self.picture = picture }

    func pasteboard(
        _ pasteboard: NSPasteboard?, item: NSPasteboardItem,
        provideDataForType type: NSPasteboard.PasteboardType
    ) {
        if let tiff = ClipFiles.convert(picture, to: .tiff) { item.setData(tiff, forType: type) }
    }
}
