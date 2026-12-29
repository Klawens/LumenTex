import AppKit
import LumenTexCore

// Trust only this public certificate and hostname. No login or shared secret.
final class PresenceTransport: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let endpoint = URL(string: "https://hk.wwszxc.tax:33875/v1/online")!
    private let fingerprint = "87733ccce51f68905fa236febb176f5d87a0947e8cd49af6a8c77d95bb8634fd"

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.protocol == "https", space.host == Self.endpoint.host, space.port == Self.endpoint.port,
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
    private let session: URLSession
    private var token = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
    private var timer: Timer?
    private var task: URLSessionDataTask?
    private var counts: OnlineCounts?

    private var retry = PresenceSchedule()

    init(session: URLSession = PresenceTransport().makeSession()) {
        self.session = session
        super.init(frame: .zero)
        isBordered = false
        target = self
        action = #selector(showVersions)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        timer?.invalidate()
        session.invalidateAndCancel()
    }

    func start() {
        NSWorkspace.shared.notificationCenter.removeObserver(self, name: NSWorkspace.didWakeNotification, object: nil)
        guard sharingEnabled else { return }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke(_:)),
            name: NSWorkspace.didWakeNotification, object: nil)
        if timer == nil { pulse() }
    }

    @objc private func woke(_ note: Notification) {
        pulse()
    }

    private func scheduleNext(success: Bool) {
        let delay = retry.nextDelay(success: success)
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in self?.pulse() }
        timer?.tolerance = 0.5
    }

    @objc private func pulse() {
        guard task == nil, sharingEnabled, PresenceTransport.endpoint.scheme == "https" else { return }
        timer?.invalidate()
        timer = nil
        var req = URLRequest(url: PresenceTransport.endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(["version": Distribution.version, "session": token, "platform": "mac"])
        task = session.dataTask(with: req) { [weak self, token] data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode
            let result = status == 200 ? data.flatMap { try? OnlineCounts.parse($0) } : nil
            DispatchQueue.main.async {
                guard let self, self.token == token else { return }
                self.task = nil
                self.counts = result
                self.scheduleNext(success: result != nil)
                self.refresh()
            }
        }
        task?.resume()
    }

    func refresh() {
        let pending = retry.isRetrying ? L("Reconnecting…") : L("Connecting…")
        let message = counts.map { L("%@ online", String($0.total)) } ?? (sharingEnabled ? pending : L("Offline"))
        let text = NSMutableAttributedString(string: "●  ", attributes: [
            .foregroundColor: counts == nil ? NSColor.tertiaryLabelColor : NSColor.systemGreen,
            .font: NSFont.systemFont(ofSize: 10)])
        text.append(NSAttributedString(string: message, attributes: [
            .foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)]))
        attributedTitle = text
        invalidateIntrinsicContentSize()
        toolTip = L("Online by platform and version")
        setAccessibilityLabel(message)
    }

    @objc private func showVersions() {
        let menu = NSMenu()
        if let counts, counts.platforms != nil {
            menu.addItem(withTitle: counts.platformSummary, action: nil, keyEquivalent: "")
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: L("Online by version"), action: nil, keyEquivalent: "")
        if let counts {
            for key in counts.versions.keys.sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }) {
                menu.addItem(withTitle: "v\(key)     \(counts.versions[key]!)", action: nil, keyEquivalent: "")
            }
        } else if sharingEnabled {
            menu.addItem(withTitle: retry.isRetrying ? L("No connection") : L("Connecting…"), action: nil, keyEquivalent: "")
            if task == nil {
                menu.addItem(withTitle: L("Retry now"), action: #selector(pulse), keyEquivalent: "").target = self
            }
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Platform, version and random session · 90 s"), action: nil, keyEquivalent: "")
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
        retry = PresenceSchedule()
        refresh()
        start()
    }
}
