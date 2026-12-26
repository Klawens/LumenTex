import AppKit
import LumenTexCore

// Trust only this public certificate and hostname. No login or shared secret.
final class PresenceTransport: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let endpoint = URL(string: "https://hk.wwszxc.tax:33875/v1/online")!
    private let fingerprint = "87733ccce51f68905fa236febb176f5d87a0947e8cd49af6a8c77d95bb8634fd"

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.host == Self.endpoint.host, space.port == Self.endpoint.port,
              space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = space.serverTrust,
              let certificate = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first,
              Distribution.hash(SecCertificateCopyData(certificate) as Data) == fingerprint,
              SecTrustSetAnchorCertificates(trust, [certificate] as CFArray) == errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
              SecTrustEvaluateWithError(trust, nil) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 12
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }
}

final class PresenceButton: NSButton {
    private let preference = "disableOnlineCounts"
    private var sharingEnabled: Bool { !UserDefaults.standard.bool(forKey: preference) }
    private let session = PresenceTransport().makeSession()
    private var token = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
    private var timer: Timer?
    private var task: URLSessionDataTask?
    private var counts: OnlineCounts?

    init() {
        super.init(frame: .zero)
        isBordered = false
        target = self
        action = #selector(showVersions)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        timer?.invalidate()
        session.invalidateAndCancel()
    }

    func start() {
        guard sharingEnabled, timer == nil else { return }
        pulse()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.pulse() }
        timer?.tolerance = 2
    }

    private func pulse() {
        guard task == nil, sharingEnabled else { return }
        var req = URLRequest(url: PresenceTransport.endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(["version": Distribution.version, "session": token])
        task = session.dataTask(with: req) { [weak self, token] data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode
            let result = status == 200 ? data.flatMap { try? OnlineCounts.parse($0) } : nil
            DispatchQueue.main.async {
                guard let self, self.token == token else { return }
                self.task = nil
                self.counts = result
                self.refresh()
            }
        }
        task?.resume()
    }

    func refresh() {
        let message = counts.map { L("%@ online", String($0.total)) } ?? (sharingEnabled ? L("Online —") : L("Offline"))
        let text = NSMutableAttributedString(string: "●  ", attributes: [
            .foregroundColor: counts == nil ? NSColor.tertiaryLabelColor : NSColor.systemGreen,
            .font: NSFont.systemFont(ofSize: 10)])
        text.append(NSAttributedString(string: message, attributes: [
            .foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)]))
        attributedTitle = text
        invalidateIntrinsicContentSize()
        toolTip = L("Online by version")
        setAccessibilityLabel(message)
    }

    @objc private func showVersions() {
        let menu = NSMenu()
        menu.addItem(withTitle: L("Online by version"), action: nil, keyEquivalent: "")
        if let counts {
            for key in counts.versions.keys.sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }) {
                menu.addItem(withTitle: "v\(key)     \(counts.versions[key]!)", action: nil, keyEquivalent: "")
            }
        } else if sharingEnabled {
            menu.addItem(withTitle: L("No connection"), action: nil, keyEquivalent: "")
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Version and random session only · 90 s"), action: nil, keyEquivalent: "")
        let item = menu.addItem(withTitle: L("Share online status"), action: #selector(toggleSharing), keyEquivalent: "")
        item.target = self
        item.state = sharingEnabled ? .on : .off
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.maxY), in: self)
    }

    @objc private func toggleSharing() {
        UserDefaults.standard.set(sharingEnabled, forKey: preference)
        timer?.invalidate()
        timer = nil
        task?.cancel()
        task = nil
        token = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        counts = nil
        refresh()
        start()
    }
}
