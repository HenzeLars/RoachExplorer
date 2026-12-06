import Foundation

/// Remembers where every mounted network share came from, so a favourite can
/// reconnect after a reboot or an eject. The mount table is the one place that
/// knows the origin of a share no matter who mounted it — this app, Finder,
/// or a login item — so it is read rather than only recorded at connect time.
/// Credentials are stripped on the way in: only scheme, host and share stay.
enum ShareOrigins {
    /// Re-read the mount table and store what changed. Runs off the main
    /// thread; a favourite whose server is gone never blocks on it.
    static func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let found = scan()
            guard !found.isEmpty else { return }
            var settings = SettingsStore.load()
            var changed = false
            for (root, origin) in found where settings.shareOrigins[root] != origin {
                settings.shareOrigins[root] = origin
                changed = true
            }
            if changed { SettingsStore.save(settings) }
        }
    }

    /// The mount table right now, as mount point → origin URL.
    static func scan() -> [String: String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/mount")
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return [:]
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return parse(String(data: data, encoding: .utf8) ?? "")
    }

    /// One line per mount: `<source> on <dest> (<fstype>, …)`. Pure, so the
    /// rules can be tested without a machine to mount on.
    static func parse(_ mountOutput: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in mountOutput.split(separator: "\n") {
            guard let on = line.range(of: " on ") else { continue }
            let source = String(line[line.startIndex..<on.lowerBound])
            let rest = line[on.upperBound...]
            guard let paren = rest.range(of: " (") else { continue }
            let dest = String(rest[rest.startIndex..<paren.lowerBound])
            let fstype = String(rest[paren.upperBound...].prefix { $0 != "," && $0 != ")" })
            guard let origin = originURL(source: source, fstype: fstype) else { continue }
            result[dest] = origin
        }
        return result
    }

    /// The address a mount came from, without credentials. Nil for local
    /// filesystems and for sources that carry no usable host.
    static func originURL(source: String, fstype: String) -> String? {
        let kind = fstype.lowercased()
        let network = ["smbfs", "nfs", "afpfs", "webdav"].contains { kind.hasPrefix($0) }
        guard network else { return nil }
        if source.hasPrefix("//") {
            // smb:// or afp://. Drop any user:password@ part: the settings
            // file never holds a password, and neither does this origin.
            let scheme = kind.hasPrefix("afp") ? "afp" : "smb"
            var rest = String(source.dropFirst(2))
            if let at = rest.firstIndex(of: "@"), !rest[..<at].contains("/") {
                rest = String(rest[rest.index(after: at)...])
            }
            guard !rest.isEmpty else { return nil }
            return scheme + "://" + rest
        }
        if kind.hasPrefix("nfs"), let colon = source.firstIndex(of: ":") {
            let host = String(source[..<colon])
            let path = String(source[source.index(after: colon)...])
            guard !host.isEmpty else { return nil }
            return "nfs://" + host + (path.hasPrefix("/") ? path : "/" + path)
        }
        return nil
    }
}