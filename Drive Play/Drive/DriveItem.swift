import Foundation

nonisolated enum MediaKind: Equatable {
    case video
    case audio
    case image

    /// 対応拡張子（iOS ネイティブで再生・表示できるもののみ）
    static func from(fileExtension ext: String) -> MediaKind? {
        switch ext.lowercased() {
        case "mp4", "mov", "m4v": return .video
        case "mp3", "m4a", "wav", "aac": return .audio
        case "jpg", "jpeg", "png", "heic", "webp": return .image
        default: return nil
        }
    }
}

/// Drive API v3 の File リソース（必要なフィールドのみ）
nonisolated struct DriveItem: Identifiable, Hashable, Decodable {
    let id: String
    let name: String
    let mimeType: String
    let size: String?
    let fileExtension: String?
    let modifiedTime: String?

    static let folderMimeType = "application/vnd.google-apps.folder"

    var isFolder: Bool { mimeType == Self.folderMimeType }

    /// API の fileExtension を優先し、無ければファイル名から算出
    var resolvedExtension: String {
        if let ext = fileExtension, !ext.isEmpty { return ext.lowercased() }
        return (name as NSString).pathExtension.lowercased()
    }

    var mediaKind: MediaKind? {
        isFolder ? nil : MediaKind.from(fileExtension: resolvedExtension)
    }

    var byteSize: Int64? { size.flatMap(Int64.init) }

    /// Drive のダウンロード URL には拡張子が無いため、AVURLAsset に渡す MIME タイプを拡張子から決める
    var streamingMIMEType: String? {
        switch resolvedExtension {
        case "mp4": return "video/mp4"
        case "mov": return "video/quicktime"
        case "m4v": return "video/x-m4v"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        case "wav": return "audio/wav"
        case "aac": return "audio/aac"
        default: return nil
        }
    }

    static func == (lhs: DriveItem, rhs: DriveItem) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

nonisolated struct DriveFileList: Decodable {
    let nextPageToken: String?
    let files: [DriveItem]
}
