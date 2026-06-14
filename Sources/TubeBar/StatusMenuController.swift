import AppKit

enum AppInfo {
    static let name = "TubeBar"
    static let version = "1.2.0"
    static let repoURL = "https://github.com/VladislavKorzh/TubeBar"
    static let apiKeyHelpURL = "https://console.cloud.google.com/apis/library/youtube.googleapis.com"
}

/// NSMenu subclass that remembers which channel it belongs to,
/// so videos can be lazy-loaded the first time the submenu opens.
final class ChannelMenu: NSMenu {
    let channelId: String

    init(channelId: String) {
        self.channelId = channelId
        super.init(title: "")
    }

    required init(coder: NSCoder) { fatalError("not supported") }
}

final class StatusMenuController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let menu = NSMenu()

    private var videoCache: [String: [Video]] = [:]
    private var nextPageTokens: [String: String] = [:]
    private var loading: Set<String> = []
    private var loadingMore: Set<String> = []
    private var loadErrors: [String: String] = [:]
    private var isRefreshing = false
    private var refreshTimer: Timer?

    private let lastUpdatedTag = 101
    private let autoRefreshInterval: TimeInterval = 3_600

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "play.rectangle.fill",
                                   accessibilityDescription: AppInfo.name)
        }
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        rebuildMainMenu()
        applyAutoRefreshSetting()
        refreshIfStale()
    }

    // MARK: - Menu building

    private func rebuildMainMenu() {
        menu.removeAllItems()
        let channels = Store.shared.channels

        if Store.shared.apiKey.isEmpty {
            let hint = NSMenuItem(title: "Set an API key to get started",
                                  action: #selector(setAPIKey), keyEquivalent: "")
            hint.target = self
            menu.addItem(hint)
            menu.addItem(.separator())
        }

        if channels.isEmpty {
            let empty = NSMenuItem(title: "No channels yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for channel in channels {
                menu.addItem(channelItem(for: channel))
            }
        }

        menu.addItem(.separator())

        let add = NSMenuItem(title: "Add Channel…", action: #selector(addChannel), keyEquivalent: "n")
        add.target = self
        menu.addItem(add)

        let refresh = NSMenuItem(title: isRefreshing ? "Refreshing…" : "Refresh Stats",
                                 action: #selector(refreshAll), keyEquivalent: "r")
        refresh.target = self
        refresh.isEnabled = !isRefreshing && !channels.isEmpty
        menu.addItem(refresh)

        let auto = NSMenuItem(title: "Auto-Refresh Hourly",
                              action: #selector(toggleAutoRefresh), keyEquivalent: "")
        auto.target = self
        auto.state = Store.shared.autoRefreshEnabled ? .on : .off
        menu.addItem(auto)

        let updated = NSMenuItem(title: lastUpdatedTitle(), action: nil, keyEquivalent: "")
        updated.isEnabled = false
        updated.tag = lastUpdatedTag
        menu.addItem(updated)

        menu.addItem(.separator())

        let apiKey = NSMenuItem(title: "Set API Key…", action: #selector(setAPIKey), keyEquivalent: "")
        apiKey.target = self
        menu.addItem(apiKey)

        let about = NSMenuItem(title: "About \(AppInfo.name)", action: #selector(openAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit \(AppInfo.name)", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    private func channelItem(for channel: Channel) -> NSMenuItem {
        let item = NSMenuItem(title: channel.title, action: nil, keyEquivalent: "")

        // Per-refresh deltas vs the snapshot from the previous refresh.
        let prev = previousSnapshot(for: channel.id)
        let bottom = NSMutableAttributedString()
        bottom.append(secondaryAttr("\(compactCount(channel.subscriberCount)) subs"))
        bottom.append(deltaSegment(prev.map { channel.subscriberCount - $0.subscriberCount }))
        bottom.append(secondaryAttr(" · \(compactCount(channel.videoCount)) videos"))
        bottom.append(deltaSegment(prev.map { channel.videoCount - $0.videoCount }))
        bottom.append(secondaryAttr(" · \(compactCount(channel.viewCount)) views"))
        bottom.append(deltaSegment(prev.map { channel.viewCount - $0.viewCount }))
        item.attributedTitle = twoLine(truncate(channel.title, 44), bottom)

        let submenu = ChannelMenu(channelId: channel.id)
        submenu.autoenablesItems = false
        submenu.delegate = self
        populate(submenu, for: channel)
        item.submenu = submenu
        return item
    }

    private func populate(_ submenu: ChannelMenu, for channel: Channel) {
        submenu.removeAllItems()

        let open = NSMenuItem(title: "Open Channel in Browser",
                              action: #selector(openLink(_:)), keyEquivalent: "")
        open.target = self
        open.representedObject = "https://www.youtube.com/channel/\(channel.id)"
        submenu.addItem(open)

        addGrowthSection(to: submenu, for: channel)

        let sortItem = NSMenuItem(title: "Sort Videos By", action: nil, keyEquivalent: "")
        let sortMenu = NSMenu()
        sortMenu.autoenablesItems = false
        for sort in VideoSort.allCases {
            let option = NSMenuItem(title: sort.rawValue, action: #selector(changeSort(_:)), keyEquivalent: "")
            option.target = self
            option.representedObject = sort.rawValue
            option.state = Store.shared.videoSort == sort ? .on : .off
            sortMenu.addItem(option)
        }
        sortItem.submenu = sortMenu
        submenu.addItem(sortItem)
        submenu.addItem(.separator())

        if let error = loadErrors[channel.id] {
            addDisabled("Couldn't load videos:", to: submenu)
            addDisabled(truncate(error, 70), to: submenu)
        } else if let videos = videoCache[channel.id] {
            if videos.isEmpty {
                addDisabled("No videos", to: submenu)
            } else {
                for video in sortedVideos(videos) {
                    submenu.addItem(videoItem(video))
                }
                if loadingMore.contains(channel.id) {
                    addDisabled("Loading…", to: submenu)
                } else if nextPageTokens[channel.id] != nil {
                    let more = NSMenuItem(title: "Load 20 More…",
                                          action: #selector(loadMore(_:)), keyEquivalent: "")
                    more.target = self
                    more.representedObject = channel.id
                    submenu.addItem(more)
                }
            }
        } else {
            addDisabled("Loading…", to: submenu)
        }

        submenu.addItem(.separator())
        let remove = NSMenuItem(title: "Remove Channel",
                                action: #selector(removeChannel(_:)), keyEquivalent: "")
        remove.target = self
        remove.representedObject = channel.id
        submenu.addItem(remove)
    }

    private func videoItem(_ video: Video) -> NSMenuItem {
        let item = NSMenuItem(title: video.title, action: #selector(openLink(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = "https://www.youtube.com/watch?v=\(video.id)"

        // Per-refresh deltas vs the same video's stats at the previous refresh.
        let prev = Store.shared.previousVideoStats[video.id]
        let bottom = NSMutableAttributedString()
        if video.isShort { bottom.append(secondaryAttr("Short · ")) }
        bottom.append(secondaryAttr("\(compactCount(video.viewCount)) views"))
        bottom.append(deltaSegment(prev.map { video.viewCount - $0.viewCount }))
        bottom.append(secondaryAttr(" · \(compactCount(video.likeCount)) likes"))
        bottom.append(deltaSegment(prev.map { video.likeCount - $0.likeCount }))
        bottom.append(secondaryAttr(" · \(compactCount(video.commentCount)) comments"))
        bottom.append(deltaSegment(prev.map { video.commentCount - $0.commentCount }))
        bottom.append(secondaryAttr(" · \(timeAgo(video.publishedAt))"))
        item.attributedTitle = twoLine(truncate(video.title, 58), bottom)
        return item
    }

    // MARK: - Attributed text & deltas

    private func twoLine(_ top: String, _ bottom: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(string: top + "\n", attributes: [
            .font: NSFont.menuFont(ofSize: 13),
            .foregroundColor: NSColor.labelColor,
        ])
        result.append(bottom)
        return result
    }

    private func secondaryAttr(_ s: String, size: CGFloat = 11) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [
            .font: NSFont.menuFont(ofSize: size),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
    }

    private func deltaColor(_ n: Int) -> NSColor {
        if n > 0 { return .systemGreen }
        if n < 0 { return .systemRed }
        return .secondaryLabelColor
    }

    /// A colored " (+3.4K)" segment, or empty when there's no baseline or no change.
    private func deltaSegment(_ delta: Int?, size: CGFloat = 11) -> NSAttributedString {
        guard let delta, delta != 0 else { return NSAttributedString(string: "") }
        return NSAttributedString(string: " (\(signedCompact(delta)))", attributes: [
            .font: NSFont.menuFont(ofSize: size),
            .foregroundColor: deltaColor(delta),
        ])
    }

    /// The snapshot taken at the previous refresh (the last one is the current refresh).
    private func previousSnapshot(for id: String) -> StatSnapshot? {
        let s = Store.shared.statHistory[id] ?? []
        return s.count >= 2 ? s[s.count - 2] : nil
    }

    /// The most recent snapshot at least `days` old, so a window always covers ≥N days.
    private func snapshot(for id: String, atLeastDaysAgo days: Int) -> StatSnapshot? {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        return (Store.shared.statHistory[id] ?? []).last { $0.date <= cutoff }
    }

    private func addGrowthSection(to submenu: NSMenu, for channel: Channel) {
        let windows = [("1d", 1), ("3d", 3), ("7d", 7)]
        let baselines = windows.map { snapshot(for: channel.id, atLeastDaysAgo: $0.1) }
        guard baselines.contains(where: { $0 != nil }) else {
            submenu.addItem(.separator())
            addDisabled("Growth data is still accumulating…", to: submenu)
            return
        }

        submenu.addItem(.separator())
        addDisabled("Growth", to: submenu)
        for (index, window) in windows.enumerated() {
            let item = NSMenuItem(title: window.0, action: nil, keyEquivalent: "")
            item.isEnabled = false
            if let base = baselines[index] {
                let line = NSMutableAttributedString()
                line.append(secondaryAttr("\(window.0)   ", size: 12))
                line.append(deltaSegmentValue(channel.subscriberCount - base.subscriberCount, size: 12))
                line.append(secondaryAttr(" subs · ", size: 12))
                line.append(deltaSegmentValue(channel.viewCount - base.viewCount, size: 12))
                line.append(secondaryAttr(" views", size: 12))
                item.attributedTitle = line
            } else {
                item.attributedTitle = secondaryAttr("\(window.0)   —", size: 12)
            }
            submenu.addItem(item)
        }
    }

    /// Like `deltaSegment` but always renders the value (used in the Growth rows,
    /// where "±0" is meaningful rather than noise).
    private func deltaSegmentValue(_ delta: Int, size: CGFloat) -> NSAttributedString {
        NSAttributedString(string: signedCompact(delta), attributes: [
            .font: NSFont.menuFont(ofSize: size),
            .foregroundColor: deltaColor(delta),
        ])
    }

    private func addDisabled(_ title: String, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    private func sortedVideos(_ videos: [Video]) -> [Video] {
        switch Store.shared.videoSort {
        case .date: return videos.sorted { $0.publishedAt > $1.publishedAt }
        case .views: return videos.sorted { $0.viewCount > $1.viewCount }
        case .likes: return videos.sorted { $0.likeCount > $1.likeCount }
        case .comments: return videos.sorted { $0.commentCount > $1.commentCount }
        }
    }

    private func lastUpdatedTitle() -> String {
        guard let date = Store.shared.lastRefresh else { return "Stats not refreshed yet" }
        return "Updated \(timeAgo(date))"
    }

    // MARK: - Lazy loading

    func menuWillOpen(_ menu: NSMenu) {
        if menu === self.menu {
            self.menu.item(withTag: lastUpdatedTag)?.title = lastUpdatedTitle()
            return
        }
        guard let channelMenu = menu as? ChannelMenu else { return }
        let id = channelMenu.channelId
        guard videoCache[id] == nil, loadErrors[id] == nil, !loading.contains(id) else { return }
        loadVideos(channelId: id)
    }

    private func loadVideos(channelId: String) {
        guard let channel = Store.shared.channels.first(where: { $0.id == channelId }) else { return }
        loading.insert(channelId)
        Task {
            do {
                let page = try await YouTubeAPI.shared.fetchVideos(
                    playlistId: channel.uploadsPlaylistId, pageToken: nil)
                await MainActor.run {
                    self.loading.remove(channelId)
                    self.videoCache[channelId] = page.videos
                    self.nextPageTokens[channelId] = page.nextPageToken
                    self.repopulateSubmenu(channelId: channelId)
                }
            } catch {
                await MainActor.run {
                    self.loading.remove(channelId)
                    self.loadErrors[channelId] = error.localizedDescription
                    self.repopulateSubmenu(channelId: channelId)
                }
            }
        }
    }

    private func repopulateSubmenu(channelId: String) {
        guard let channel = Store.shared.channels.first(where: { $0.id == channelId }) else { return }
        for item in menu.items {
            if let submenu = item.submenu as? ChannelMenu, submenu.channelId == channelId {
                populate(submenu, for: channel)
            }
        }
    }

    // MARK: - Actions

    @objc private func openLink(_ sender: NSMenuItem) {
        openURLString(sender.representedObject as? String)
    }

    private func openURLString(_ string: String?) {
        guard let string, let url = URL(string: string) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func changeSort(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let sort = VideoSort(rawValue: raw) else { return }
        Store.shared.videoSort = sort
        rebuildMainMenu()
    }

    @objc private func loadMore(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let token = nextPageTokens[id],
              let channel = Store.shared.channels.first(where: { $0.id == id }),
              !loadingMore.contains(id) else { return }
        loadingMore.insert(id)
        repopulateSubmenu(channelId: id)
        Task {
            do {
                let page = try await YouTubeAPI.shared.fetchVideos(
                    playlistId: channel.uploadsPlaylistId, pageToken: token)
                await MainActor.run {
                    self.loadingMore.remove(id)
                    self.videoCache[id, default: []] += page.videos
                    self.nextPageTokens[id] = page.nextPageToken
                    self.repopulateSubmenu(channelId: id)
                }
            } catch {
                await MainActor.run {
                    self.loadingMore.remove(id)
                    self.showError(error.localizedDescription)
                }
            }
        }
    }

    @objc private func addChannel() {
        NSApp.activate(ignoringOtherApps: true)
        if Store.shared.apiKey.isEmpty {
            setAPIKey()
            if Store.shared.apiKey.isEmpty { return }
        }

        let alert = NSAlert()
        alert.messageText = "Add YouTube Channel"
        alert.informativeText = "Paste a channel @handle, URL, or channel ID."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = "@mkbhd  ·  youtube.com/@mkbhd  ·  UC…"
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let input = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }

        Task {
            do {
                let channel = try await YouTubeAPI.shared.resolveChannel(input)
                await MainActor.run {
                    var channels = Store.shared.channels
                    if channels.contains(where: { $0.id == channel.id }) {
                        self.showError("“\(channel.title)” is already in your list.")
                        return
                    }
                    channels.append(channel)
                    Store.shared.channels = channels
                    self.rebuildMainMenu()
                }
            } catch {
                await MainActor.run { self.showError(error.localizedDescription) }
            }
        }
    }

    @objc private func refreshAll() {
        let channels = Store.shared.channels
        guard !isRefreshing, !channels.isEmpty else { return }
        isRefreshing = true
        rebuildMainMenu()
        Task {
            do {
                let updated = try await YouTubeAPI.shared.fetchChannels(ids: channels.map(\.id))
                await MainActor.run {
                    var byId: [String: Channel] = [:]
                    for channel in updated { byId[channel.id] = channel }
                    let merged = channels.map { byId[$0.id] ?? $0 }
                    Store.shared.channels = merged

                    // Capture stats before the cache is cleared, so deltas survive.
                    self.captureVideoStats()
                    self.recordSnapshots(for: merged)

                    Store.shared.lastRefresh = Date()
                    self.videoCache = [:]
                    self.nextPageTokens = [:]
                    self.loadErrors = [:]
                    self.isRefreshing = false
                    self.rebuildMainMenu()
                }
            } catch {
                await MainActor.run {
                    self.isRefreshing = false
                    self.rebuildMainMenu()
                    self.showError(error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Snapshots & auto-refresh

    /// Snapshot the currently cached videos into `previousVideoStats` (replaces it).
    private func captureVideoStats() {
        var stats: [String: VideoStat] = [:]
        for videos in videoCache.values {
            for v in videos {
                stats[v.id] = VideoStat(viewCount: v.viewCount,
                                        likeCount: v.likeCount,
                                        commentCount: v.commentCount)
            }
        }
        Store.shared.previousVideoStats = stats
    }

    /// Append a snapshot per channel, prune history, and drop untracked channels.
    private func recordSnapshots(for channels: [Channel]) {
        let now = Date()
        var history = Store.shared.statHistory
        for channel in channels {
            var snaps = history[channel.id] ?? []
            snaps.append(StatSnapshot(date: now,
                                      subscriberCount: channel.subscriberCount,
                                      viewCount: channel.viewCount,
                                      videoCount: channel.videoCount))
            history[channel.id] = pruneSnapshots(snaps, now: now)
        }
        let live = Set(channels.map(\.id))
        Store.shared.statHistory = history.filter { live.contains($0.key) }
    }

    /// Keep ~8 days of history, but always retain ≥2 (so per-refresh deltas survive
    /// long gaps) and cap the count to bound storage under frequent refreshes.
    private func pruneSnapshots(_ snaps: [StatSnapshot], now: Date) -> [StatSnapshot] {
        let cutoff = now.addingTimeInterval(-8 * 86_400)
        var kept = snaps.filter { $0.date >= cutoff }
        if kept.count < 2 { kept = Array(snaps.suffix(2)) }
        if kept.count > 400 { kept = Array(kept.suffix(400)) }
        return kept
    }

    private func applyAutoRefreshSetting() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        guard Store.shared.autoRefreshEnabled else { return }
        let timer = Timer(timeInterval: autoRefreshInterval, repeats: true) { [weak self] _ in
            self?.refreshAll()
        }
        RunLoop.main.add(timer, forMode: .default)
        refreshTimer = timer
    }

    /// On launch, catch up if auto-refresh is on and stats are missing or stale.
    private func refreshIfStale() {
        guard Store.shared.autoRefreshEnabled,
              !Store.shared.apiKey.isEmpty,
              !Store.shared.channels.isEmpty else { return }
        if let last = Store.shared.lastRefresh,
           Date().timeIntervalSince(last) < autoRefreshInterval { return }
        refreshAll()
    }

    @objc private func toggleAutoRefresh() {
        Store.shared.autoRefreshEnabled.toggle()
        applyAutoRefreshSetting()
        rebuildMainMenu()
    }

    @objc private func removeChannel(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        Store.shared.channels.removeAll { $0.id == id }
        videoCache[id] = nil
        nextPageTokens[id] = nil
        loadErrors[id] = nil
        rebuildMainMenu()
    }

    @objc private func setAPIKey() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "YouTube Data API Key"
        alert.informativeText = "The key is stored locally on this Mac and only ever sent to googleapis.com.\nClick “Get a Key…” to open the Google Cloud Console."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        field.stringValue = Store.shared.apiKey
        field.placeholderString = "AIza…"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Get a Key…")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            Store.shared.apiKey = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            rebuildMainMenu()
        case .alertSecondButtonReturn:
            openURLString(AppInfo.apiKeyHelpURL)
        default:
            break
        }
    }

    @objc private func openAbout() {
        openURLString(AppInfo.repoURL)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func showError(_ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = AppInfo.name
        alert.informativeText = message
        alert.runModal()
    }
}
