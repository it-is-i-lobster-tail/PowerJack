//
//  SharedLink.swift
//  PowerJack
//
//  A template or an exercise sent as a link. The file rides in the part of the link after "#",
//  which browsers never send to the server, so nothing shared is stored or seen there.
//

import Compression
import Foundation

nonisolated enum SharedLink {
    /// The domain the Cloudflare page is served from. Nil turns links off: Share then sends a file only.
    /// Changing it also needs `applinks:<host>` in PowerJack.entitlements and the powerjack-web site.
    static let host: String? = "powerjack.app"
    static let path = "/i"
    /// Opens the app straight from the "Open in PowerJack" button on the web page.
    static let scheme = "powerjack"
    static let schemeHost = "import"

    /// A link for the file, or nil while link sharing isn't set up.
    static func url(for file: SharedFile) throws -> URL? {
        guard let host else { return nil }
        return try url(for: file, host: host)
    }

    static func url(for file: SharedFile, host: String) throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.fragment = try payload(for: file)
        guard let url = components.url else { throw SharedFileError.unreadable }
        return url
    }

    /// The file in a share link, or nil when the URL isn't one.
    static func file(from url: URL, host: String? = SharedLink.host) throws -> SharedFile? {
        guard isShareLink(url, host: host) else { return nil }
        guard let fragment = URLComponents(url: url, resolvingAgainstBaseURL: false)?.fragment,
              let compressed = Data(base64URLEncoded: fragment),
              let data = inflated(compressed, limit: SharedFile.maximumBytes) else {
            throw SharedFileError.unreadable
        }
        return try SharedFile.decode(data)
    }

    /// Unpacks the link, stopping as soon as it grows past `limit`, so a crafted link
    /// that unpacks to gigabytes can't use up the phone's memory.
    static func inflated(_ compressed: Data, limit: Int) -> Data? {
        var data = Data()
        do {
            let filter = try OutputFilter(.decompress, using: .zlib) { chunk in
                guard let chunk else { return }
                data.append(chunk)
                if data.count > limit { throw SharedFileError.unreadable }
            }
            try filter.write(compressed)
            try filter.finalize()
        } catch {
            return nil
        }
        return data
    }

    static func isShareLink(_ url: URL, host: String? = SharedLink.host) -> Bool {
        switch url.scheme?.lowercased() {
        case "https":
            guard let host else { return false }
            return url.host()?.lowercased() == host.lowercased() && (url.path() == path || url.path() == path + "/")
        case scheme:
            return url.host()?.lowercased() == schemeHost
        default:
            return false
        }
    }

    /// Raw DEFLATE (what `.zlib` writes), then base64url, so the web page can read it too.
    static func payload(for file: SharedFile) throws -> String {
        let compressed = try (file.encoded() as NSData).compressed(using: .zlib) as Data
        return compressed.base64URLEncodedString()
    }
}

extension Data {
    nonisolated func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    nonisolated init?(base64URLEncoded string: String) {
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        self.init(base64Encoded: base64)
    }
}
