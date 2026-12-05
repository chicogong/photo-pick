import Foundation

enum VideoFailure: Equatable {
    case network, cloud, access, playback, cancelled

    static func reason(_ error: Error?, inCloud: Bool = false) -> Self {
        var current = error as NSError?
        var network = false
        for _ in 0..<6 {
            guard let error = current else { break }
            switch (error.domain, error.code) {
            case (NSPOSIXErrorDomain, 1), (NSPOSIXErrorDomain, 13),
                 ("PHPhotosErrorDomain", 3310), ("PHPhotosErrorDomain", 3311): return .access
            case (NSURLErrorDomain, NSURLErrorCancelled), ("PHPhotosErrorDomain", 3072): return .cancelled
            case (NSURLErrorDomain, _), ("PHPhotosErrorDomain", 3164), ("PHPhotosErrorDomain", 3169):
                network = true
            default: break
            }
            current = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return network ? .network : (inCloud ? .cloud : .playback)
    }

    var message: String {
        switch self {
        case .network: return "网络连接失败，请检查网络后重试"
        case .cloud: return "暂时取不到 iCloud 视频，请稍后重试"
        case .access: return "视频访问被拒绝，请检查照片或网络权限"
        case .playback: return "视频无法播放，可在「照片」中检查"
        case .cancelled: return "视频加载已取消"
        }
    }
}

/// At most one fallback per load. Its own ID invalidates the old player's callbacks.
struct VideoAttempt {
    private(set) var id = UUID()
    private(set) var fallback = false

    mutating func retry(after reason: VideoFailure) -> Bool {
        guard !fallback, reason != .cancelled, reason != .access else { return false }
        fallback = true
        id = UUID()
        return true
    }
}
