import CryptoKit
import Foundation
import SwiftUI
import UIKit

final class CoverCache {
    static let shared = CoverCache()

    private let memory = NSCache<NSString, UIImage>()
    private let colorMemory = NSCache<NSString, UIColor>()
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
        colorMemory.countLimit = 400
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

        if let localURL = DownloadsManager.shared.localCoverURL(for: track.id),
           let data = try? Data(contentsOf: localURL),
           let image = UIImage(data: data) {
            memory.setObject(image, forKey: key as NSString, cost: data.count)
            return image
        }

        let fileURL = diskURL(for: key)
        if let data = try? Data(contentsOf: fileURL), let image = UIImage(data: data) {
            memory.setObject(image, forKey: key as NSString, cost: data.count)
            return image
        }

        guard NetworkMonitor.shared.isConnected else {
            return nil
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

    func averageColor(for track: Track, size: Int = 300, configuration: ServerConfiguration) async -> Color? {
        if track.has_cover == false {
            return nil
        }
        let key = cacheKey(track: track, size: size)
        if let cached = colorMemory.object(forKey: key as NSString) {
            return Color(uiColor: cached)
        }
        guard let image = await image(for: track, size: size, configuration: configuration),
              let color = ArtworkColor.averageColor(of: image) else {
            return nil
        }
        colorMemory.setObject(color, forKey: key as NSString)
        return Color(uiColor: color)
    }
}
