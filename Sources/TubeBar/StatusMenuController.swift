import AppKit

enum AppInfo {
    static let name = "TubeBar"
    static let version = "1.0.0"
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

    private let lastUpdatedTag = 101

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
        let stats = "\(compactCount(channel.subscriberCount)) subs · "
            + "\(compactCount(channel.videoCount)) videos · "
            + "\(compactCount(channel.viewCount)) views"
        item.attributedTitle = twoLine(truncate(channel.title, 44), stats)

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
        var stats = "\(compactCount(video.viewCount)) views · "
            + "\(compactCount(video.likeCount)) likes · "
            + "\(compactCount(video.commentCount)) comments · "
            + timeAgo(video.publishedAt)
        if video.isShort { stats = "Short · " + stats }
        item.attributedTitle = twoLine(truncate(video.title, 58), stats)
        return item
    }

    private func twoLine(_ top: String, _ bottom: String) -> NSAttributedString {
        let result = NSMutableAttributedString(string: top + "\n", attributes: [
            .font: NSFont.menuFont(ofSize: 13),
            .foregroundColor: NSColor.labelColor,
        ])
        result.append(NSAttributedString(string: bottom, attributes: [
            .font: NSFont.menuFont(ofSize: 11),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]))
        return result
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
                    Store.shared.channels = channels.map { byId[$0.id] ?? $0 }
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
