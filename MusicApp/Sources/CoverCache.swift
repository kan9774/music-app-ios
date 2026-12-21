import CryptoKit
import Foundation
import UIKit

final class CoverCache {
    static let shared = CoverCache()

    private let memory = NSCache<NSString, UIImage>()
    private let directory: URL
    private let session: URLSession
    private let ioQueue = DispatchQueue(label: "com.kan9774.musicappios.cover-cache-io")

    private init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        directory = base.appendingPathComponent("Covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)

        memory.countLimit = 200
        memory.totalCostLimit = 64 * 1024 * 1024
    }

    private func cacheKey(track: Track, size: Int) -> String {
        "\(track.id)-\(track.revision ?? 0)-\(size)"
    }

    private func diskURL(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(hex).appendingPathExtension("img")
    }

    func image(for track: Track, size: Int, configuration: ServerConfiguration) async -> UIImage? {
        if track.has_cover == false {
            return nil
        }

        let key = cacheKey(track: track, size: size)
        if let cached = memory.object(forKey: key as NSString) {
            return cached
        }

        let fileURL = diskURL(for: key)
        if let data = try? Data(contentsOf: fileURL), let image = UIImage(data: data) {
            memory.setObject(image, forKey: key as NSString, cost: data.count)
            return image
        }

        guard let request = APIClient.coverRequest(for: track, size: size, configuration: configuration) else {
            return nil
        }

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  let image = UIImage(data: data) else {
                return nil
            }
            memory.setObject(image, forKey: key as NSString, cost: data.count)
            ioQueue.async {
                try? data.write(to: fileURL, options: .atomic)
            }
            return image
        } catch {
            return nil
        }
    }
}
