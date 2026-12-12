import Foundation

struct MediaAsset: Identifiable, Codable {
    let id: UUID
    var fileName: String
    var assetType: AssetType
    var localPath: String
    var byteCount: Int64
    var orderIndex: Int
    var durationSeconds: Double
    var createdAt: Date

    enum AssetType: String, Codable {
        case image
        case video
        case audio
    }

    init(id: UUID = UUID(), fileName: String, assetType: AssetType, localPath: String, byteCount: Int64, orderIndex: Int, durationSeconds: Double = 0, createdAt: Date = Date()) {
        self.id = id
        self.fileName = fileName
        self.assetType = assetType
        self.localPath = localPath
        self.byteCount = byteCount
        self.orderIndex = orderIndex
        self.durationSeconds = durationSeconds
        self.createdAt = createdAt
    }
}

enum MediaDirectories {
    static var images: URL {
        AppDirectories.folder("Media/Images")
    }

    static var videos: URL {
        AppDirectories.folder("Media/Videos")
    }

    static var exports: URL {
        AppDirectories.folder("Media/Exports")
    }

    static func directory(for type: MediaAsset.AssetType) -> URL {
        switch type {
        case .image: return images
        case .video: return videos
        case .audio: return AppDirectories.folder("Media/Audio")
        }
    }
}
