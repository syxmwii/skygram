import Foundation
import UIKit
import LocationResources
import UserNotifications
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import PresentationDataUtils
import ItemListUI
import PromptUI
import UndoUI
import OverlayStatusController
import SGItemListUI
import SGSimpleSettings
import SGStrings
import AyuSpotify

private enum AyuScreenSection: Int32 {
    case hero, favorites, update, communication, interface, mediaPages, protection, application
    case folders, localFolders, chats, statistics, history, transfer, readAll
    case sending, gestures, stickers, snippets, business
    case assistant, provider, aiStyle
    case appearance, layout, profile, animations
    case widgets, weather, widgetsList
    case island, activities
    case video, voice
    case music, musicServices
    case ghost, hide, behavior, content
    case security, safety
    case network, proxy, storage
    case client, backup, addons, simulation
    case support, diagnostics
    case power, powerRules
}

private enum AyuScreenPage: Equatable, CaseIterable {
    case main, chats, local, proxy, messages, ai, appearance, widgets, island, media, music, privacy, security, network, client, support, power

    var sections: [AyuScreenSection] {
        switch self {
        case .main:
            if AyuGramLegacySettingsLayout.isEnabled {
                return [.hero, .update] + AyuScreenPage.subpages.flatMap { $0.sections }
            }
            return [.hero, .update, .communication, .interface, .mediaPages, .protection, .application]
        case .chats:
            return [.folders, .chats, .statistics, .transfer, .readAll]
        case .local:
            return [.localFolders, .simulation]
        case .proxy:
            return [.proxy]
        case .messages:
            return [.sending, .gestures, .stickers, .snippets]
        case .ai:
            return [.assistant, .provider, .aiStyle]
        case .appearance:
            return [.appearance, .layout, .profile, .animations, .business]
        case .widgets:
            return [.widgets, .weather, .widgetsList]
        case .island:
            return [.island, .activities]
        case .media:
            return [.video, .voice]
        case .music:
            return [.music, .musicServices]
        case .privacy:
            return [.ghost, .history, .hide, .behavior, .content]
        case .security:
            return [.security, .safety]
        case .network:
            return [.network, .storage]
        case .client:
            return [.client, .backup, .addons]
        case .support:
            return [.support, .diagnostics]
        case .power:
            return [.power, .powerRules]
        }
    }

    var titleKey: String {
        switch self {
        case .main:
            return "NortGram"
        case .chats:
            return "NortGram.Menu.Chats"
        case .local:
            return "NortGram.Menu.Local"
        case .proxy:
            return "NortGram.Menu.Proxy"
        case .messages:
            return "NortGram.Menu.Messages"
        case .ai:
            return "Ayu.AISection"
        case .appearance:
            return "Skygram.Appearance.Title"
        case .widgets:
            return "NortGram.Menu.Widgets"
        case .island:
            return "Skygram.Island.Title"
        case .media:
            return "NortGram.Menu.Media"
        case .music:
            return "NortGram.Menu.Music"
        case .privacy:
            return "Ayu.Page.Privacy"
        case .security:
            return "Ayu.SecuritySection"
        case .network:
            return "NortGram.Menu.Network"
        case .client:
            return "NortGram.Menu.Client"
        case .support:
            return "NortGram.Menu.Support"
        case .power:
            return "Ayu.Power.Section"
        }
    }

    static let subpages = allCases.filter { $0 != .main }
}

private enum AyuScreenToggle: Equatable, Codable {
    case ghost, read, online, typing, recording, uploading, stories
    case offlineAfterSending, alwaysOnline, readOnSend, quickToggle
    case ignoreProtection, screenshots, ignoreIOSRestrictions, sensitiveContent, nsfwFilter, loudWarning
    case history, premium
    case scheduleInGhost, disableAds, botWarnings, disableLinkWarning, disableGreeting, retainMine, hideDeletedBots, dimDeleted, repeatMessage, confirmStickers, confirmGifs, confirmRead
    case anonymousStats, assistantBubble, assistantTab, assistantRow, assistantSearch, webSearch, automaticWebSearch, gigaRecognition, contextualTools, disableLiquidGlass, androidInterface, chatCopilot, styleLearning, telegramControl, aiChatCommand, aiSignature, replyReminder
    case musicTab, checkLinks, scriptGuard, sessionGuard, cap60, aiServerHelp, legacyLayout, profileV2, chatListV2, legacyPlayer, lyricsRomanization, appleMusic, musicLinkCards, musicIsland, thermalAdaptive, backgroundPause, heatGuard, powerAll, lowPowerAsHeat
    case yandexWeather
    case alreadyAnswered, holdReaction, stayOnReply, quickStickers, photoPreview
    case festiveIcons, autoProxy, savedWebSockets, proxyOffWiFi, proxyOffCellular, proxyOffVPN, proxyDNS
    case styledSurface(SkygramStyledSurface)
    case islandAlerts, islandActivities, islandPrivate
    case cancelSendButton
    case folderTabs, folderShortcut, quickLock, styleSchedule, snippetSuggestions
    case chatFeature(SkygramChatFeature), profileSwitch, transferSwitch
    case showSeconds, chatLockGrace, typingAnimation, streaks, shortcuts, customSwipes, uploadLikes, widgetMaster, currency, weather, widgetClock, widgetCalendar, widgetWind, widgetRain, widgetEvents, widgetContacts, widgetMusic, hideWidgets, lightCharts
}

private struct SkygramFavoriteSettings {
    private let storageKey: String
    private(set) var keys: [AyuScreenToggle] = []

    init(account: Int64) {
        storageKey = "skygram.favoriteSettings.v1." + String(account)
        for data in UserDefaults.standard.array(forKey: storageKey) as? [Data] ?? [] {
            if let key = try? JSONDecoder().decode(AyuScreenToggle.self, from: data), !keys.contains(key) {
                keys.append(key)
            }
        }
    }

    mutating func set(_ key: AyuScreenToggle, pinned: Bool) {
        keys.removeAll { $0 == key }
        if pinned { keys.insert(key, at: 0) }
        UserDefaults.standard.set(keys.compactMap { try? JSONEncoder().encode($0) }, forKey: storageKey)
    }

    func clear() {
        UserDefaults.standard.removeObject(forKey: storageKey)
    }
}

private enum AyuScreenLink: Equatable {
    case aiAdd, aiRemove, aiDeleteKey, aiTest, aiModels, aiConnections, assistantPlacement
    case skygramProfiles, wrappedReport, editSchedule, typingStyle, weatherCity
    case history, appearance, effects, channel, developer, importChat, silentSending, sessionLog, buildInfo, reportScam, searchEngine, assistant, aiProvider, aiKey, aiModel, donate, aiLanguage, aiPersona, aiStyle, mapProvider, assistantThreshold, aiChatPrefix, aiTypingSpeed, larpStars, larpTon, plugins, supporter, video, profileExtras, deepLinks, hiddenChats
    case additionalSettings, upstreamPro, information, camera, glass, interfaceSettings, visualStyle, messageStyle, tapSounds, snippets, refreshProxies
    case swipeUp, swipeDown, swipeHorizontal
    case localFolders
    case quickSwipes, nortAdmin, nortProfile, accountArchive
    case cacheCleanup
    case spamFilter
    case update, checkUpdates, exportSettings, importSettings, ghostExceptions, sendingSettings, panels, readAllMessages
    case islandPreview
    case page(AyuScreenPage)
    case expand(AyuScreenSection, isOpen: Bool)
    case profileDesigner
    case spotify
    case sensitiveContent
}

private enum AyuScreenTint: Equatable {
    case purple, indigo, blue, teal, green, orange, red, pink, gray

    var color: UIColor {
        switch self {
        case .purple: return AyuGramRowColor.purple
        case .indigo: return AyuGramRowColor.indigo
        case .blue: return AyuGramRowColor.blue
        case .teal: return AyuGramRowColor.teal
        case .green: return AyuGramRowColor.green
        case .orange: return AyuGramRowColor.orange
        case .red: return AyuGramRowColor.red
        case .pink: return AyuGramRowColor.pink
        case .gray: return AyuGramRowColor.gray
        }
    }
}

private final class AyuScreenArguments {
    let favorite: (AyuScreenToggle, String) -> Void
    let toggle: (AyuScreenToggle, Bool) -> Void
    let open: (AyuScreenLink) -> Void
    let rule: (AyuGramPowerRule, Bool) -> Void
    let configureRule: (AyuGramPowerRule) -> Void

    init(favorite: @escaping (AyuScreenToggle, String) -> Void, toggle: @escaping (AyuScreenToggle, Bool) -> Void, open: @escaping (AyuScreenLink) -> Void, rule: @escaping (AyuGramPowerRule, Bool) -> Void, configureRule: @escaping (AyuGramPowerRule) -> Void) {
        self.favorite = favorite
        self.toggle = toggle
        self.open = open
        self.rule = rule
        self.configureRule = configureRule
    }
}

private struct NortGramFavoriteChip: Equatable {
    let key: AyuScreenToggle
    let title: String
    let symbol: String?
    let selected: Bool
    let enabled: Bool
}

private enum AyuScreenEntry: ItemListNodeEntry {
    case hero(id: Int, title: String, chips: [NortGramFavoriteChip])
    case header(id: Int, section: AyuScreenSection, text: String)
    case toggle(id: Int, section: AyuScreenSection, key: AyuScreenToggle, symbol: String, tint: AyuScreenTint, title: String, subtitle: String?, value: Bool, enabled: Bool)
    case link(id: Int, section: AyuScreenSection, link: AyuScreenLink, symbol: String, tint: AyuScreenTint, title: String, label: String)
    case rule(id: Int, rule: AyuGramPowerRule, symbol: String, tint: AyuScreenTint, title: String, subtitle: String, value: Bool, enabled: Bool)
    case footer(id: Int, section: AyuScreenSection, text: String)

    var section: ItemListSectionId {
        switch self {
        case .hero:
            return AyuScreenSection.hero.rawValue
        case let .header(_, section, _), let .footer(_, section, _):
            return section.rawValue
        case let .toggle(_, section, _, _, _, _, _, _, _):
            return section.rawValue
        case let .link(_, section, _, _, _, _, _):
            return section.rawValue
        case .rule:
            return AyuScreenSection.powerRules.rawValue
        }
    }

    var stableId: Int {
        switch self {
        case let .hero(id, _, _), let .header(id, _, _), let .footer(id, _, _):
            return id
        case let .toggle(id, _, _, _, _, _, _, _, _):
            return id
        case let .link(id, _, _, _, _, _, _):
            return id
        case let .rule(id, _, _, _, _, _, _, _):
            return id
        }
    }

    static func <(lhs: AyuScreenEntry, rhs: AyuScreenEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuScreenArguments
        let visualStyle = SkygramVisualStyle.current
        let systemStyle = skygramSettingsListStyle
        let rowStyle: ItemListStyle = visualStyle == .nothing ? .plain : .blocks
        switch self {
        case let .hero(_, title, chips):
            let actions = chips.map { chip in
                NortGramChipAction(title: chip.title, symbol: chip.symbol, selected: chip.selected, enabled: chip.enabled, toggle: {
                    arguments.toggle(chip.key, !chip.selected)
                }, unpin: { arguments.favorite(chip.key, chip.title) })
            }
            return AyuGramSettingsHeroItem(data: presentationData, title: title, sectionId: self.section, chips: actions, admin: { arguments.open(.nortAdmin) })
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .toggle(_, _, key, symbol, tint, title, subtitle, value, enabled):
            let toggleIcon: UIImage
            if case .premium = key, let real = ayuGramFittedRowImage(PresentationResourcesSettings.premium) {
                toggleIcon = real
            } else {
                toggleIcon = ayuGramRowIcon(symbol, color: tint.color, dark: presentationData.theme.overallDarkAppearance)
            }
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: systemStyle, icon: toggleIcon, title: title, text: subtitle, value: value, enabled: enabled, maximumNumberOfLines: 0, sectionId: self.section, style: rowStyle, updated: { value in
                arguments.toggle(key, value)
            }, longTapAction: {
                arguments.favorite(key, title)
            })
        case let .link(_, _, link, symbol, tint, title, label):
            if case .expand = link {
                return ItemListDisclosureItem(presentationData: presentationData, systemStyle: systemStyle, icon: ayuGramRowIcon(symbol, color: tint.color, dark: presentationData.theme.overallDarkAppearance), title: title, label: label, sectionId: self.section, style: rowStyle, disclosureStyle: .none, action: {
                    arguments.open(link)
                })
            }
            if case .readAllMessages = link {
                return ItemListActionItem(presentationData: presentationData, systemStyle: systemStyle, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: rowStyle, action: {
                    arguments.open(link)
                })
            }
            let special: UIImage?
            switch link {
            case .channel:
                special = ayuGramRowImage("SkygramIcon")
            case .additionalSettings:
                special = PresentationResourcesSettings.swiftgram
            case .upstreamPro:
                special = PresentationResourcesSettings.swiftgramPro
            case .larpStars:
                special = ayuGramFittedRowImage(PresentationResourcesSettings.stars)
            case .larpTon:
                special = ayuGramFittedRowImage(PresentationResourcesSettings.ton)
            default:
                special = nil
            }
            let icon = special ?? ayuGramRowIcon(symbol, color: tint.color, dark: presentationData.theme.overallDarkAppearance)
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: systemStyle, icon: icon, title: title, titleFont: visualStyle == .material ? .bold : .regular, label: label, labelStyle: link == .assistantPlacement ? .detailText : .text, sectionId: self.section, style: rowStyle, action: {
                arguments.open(link)
            })
        case let .rule(_, rule, symbol, tint, title, subtitle, value, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: systemStyle, icon: ayuGramRowIcon(symbol, color: tint.color, dark: presentationData.theme.overallDarkAppearance), title: title, text: subtitle, value: value, enabled: enabled, maximumNumberOfLines: 0, sectionId: self.section, style: rowStyle, updated: { value in
                arguments.rule(rule, value)
            }, longTapAction: {
                arguments.configureRule(rule)
            })
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

// Keep the two stored flags and their existing favorite/automation keys. The menu
// and its search index expose a single choice for the chat list.
private enum AssistantListPlacement: CaseIterable {
    case hidden, button, row, both

    init(button: Bool, row: Bool) {
        switch (button, row) {
        case (false, false): self = .hidden
        case (true, false): self = .button
        case (false, true): self = .row
        case (true, true): self = .both
        }
    }

    var showsButton: Bool { self == .button || self == .both }
    var showsRow: Bool { self == .row || self == .both }

    func title(_ locale: String) -> String {
        switch self {
        case .hidden: return i18n("NortGram.AIPlacement.Hidden", locale)
        case .button: return i18n("NortGram.AIPlacement.Button", locale)
        case .row: return i18n("NortGram.AIPlacement.Row", locale)
        case .both: return i18n("NortGram.AIPlacement.Both", locale)
        }
    }
}

private func ayuMenuRows(_ rows: [AyuScreenEntry], locale: String) -> [AyuScreenEntry] {
    let showsRow = rows.contains { row in
        if case .toggle(_, _, .assistantRow, _, _, _, _, true, _) = row { return true }
        return false
    }
    return rows.compactMap { row in
        switch row {
        case let .toggle(id, section, .assistantBubble, _, _, _, _, button, _):
            let placement = AssistantListPlacement(button: button, row: showsRow)
            return .link(id: id, section: section, link: .assistantPlacement, symbol: "text.bubble.fill", tint: .blue, title: i18n("NortGram.AIPlacement", locale), label: placement.title(locale))
        case .toggle(_, _, .assistantRow, _, _, _, _, _, _):
            return nil
        default:
            return row
        }
    }
}

// Keep the full list for search, favorites, deep links and the classic layout.
private extension AyuScreenSection {
    var expandableGroup: AyuScreenSection? {
        switch self {
        case .weather, .widgetsList: return .weather
        case .provider, .aiStyle, .animations, .content: return self
        default: return nil
        }
    }
}

private func compactSettingsRows(_ rows: [AyuScreenEntry], expanded: [AyuScreenSection: Bool], searchID: Int?, russian: Bool) -> [AyuScreenEntry] {
    let target = searchID.flatMap { id in rows.first { $0.stableId == id } }
    let searchGroup = target.flatMap { AyuScreenSection(rawValue: $0.section)?.expandableGroup }
    return rows.compactMap { row -> AyuScreenEntry? in
        guard let section = AyuScreenSection(rawValue: row.section), let group = section.expandableGroup else { return row }
        let isOpen = expanded[group] ?? (group == searchGroup)
        if case let .header(id, _, text) = row, section == group {
            let title: String
            switch group {
            case .weather: title = russian ? "Настроить виджеты" : "Customize Widgets"
            default: title = text
            }
            return .link(id: id, section: section, link: .expand(group, isOpen: isOpen), symbol: isOpen ? "chevron.up" : "chevron.down", tint: .blue, title: title, label: isOpen ? (russian ? "Свернуть" : "Collapse") : (russian ? "Открыть" : "Expand"))
        }
        return isOpen ? row : nil
    }
}

private func ayuScreenEntries(account: Int64, page: AyuScreenPage, data: PresentationData, privacy: AyuGramPrivacySettings, extra: AyuGramExtraSettings, client: AyuGramClientSettings, hasAppearance: Bool, update: AyuGramUpdateInfo?) -> [AyuScreenEntry] {
    let all = ayuScreenAllEntries(account: account, data: data, privacy: privacy, extra: extra, client: client, hasAppearance: hasAppearance, update: update)
    let sections = Set(page.sections.map { $0.rawValue })
    var entries = ayuMenuRows(all.filter { sections.contains($0.section) }, locale: data.strings.baseLanguageCode)
    // The full legacy list still needs its section header. The dedicated page already has a title.
    if case .header(_, .assistant, _)? = entries.first {
        entries.removeFirst()
    }
    guard page == .main else { return entries }
    let ru = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    let favorites = SkygramFavoriteSettings(account: account)
    var chips: [NortGramFavoriteChip] = []
    var icons = Set<String>()
    for key in favorites.keys.prefix(48) {
        for entry in all {
            guard case let .toggle(_, _, candidate, symbol, _, title, _, value, enabled) = entry, candidate == key else { continue }
            let name: String
            switch key {
            case .chatFeature(.smartFolders): name = "folder.badge.gearshape"
            case .chatFeature(.wrapped): name = "chart.pie"
            case .chatFeature(.groupAccounts): name = "person.crop.circle.badge.plus"
            case .chatFeature(.unifiedChats): name = "person.2"
            case .chatFeature(.notes): name = "note.text"
            case .chatFeature(.miniAuthors): name = "person.crop.square"
            case .chatFeature(.pollPreview): name = "chart.bar"
            case .widgetClock: name = "clock"
            case .widgetCalendar: name = "calendar"
            case .widgetWind: name = "wind"
            case .widgetRain: name = "cloud.rain"
            case .widgetContacts: name = "person.2"
            case .widgetMusic: name = "music.note.list"
            case .musicTab: name = "music.note"
            case .weather: name = "cloud.sun"
            case .currency: name = "banknote"
            case .folderTabs: name = "rectangle.split.3x1"
            case .folderShortcut: name = "folder.badge.plus"
            default: name = symbol
            }
            let unique = icons.insert(name.replacingOccurrences(of: ".fill", with: "")).inserted
            chips.append(NortGramFavoriteChip(key: key, title: title, symbol: unique ? name : nil, selected: value, enabled: enabled))
            break
        }
    }
    if chips.isEmpty {
        entries.insert(.footer(id: 1, section: .favorites, text: ru ? "Удерживайте переключатель, чтобы закрепить его здесь." : "Hold a switch to pin it here."), at: 1)
    } else if let index = entries.firstIndex(where: { $0.stableId == 0 }) {
        entries[index] = .hero(id: 0, title: "NortGram", chips: chips)
    }
    return entries
}

private func ayuScreenTarget(for key: AyuScreenToggle, context: AccountContext) -> (page: AyuScreenPage, id: Int?) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let settings = AyuGramSettings.shared
    let all = ayuScreenAllEntries(account: context.account.id.int64, data: data, privacy: settings.storedSnapshot, extra: settings.extra, client: settings.client, hasAppearance: ayuGramHasAppearanceEntry, update: nil)
    let targetKey: AyuScreenToggle = key == .assistantRow ? .assistantBubble : key
    for entry in all {
        guard case let .toggle(id, section, candidate, _, _, _, _, _, _) = entry, candidate == targetKey else { continue }
        if AyuGramLegacySettingsLayout.isEnabled { return (.main, id) }
        if let page = AyuScreenPage.subpages.first(where: { $0.sections.contains(section) }) {
            return (page, id)
        }
    }
    return (.main, nil)
}

private func ayuScreenAllEntries(account: Int64, data: PresentationData, privacy: AyuGramPrivacySettings, extra: AyuGramExtraSettings, client: AyuGramClientSettings, hasAppearance: Bool, update: AyuGramUpdateInfo?) -> [AyuScreenEntry] {
    let locale = data.strings.baseLanguageCode
    func s(_ key: String) -> String {
        return i18n(key, locale)
    }
    let ghost = privacy.ghostMode
    let swipeRussian = locale.lowercased().hasPrefix("ru")
    var entries: [AyuScreenEntry] = []

    entries.append(.hero(id: 0, title: "NortGram", chips: []))
    if let update {
        entries.append(.link(id: 50, section: .update, link: .update, symbol: "arrow.down.circle.fill", tint: .green, title: s("Ayu.UpdateAvailable") + " · " + update.version, label: ""))
    }

    let festive = UserDefaults.standard.bool(forKey: "nortgram.festiveIcons")
    entries.append(.header(id: 60, section: .communication, text: swipeRussian ? "Общение" : "Conversations"))
    entries.append(.link(id: 61, section: .communication, link: .page(.chats), symbol: "folder.fill", tint: .blue, title: s(AyuScreenPage.chats.titleKey), label: ""))
    entries.append(.link(id: 62, section: .communication, link: .page(.messages), symbol: "bubble.left.and.bubble.right.fill", tint: .green, title: s(AyuScreenPage.messages.titleKey), label: ""))
    entries.append(.link(id: 63, section: .communication, link: .page(.ai), symbol: "sparkles", tint: .pink, title: s(AyuScreenPage.ai.titleKey), label: ""))

    entries.append(.header(id: 70, section: .interface, text: swipeRussian ? "Персонализация" : "Personalization"))
    entries.append(.link(id: 71, section: .interface, link: .page(.appearance), symbol: festive ? "snowflake" : "paintpalette.fill", tint: .purple, title: s(AyuScreenPage.appearance.titleKey), label: ""))
    entries.append(.link(id: 72, section: .interface, link: .page(.widgets), symbol: festive ? "gift.fill" : "square.grid.2x2.fill", tint: .teal, title: s(AyuScreenPage.widgets.titleKey), label: ""))
    entries.append(.link(id: 73, section: .interface, link: .page(.island), symbol: "capsule.fill", tint: .purple, title: s(AyuScreenPage.island.titleKey), label: ""))

    entries.append(.header(id: 80, section: .mediaPages, text: swipeRussian ? "Медиа" : "Media"))
    entries.append(.link(id: 81, section: .mediaPages, link: .page(.media), symbol: "camera.fill", tint: .gray, title: s(AyuScreenPage.media.titleKey), label: ""))
    entries.append(.link(id: 82, section: .mediaPages, link: .page(.music), symbol: festive ? "music.note.house.fill" : "music.note", tint: .pink, title: s(AyuScreenPage.music.titleKey), label: ""))

    entries.append(.header(id: 90, section: .protection, text: swipeRussian ? "Конфиденциальность и защита" : "Privacy and Security"))
    entries.append(.link(id: 91, section: .protection, link: .page(.privacy), symbol: "eye.slash.fill", tint: .purple, title: s(AyuScreenPage.privacy.titleKey), label: ""))
    entries.append(.link(id: 92, section: .protection, link: .page(.security), symbol: "lock.shield.fill", tint: .green, title: s(AyuScreenPage.security.titleKey), label: ""))

    entries.append(.header(id: 100, section: .application, text: swipeRussian ? "Приложение" : "App"))
    entries.append(.link(id: 101, section: .application, link: .page(.network), symbol: "network", tint: .teal, title: s(AyuScreenPage.network.titleKey), label: ""))
    entries.append(.link(id: 102, section: .application, link: .page(.client), symbol: "slider.horizontal.3", tint: .blue, title: s(AyuScreenPage.client.titleKey), label: ""))
    entries.append(.link(id: 103, section: .application, link: .page(.support), symbol: festive ? "star.circle.fill" : "questionmark.circle.fill", tint: .gray, title: s(AyuScreenPage.support.titleKey), label: ""))

    entries.append(.header(id: 110, section: .folders, text: swipeRussian ? "Список чатов и папки" : "Chat List and Folders"))
    entries.append(.toggle(id: 120, section: .folders, key: .chatFeature(.unifiedChats), symbol: "person.2.fill", tint: .blue, title: swipeRussian ? "Аккаунты вместе" : "All accounts", subtitle: swipeRussian ? "Общий список в меню вкладки «Чаты»." : "Combined list in the Chats tab menu.", value: SkygramChatFeature.unifiedChats.enabled, enabled: true))
    if !AyuGramLegacySettingsLayout.isEnabled {
        entries.append(.link(id: 125, section: .folders, link: .page(.local), symbol: "iphone", tint: .teal, title: s(AyuScreenPage.local.titleKey), label: ""))
    }
    entries.append(.toggle(id: 126, section: .folders, key: .chatFeature(.smartFolders), symbol: "folder.badge.gearshape", tint: .blue, title: swipeRussian ? "Умные папки" : "Smart folders", subtitle: swipeRussian ? "Удерживайте вкладку «Чаты», чтобы увидеть непрочитанные личные сообщения, упоминания и диалоги без вашего ответа." : "Hold Chats to see unread DMs, mentions and chats awaiting your reply.", value: SkygramChatFeature.smartFolders.enabled, enabled: true))

    entries.append(.header(id: 129, section: .localFolders, text: swipeRussian ? "Папки и закрепления" : "Folders and pins"))
    entries.append(.toggle(id: 130, section: .localFolders, key: .chatFeature(.localPins), symbol: "pin.fill", tint: .orange, title: swipeRussian ? "Локальные закрепления" : "Local pins", subtitle: swipeRussian ? "При отключении порядок сохранится на устройстве." : "Turning this off preserves your local order.", value: SkygramChatFeature.localPins.enabled, enabled: true))
    entries.append(.toggle(id: 140, section: .localFolders, key: .chatFeature(.localFolders), symbol: "folder.fill", tint: .teal, title: swipeRussian ? "Локальные папки" : "Local folders", subtitle: swipeRussian ? "Скрывает папки и их меню без удаления данных." : "Hide folders and their menus without deleting data.", value: SkygramChatFeature.localFolders.enabled, enabled: true))
    if SkygramChatFeature.localFolders.enabled {
        entries.append(.link(id: 150, section: .localFolders, link: .localFolders, symbol: "folder.fill", tint: .orange, title: swipeRussian ? "Управление папками" : "Manage folders", label: ""))
    }
    entries.append(.toggle(id: 160, section: .localFolders, key: .folderShortcut, symbol: "folder", tint: .blue, title: swipeRussian ? "Локальные папки над чатами" : "Local folders above chats", subtitle: nil, value: SkygramLocalFolders.showInChatList, enabled: SkygramChatFeature.localFolders.enabled))
    entries.append(.toggle(id: 170, section: .localFolders, key: .folderTabs, symbol: "rectangle.split.3x1", tint: .blue, title: swipeRussian ? "Локальные папки во вкладках" : "Local folder tabs", subtitle: swipeRussian ? "Папки с паролем открываются только через меню." : "Password-protected folders remain in the menu.", value: SkygramLocalFolders.showAsTabs, enabled: SkygramChatFeature.localFolders.enabled))
    entries.append(.header(id: 190, section: .chats, text: swipeRussian ? "Общение" : "Conversations"))
    entries.append(.toggle(id: 200, section: .chats, key: .chatFeature(.notes), symbol: "note.text", tint: .orange, title: swipeRussian ? "Личные заметки в профилях" : "Private profile notes", subtitle: nil, value: SkygramChatFeature.notes.enabled, enabled: true))
    entries.append(.toggle(id: 210, section: .chats, key: .replyReminder, symbol: "bell.badge.fill", tint: .orange, title: s("Skygram.ReplyReminder.Title"), subtitle: s("Skygram.ReplyReminder.Info"), value: UserDefaults.standard.bool(forKey: "skygram.replyReminder.enabled"), enabled: true))
    entries.append(.toggle(id: 220, section: .chats, key: .streaks, symbol: "flame.fill", tint: .orange, title: swipeRussian ? "Огоньки переписки" : "Message streaks", subtitle: swipeRussian ? "Считает последовательные дни в личных чатах на этом устройстве." : "Counts consecutive days in private chats on this device.", value: SkygramStreakSettings.enabled, enabled: true))
    entries.append(.toggle(id: 230, section: .chats, key: .chatFeature(.pollPreview), symbol: "chart.bar", tint: .blue, title: swipeRussian ? "Итоги опросов до голосования" : "Preview available poll results", subtitle: swipeRussian ? "Если Telegram уже передал результаты. Скрытые итоги не раскрываются." : "Only when Telegram supplies the counts. Hidden results stay hidden.", value: SkygramChatFeature.pollPreview.enabled, enabled: true))
    entries.append(.toggle(id: 231, section: .chats, key: .alreadyAnswered, symbol: "text.bubble", tint: .blue, title: swipeRussian ? "Подсказывать готовые ответы" : "Suggest previous answers", subtitle: nil, value: UserDefaults.standard.object(forKey: "nortgram.alreadyAnswered") as? Bool ?? true, enabled: true))
    entries.append(.toggle(id: 232, section: .chats, key: .holdReaction, symbol: "hand.tap", tint: .blue, title: swipeRussian ? "Удержание второго тапа для реакций" : "Hold second tap to react", subtitle: nil, value: UserDefaults.standard.object(forKey: "nortgram.holdReaction") as? Bool ?? true, enabled: true))
    entries.append(.toggle(id: 233, section: .chats, key: .stayOnReply, symbol: "arrow.uturn.left", tint: .blue, title: swipeRussian ? "Не прокручивать чат при отправке" : "Keep position when sending", subtitle: nil, value: UserDefaults.standard.object(forKey: "nortgram.stayOnReply") as? Bool ?? true, enabled: true))
    entries.append(.toggle(id: 234, section: .chats, key: .quickStickers, symbol: "face.smiling", tint: .blue, title: swipeRussian ? "Стикеры по удержанию" : "Hold for quick stickers", subtitle: nil, value: UserDefaults.standard.object(forKey: "nortgram.quickStickers") as? Bool ?? true, enabled: true))
    entries.append(.toggle(id: 235, section: .chats, key: .photoPreview, symbol: "photo", tint: .blue, title: swipeRussian ? "Предпросмотр быстрых фото" : "Preview quick photos", subtitle: nil, value: UserDefaults.standard.object(forKey: "nortgram.photoPreview") as? Bool ?? true, enabled: true))
    entries.append(.toggle(id: 240, section: .chats, key: .disableAds, symbol: "megaphone.fill", tint: .orange, title: s("Ayu.DisableAds"), subtitle: nil, value: extra.disableAds, enabled: true))
    entries.append(.toggle(id: 250, section: .chats, key: .disableGreeting, symbol: "hand.wave.fill", tint: .green, title: s("Ayu.DisableGreeting"), subtitle: nil, value: extra.disableGreetingSticker, enabled: true))

    entries.append(.header(id: 260, section: .statistics, text: swipeRussian ? "Статистика" : "Statistics"))
    entries.append(.toggle(id: 270, section: .statistics, key: .chatFeature(.wrapped), symbol: "chart.pie.fill", tint: .purple, title: swipeRussian ? "Считать итоги общения" : "Calculate chat highlights", subtitle: swipeRussian ? "Можно закрыть отчёт и вернуться к расчёту. Время работы в фоне ограничено iOS." : "Leave the report and return to your progress. iOS limits background time.", value: SkygramChatFeature.wrapped.enabled, enabled: true))
    if SkygramChatFeature.wrapped.enabled {
        entries.append(.link(id: 280, section: .statistics, link: .wrappedReport, symbol: "calendar", tint: .indigo, title: swipeRussian ? "Итоги общения" : "Chat highlights", label: ""))
    }

    entries.append(.header(id: 290, section: .history, text: s("Ayu.History")))
    entries.append(.toggle(id: 300, section: .history, key: .history, symbol: "clock.arrow.circlepath", tint: .teal, title: s("Ayu.History"), subtitle: nil, value: privacy.messageHistory, enabled: true))
    entries.append(.toggle(id: 305, section: .history, key: .retainMine, symbol: "trash.slash.fill", tint: .indigo, title: swipeRussian ? "Показывать сообщения, удалённые мной" : "Show messages I deleted", subtitle: swipeRussian ? "Сохранять на этом устройстве свои сообщения при удалении. Повторное удаление стирает копию." : "Keep a local copy of your own messages when deleting them. Delete again to remove the copy.", value: extra.retainMyDeletedMessages, enabled: true))
    entries.append(.toggle(id: 307, section: .history, key: .hideDeletedBots, symbol: "eye.slash.fill", tint: .gray, title: swipeRussian ? "Не показывать удалённые сообщения от ботов" : "Hide deleted messages from bots", subtitle: swipeRussian ? "Скрывает копии в чатах и истории удалений. Их можно вернуть, выключив настройку." : "Hides copies in chats and deletion history. Turn off to show them again.", value: extra.hideDeletedBotMessages, enabled: true))
    entries.append(.toggle(id: 310, section: .history, key: .dimDeleted, symbol: "circle.lefthalf.filled", tint: .red, title: s("Ayu.DimDeleted"), subtitle: nil, value: extra.dimDeletedMessages, enabled: true))
    entries.append(.link(id: 320, section: .history, link: .history, symbol: "trash.fill", tint: .red, title: s("Ayu.ViewDeleted"), label: ""))

    entries.append(.header(id: 330, section: .transfer, text: s("Ayu.ChatTransferSection")))
    entries.append(.link(id: 340, section: .transfer, link: .importChat, symbol: "square.and.arrow.down.fill", tint: .green, title: s("Ayu.ImportChat"), label: ""))
    entries.append(.footer(id: 350, section: .transfer, text: s("Ayu.ImportChatFooter")))

    entries.append(.link(id: 360, section: .readAll, link: .readAllMessages, symbol: "envelope.open.fill", tint: .red, title: s("Ayu.ReadAll.Title"), label: ""))
    entries.append(.footer(id: 370, section: .readAll, text: s("Ayu.ReadAll.Footer")))

    entries.append(.header(id: 380, section: .sending, text: swipeRussian ? "Отправка сообщений" : "Sending Messages"))
    entries.append(.toggle(id: 390, section: .sending, key: .cancelSendButton, symbol: "xmark.circle.fill", tint: .orange, title: swipeRussian ? "Кнопка отмены отправки" : "Cancel send button", subtitle: nil, value: UserDefaults.standard.object(forKey: "skygram.cancelSendingButton") as? Bool ?? false, enabled: true))
    entries.append(.toggle(id: 410, section: .sending, key: .chatFeature(.groupAccounts), symbol: "person.crop.circle.badge.plus", tint: .blue, title: swipeRussian ? "Выбор аккаунта в группах" : "Account picker in groups", subtitle: swipeRussian ? "Открывать группу с другого аккаунта через меню «…». Черновики хранятся отдельно." : "Open a group with another account from the … menu. Drafts stay separate.", value: SkygramChatFeature.groupAccounts.enabled, enabled: true))
    entries.append(.toggle(id: 420, section: .sending, key: .repeatMessage, symbol: "arrow.2.squarepath", tint: .indigo, title: s("Ayu.RepeatMessage"), subtitle: nil, value: extra.repeatMessage, enabled: true))
    entries.append(.link(id: 430, section: .sending, link: .sendingSettings, symbol: "paperplane.fill", tint: .blue, title: s("Ayu.Sending.Title"), label: ""))
    entries.append(.footer(id: 440, section: .sending, text: s("Ayu.Sending.LinkInfo")))

    entries.append(.header(id: 450, section: .gestures, text: swipeRussian ? "Свайпы по сообщениям" : "Message Swipes"))
    entries.append(.toggle(id: 460, section: .gestures, key: .customSwipes, symbol: "hand.draw.fill", tint: .blue, title: swipeRussian ? "Быстрые действия при свайпе" : "Quick swipe actions", subtitle: swipeRussian ? "Если выключить, останется только ответ." : "Turn off to keep only Reply.", value: SkygramSwipeSettings.enabled, enabled: true))
    entries.append(.link(id: 470, section: .gestures, link: .quickSwipes, symbol: "hand.draw.fill", tint: .indigo, title: swipeRussian ? "Настроить действия свайпа" : "Customize swipe actions", label: ""))

    entries.append(.header(id: 480, section: .stickers, text: swipeRussian ? "Стикеры и GIF" : "Stickers and GIFs"))
    entries.append(.toggle(id: 490, section: .stickers, key: .confirmStickers, symbol: "face.smiling.inverse", tint: .pink, title: s("Ayu.ConfirmStickers"), subtitle: nil, value: extra.confirmStickers, enabled: true))
    entries.append(.toggle(id: 500, section: .stickers, key: .confirmGifs, symbol: "play.rectangle.fill", tint: .purple, title: s("Ayu.ConfirmGifs"), subtitle: nil, value: extra.confirmGifs, enabled: true))
    entries.append(.toggle(id: 510, section: .stickers, key: .chatFeature(.unlimitedStickers), symbol: "star.fill", tint: .orange, title: swipeRussian ? "Избранные стикеры без лимита" : "Unlimited favorite stickers", subtitle: swipeRussian ? "Сверх лимита Telegram стикеры хранятся на этом устройстве." : "Favorites beyond Telegram’s limit stay on this device.", value: SkygramChatFeature.unlimitedStickers.enabled, enabled: true))

    entries.append(.header(id: 520, section: .snippets, text: swipeRussian ? "Быстрые ответы" : "Quick Replies"))
    entries.append(.toggle(id: 530, section: .snippets, key: .shortcuts, symbol: "text.badge.plus", tint: .blue, title: swipeRussian ? "Подставлять сниппеты и /quick" : "Expand snippets and /quick", subtitle: nil, value: SkygramSnippets.enabled, enabled: true))
    entries.append(.toggle(id: 540, section: .snippets, key: .snippetSuggestions, symbol: "text.bubble", tint: .blue, title: swipeRussian ? "Подсказки при вводе /" : "Suggest snippets after /", subtitle: swipeRussian ? "Нажмите на подсказку, чтобы вставить текст без отправки." : "Tap a suggestion to insert the text without sending.", value: SkygramSnippets.suggestionsEnabled, enabled: SkygramSnippets.enabled))
    entries.append(.link(id: 550, section: .snippets, link: .snippets, symbol: "text.badge.plus", tint: .blue, title: s("Skygram.Snippets.Title"), label: "\(SkygramSnippets.all.count)"))

    entries.append(.header(id: 560, section: .business, text: swipeRussian ? "Бизнес-боты" : "Business Bots"))
    entries.append(.toggle(id: 570, section: .business, key: .chatFeature(.businessPanel), symbol: "briefcase", tint: .blue, title: swipeRussian ? "Панель бизнес-бота" : "Business bot panel", subtitle: swipeRussian ? "Скрытие панели не меняет права бота. Откройте чат заново." : "Hiding the panel does not change bot permissions. Reopen the chat.", value: SkygramChatFeature.businessPanel.enabled, enabled: true))
    entries.append(.toggle(id: 580, section: .business, key: .chatFeature(.businessAttribution), symbol: "text.bubble", tint: .blue, title: swipeRussian ? "Подпись бизнес-бота" : "Business bot attribution", subtitle: swipeRussian ? "Показывать отметку у времени сообщения на этом устройстве." : "Show the bot label next to the message time on this device.", value: SkygramChatFeature.businessAttribution.enabled, enabled: true))

    let ai = AyuGramAssistantConfig.current
    entries.append(.header(id: 590, section: .assistant, text: s("Ayu.AISection")))
    entries.append(.link(id: 600, section: .assistant, link: .searchEngine, symbol: "magnifyingglass", tint: .blue, title: s("Ayu.SearchEngine"), label: AyuGramSearchEngine.current.title))
    entries.append(.link(id: 610, section: .assistant, link: .assistant, symbol: "sparkles", tint: .purple, title: s("Ayu.Assistant"), label: ""))
    entries.append(.toggle(id: 620, section: .assistant, key: .assistantBubble, symbol: "bubble.left.and.bubble.right.fill", tint: .pink, title: s("Ayu.AIBubble"), subtitle: nil, value: extra.assistantBubble, enabled: true))
    entries.append(.toggle(id: 621, section: .assistant, key: .assistantRow, symbol: "text.bubble.fill", tint: .blue, title: swipeRussian ? "NortGram AI в списке чатов" : "NortGram AI in chat list", subtitle: nil, value: NortGramAssistantPreferences.showRow, enabled: true))
    entries.append(.toggle(id: 622, section: .assistant, key: .assistantTab, symbol: "rectangle.bottomthird.inset.filled", tint: .purple, title: swipeRussian ? "Вкладка ИИ" : "AI tab", subtitle: nil, value: NortGramAssistantPreferences.showTab, enabled: true))
    entries.append(.toggle(id: 623, section: .assistant, key: .assistantSearch, symbol: "magnifyingglass", tint: .teal, title: swipeRussian ? "Спросить ИИ в поиске" : "Ask AI in search", subtitle: swipeRussian ? "Для короткого вопроса введите «ai » или «ии ». Нажатие откроет черновик." : "Start short questions with “ai ”. Tap to open a draft.", value: NortGramAssistantPreferences.showSearch, enabled: true))
    if NortGramAssistantPreferences.showSearch {
        entries.append(.link(id: 624, section: .assistant, link: .assistantThreshold, symbol: "textformat.size", tint: .blue, title: swipeRussian ? "Показывать ИИ от" : "Show AI starting at", label: String(NortGramAssistantPreferences.threshold) + (swipeRussian ? " симв." : " characters")))
    }
    entries.append(.toggle(id: 625, section: .assistant, key: .webSearch, symbol: "globe", tint: .blue, title: swipeRussian ? "Интернет в NortGram AI" : "Web search in NortGram AI", subtitle: swipeRussian ? "ИИ предложит поиск, если не уверен в ответе или нужны свежие данные. Можно также написать «Найди в интернете…»." : "Suggest a search for uncertain answers and current information. You can also ask to search the web.", value: NortGramAssistantPreferences.webSearch, enabled: true))
    if NortGramAssistantPreferences.webSearch {
        entries.append(.toggle(id: 626, section: .assistant, key: .automaticWebSearch, symbol: "magnifyingglass.circle.fill", tint: .teal, title: swipeRussian ? "Искать без подтверждения" : "Search automatically", subtitle: swipeRussian ? "FreeSerp получит текст текущего вопроса без истории и вложений. Для явного поиска по скрепке подтверждение останется." : "Send the current question to FreeSerp without history or attachments. Explicit searches still require confirmation.", value: NortGramAssistantPreferences.automaticWebSearch, enabled: true))
    }
    entries.append(.toggle(id: 627, section: .assistant, key: .gigaRecognition, symbol: "waveform", tint: .purple, title: swipeRussian ? "Распознавание через GigaChat" : "GigaChat recognition", subtitle: swipeRussian ? "Фото, аудио и записи микрофона отправляются в GigaChat 2 Pro или Max по вашему ключу. Возможна плата. Расшифровку можно проверить перед отправкой." : "Photos, audio files and microphone recordings go to GigaChat 2 Pro or Max using your key. Charges may apply. Review transcripts before sending.", value: NortGramAssistantPreferences.gigaRecognition, enabled: true))
    entries.append(.toggle(id: 630, section: .assistant, key: .chatCopilot, symbol: "cloud.fill", tint: .blue, title: s("Ayu.CopilotToggle"), subtitle: nil, value: extra.chatCopilot, enabled: true))
    entries.append(.toggle(id: 640, section: .assistant, key: .chatFeature(.assistantStar), symbol: "sparkles", tint: .purple, title: swipeRussian ? "Полярная звезда вместо призрака" : "North Star instead of ghost", subtitle: swipeRussian ? "Значок ИИ в чате и помощнике" : "AI icon in chats and the assistant", value: SkygramChatFeature.assistantStar.enabled, enabled: true))
    entries.append(.toggle(id: 645, section: .assistant, key: .telegramControl, symbol: "hand.raised.fill", tint: .blue, title: swipeRussian ? "Управление Telegram через ИИ" : "Telegram controls in AI", subtitle: swipeRussian ? "Изменения требуют подтверждения. Для примеров напишите «Команды Телеграм»." : "Changes require confirmation. Ask for “Telegram commands” for examples.", value: NortGramTelegramSession.enabled(account: account), enabled: true))
    if NortGramTelegramSession.enabled(account: account) {
        entries.append(.toggle(id: 646, section: .assistant, key: .contextualTools, symbol: "wand.and.stars", tint: .purple, title: swipeRussian ? "Понимать просьбы по контексту" : "Understand requests in context", subtitle: swipeRussian ? "ИИ распознаёт свободные формулировки. «Ему» и «там» относятся к последнему подтверждённому чату в течение 10 минут." : "AI understands free-form requests. “Them” and “there” refer to the last confirmed chat for 10 minutes.", value: NortGramAssistantPreferences.contextualTools(account: account), enabled: true))
    }
    entries.append(.toggle(id: 650, section: .assistant, key: .aiChatCommand, symbol: "terminal.fill", tint: .purple, title: s("Ayu.AIChatCommand"), subtitle: s("Ayu.AIChatCommandInfo"), value: AyuGramAIStreamSettings.chatCommandEnabled, enabled: true))
    entries.append(.link(id: 660, section: .assistant, link: .aiChatPrefix, symbol: "command", tint: .indigo, title: s("Ayu.AIChatPrefix"), label: AyuGramAIStreamSettings.chatCommandPrefix))

    entries.append(.header(id: 670, section: .provider, text: swipeRussian ? "Подключение ИИ" : "AI Connection"))
    entries.append(.link(id: 680, section: .provider, link: .aiProvider, symbol: "server.rack", tint: .teal, title: s("Ayu.AIProvider"), label: ai.provider.title))
    if ai.provider.id != "nortgram" {
        let accounts = NortGramAIConnections.all(providerID: ai.provider.id)
        entries.append(.link(id: 685, section: .provider, link: .aiConnections, symbol: "person.crop.circle.badge.checkmark", tint: .green, title: swipeRussian ? "Аккаунт провайдера" : "Provider account", label: ai.connection?.name ?? (accounts.isEmpty ? (swipeRussian ? "Не подключён" : "Not connected") : String(accounts.count))))
        entries.append(.link(id: 690, section: .provider, link: .aiKey, symbol: "key.fill", tint: .orange, title: s("Ayu.AIKey"), label: ai.key.isEmpty ? (ai.provider.needsKey ? s("Ayu.AIKeyNone") : (swipeRussian ? "Необязательно" : "Optional")) : "••••"))
        entries.append(.link(id: 700, section: .provider, link: .aiModel, symbol: "cpu", tint: .indigo, title: s("Ayu.AIModel"), label: ai.model.isEmpty ? (swipeRussian ? "Указать ID" : "Set ID") : ai.model))
    }
    if SkygramAIModel.catalogURL(for: ai.provider.endpoint) != nil {
        entries.append(.link(id: 710, section: .provider, link: .aiModels, symbol: "list.bullet", tint: .blue, title: swipeRussian ? "Доступные модели" : "Available models", label: ai.provider.id == "nortgram" ? ai.model : ""))
    }
    entries.append(.link(id: 720, section: .provider, link: .aiTest, symbol: "checkmark.circle", tint: .green, title: swipeRussian ? "Проверить подключение" : "Test connection", label: ""))
    entries.append(.link(id: 730, section: .provider, link: .aiAdd, symbol: "plus.circle", tint: .blue, title: swipeRussian ? "Добавить провайдера ИИ" : "Add AI provider", label: ""))
    if !ai.key.isEmpty {
        entries.append(.link(id: 740, section: .provider, link: .aiDeleteKey, symbol: "key", tint: .red, title: swipeRussian ? "Удалить API-ключ" : "Delete API key", label: ""))
    }
    if ai.provider.isCustom {
        entries.append(.link(id: 750, section: .provider, link: .aiRemove, symbol: "trash", tint: .red, title: swipeRussian ? "Удалить провайдера" : "Remove provider", label: ""))
    }
    entries.append(.footer(id: 760, section: .provider, text: ai.provider.id == "nortgram" ? (swipeRussian ? "Сервер NortGram передаёт текст и контекст диалога выбранной модели. API-ключ не нужен. Ответы могут содержать ошибки." : "NortGram sends your text and chat context to the selected model. No API key is required. Answers may contain mistakes.") : s("Ayu.AIFooter")))

    entries.append(.header(id: 770, section: .aiStyle, text: swipeRussian ? "Ответы ассистента" : "Assistant Replies"))
    entries.append(.link(id: 780, section: .aiStyle, link: .aiLanguage, symbol: "globe", tint: .green, title: s("Ayu.AILanguage"), label: AyuGramAssistantPreferences.language.isEmpty ? s("Ayu.AILanguageAuto") : AyuGramAssistantPreferences.language))
    entries.append(.link(id: 790, section: .aiStyle, link: .aiPersona, symbol: "person.fill", tint: .purple, title: s("Ayu.AIPersona"), label: AyuGramAssistantPreferences.persona.isEmpty ? "" : "✓"))
    entries.append(.toggle(id: 800, section: .aiStyle, key: .styleLearning, symbol: "text.bubble.fill", tint: .orange, title: s("Ayu.AIStyleLearn"), subtitle: s("Ayu.AIStyleLearnInfo"), value: AyuGramStyleLearning.enabled, enabled: true))
    entries.append(.link(id: 810, section: .aiStyle, link: .aiStyle, symbol: "signature", tint: .pink, title: s("Ayu.AIStyle"), label: AyuGramStyleLearning.notes.isEmpty ? "\(AyuGramStyleLearning.samples.count)" : "✓"))
    entries.append(.toggle(id: 820, section: .aiStyle, key: .aiSignature, symbol: "sparkles", tint: .teal, title: s("Ayu.AISignature"), subtitle: "✨ NortGram AI", value: AyuGramAIStreamSettings.signatureEnabled, enabled: true))
    let speedKeys = ["Ayu.AITypingSpeedFast", "Ayu.AITypingSpeedNormal", "Ayu.AITypingSpeedSlow"]
    let speedLabel = s(speedKeys[Int(AyuGramAIStreamSettings.typingSpeed)])
    entries.append(.link(id: 830, section: .aiStyle, link: .aiTypingSpeed, symbol: "gauge.medium", tint: .blue, title: s("Ayu.AITypingSpeed"), label: speedLabel))

    entries.append(.header(id: 840, section: .appearance, text: s("Skygram.Appearance.Title")))
    entries.append(.link(id: 850, section: .appearance, link: .visualStyle, symbol: "paintpalette.fill", tint: .purple, title: swipeRussian ? "Стиль интерфейса" : "Interface style", label: DesignStyle.current == .classic ? "Telegram" : DesignStyle.current.title))
    let messageStyle: String
    if data.chatBubbleCorners.bubbleMode {
        messageStyle = swipeRussian ? "Пузыри" : "Bubbles"
    } else if data.chatBubbleCorners.bubblelessOutline {
        messageStyle = swipeRussian ? "Без пузырей с обводкой" : "Plain with outline"
    } else {
        messageStyle = swipeRussian ? "Без пузырей" : "Plain"
    }
    entries.append(.link(id: 855, section: .appearance, link: .messageStyle, symbol: "text.alignleft", tint: .blue, title: swipeRussian ? "Стиль сообщений" : "Message Style", label: messageStyle))
    let schedule = SkygramSchedule.current
    entries.append(.toggle(id: 860, section: .appearance, key: .styleSchedule, symbol: "sunrise.fill", tint: .orange, title: swipeRussian ? "Стиль по расписанию" : "Scheduled style", subtitle: nil, value: schedule.enabled, enabled: true))
    entries.append(.link(id: 870, section: .appearance, link: .editSchedule, symbol: "clock.fill", tint: .indigo, title: swipeRussian ? "Дневной и ночной стиль" : "Day and night styles", label: String(format: "%02d:00 / %02d:00", schedule.dayHour, schedule.nightHour)))
    if hasAppearance {
        entries.append(.link(id: 880, section: .appearance, link: .appearance, symbol: "paintbrush.fill", tint: .pink, title: swipeRussian ? "Фон, шрифты и эффекты" : "Backgrounds, fonts and effects", label: ""))
    }
    entries.append(.link(id: 890, section: .appearance, link: .glass, symbol: "sparkles", tint: .teal, title: s("Skygram.Glass.Title"), label: ""))
    entries.append(.toggle(id: 1020, section: .appearance, key: .lightCharts, symbol: "leaf.fill", tint: .teal, title: swipeRussian ? "Лёгкие графики" : "Lightweight charts", subtitle: swipeRussian ? "Погода, итоги и серии без размытия и анимаций. В режиме энергосбережения включается автоматически." : "Weather, highlights and streaks without blur or animations. Automatic in Low Power Mode.", value: SkygramChartSettings.light, enabled: true))

    entries.append(.header(id: 1040, section: .layout, text: swipeRussian ? "Панели и сообщения" : "Panels and Messages"))
    entries.append(.link(id: 1050, section: .layout, link: .panels, symbol: "dock.rectangle", tint: .indigo, title: s("Ayu.Panels.Title"), label: ""))
    entries.append(.link(id: 1060, section: .layout, link: .interfaceSettings, symbol: "rectangle.3.group.fill", tint: .purple, title: locale.lowercased().hasPrefix("ru") ? "Интерфейс и список чатов" : "Interface and chat list", label: ""))
    entries.append(.toggle(id: 1070, section: .layout, key: .chatListV2, symbol: "bubble.left.and.text.bubble.right.fill", tint: .indigo, title: s("Ayu.ChatListV2"), subtitle: s("Ayu.ChatListV2Info") + (extra.chatListV2 != AyuGramSettings.chatListV2AtLaunch ? "\n" + s("Ayu.RestartPending") : ""), value: extra.chatListV2, enabled: true))
    entries.append(.toggle(id: 1090, section: .layout, key: .chatFeature(.miniAuthors), symbol: "person.circle", tint: .blue, title: swipeRussian ? "Мини-аватарки рядом с именем" : "Mini avatars beside sender names", subtitle: nil, value: SkygramChatFeature.miniAuthors.enabled, enabled: true))
    entries.append(.toggle(id: 1100, section: .layout, key: .showSeconds, symbol: "clock.fill", tint: .teal, title: swipeRussian ? "Точное время сообщений с секундами" : "Seconds in message time", subtitle: nil, value: SkygramMessageTime.showSeconds, enabled: true))
    entries.append(.link(id: 1105, section: .layout, link: .mapProvider, symbol: "map.fill", tint: .green, title: swipeRussian ? "Карты" : "Maps", label: nortGramMapTitle(.current, ru: swipeRussian)))
    entries.append(.link(id: 1110, section: .layout, link: .information, symbol: "info.circle.fill", tint: .blue, title: swipeRussian ? "Сведения в профиле и сообщениях" : "Profile and message details", label: ""))

    entries.append(.header(id: 1120, section: .profile, text: swipeRussian ? "Профиль" : "Profile"))
    entries.append(.toggle(id: 1130, section: .profile, key: .profileV2, symbol: "person.crop.rectangle.fill", tint: .blue, title: s("Ayu.ProfileV2"), subtitle: s("Ayu.ProfileV2Info"), value: extra.profileV2, enabled: true))
    entries.append(.link(id: 1140, section: .profile, link: .profileExtras, symbol: "person.crop.circle.badge.plus", tint: .blue, title: s("Ayu.ProfileExtras.Title"), label: ""))
    entries.append(.link(id: 1150, section: .profile, link: .profileDesigner, symbol: "square.on.square.dashed", tint: .purple, title: s("Ayu.Designer.Title"), label: ""))

    entries.append(.header(id: 1160, section: .animations, text: swipeRussian ? "Анимации и звуки" : "Animations and Sounds"))
    entries.append(.link(id: 1170, section: .animations, link: .effects, symbol: "sparkles", tint: .purple, title: s("Ayu.Effects.Title"), label: ""))
    entries.append(.toggle(id: 1180, section: .animations, key: .chatFeature(.chatSnow), symbol: "snowflake", tint: .blue, title: swipeRussian ? "Снег в чатах" : "Snow in chats", subtitle: swipeRussian ? "Приостанавливается при энергосбережении, перегреве или уменьшении движения." : "Pauses in Low Power Mode, when the device gets hot or when Reduce Motion is on.", value: SkygramChatFeature.chatSnow.enabled, enabled: true))
    entries.append(.toggle(id: 1185, section: .animations, key: .festiveIcons, symbol: "gift.fill", tint: .pink, title: swipeRussian ? "Праздничные значки меню" : "Festive menu icons", subtitle: nil, value: UserDefaults.standard.bool(forKey: "nortgram.festiveIcons"), enabled: true))
    entries.append(.toggle(id: 1190, section: .animations, key: .typingAnimation, symbol: "text.cursor", tint: .purple, title: swipeRussian ? "Плавное появление букв" : "Animate typed characters", subtitle: swipeRussian ? "Локальная анимация обычного ввода." : "Local animation for regular text input.", value: SkygramTypingAnimation.enabled, enabled: true))
    if SkygramTypingAnimation.enabled {
        entries.append(.link(id: 1200, section: .animations, link: .typingStyle, symbol: "textformat", tint: .purple, title: swipeRussian ? "Стиль печати" : "Typing style", label: SkygramTypingAnimation.style.title(swipeRussian)))
    }
    let tapSoundKeys = ["Skygram.TapSounds.Off", "Skygram.TapSounds.Soft", "Skygram.TapSounds.Glass", "Skygram.TapSounds.Pop", "Skygram.TapSounds.Custom"]
    entries.append(.link(id: 1210, section: .animations, link: .tapSounds, symbol: "speaker.wave.2.fill", tint: .blue, title: s("Skygram.TapSounds.Title"), label: s(tapSoundKeys[SkygramTapSound.preset])))

    entries.append(.header(id: 1220, section: .widgets, text: swipeRussian ? "Виджеты в поиске" : "Search Widgets"))
    entries.append(.toggle(id: 1230, section: .widgets, key: .widgetMaster, symbol: "square.grid.2x2.fill", tint: .blue, title: swipeRussian ? "Виджеты у строки поиска" : "Search widgets", subtitle: nil, value: SkygramWidgetsSettings.enabled, enabled: true))
    entries.append(.toggle(id: 1240, section: .widgets, key: .hideWidgets, symbol: "magnifyingglass", tint: .blue, title: swipeRussian ? "Скрывать при вводе запроса" : "Hide while searching", subtitle: nil, value: SkygramWidgetsSettings.hideInSearch, enabled: SkygramWidgetsSettings.enabled))

    entries.append(.header(id: 1250, section: .weather, text: swipeRussian ? "Погода" : "Weather"))
    entries.append(.toggle(id: 1260, section: .weather, key: .weather, symbol: "cloud.sun.fill", tint: .blue, title: swipeRussian ? "Погода" : "Weather", subtitle: nil, value: SkygramWidgetsSettings.weather, enabled: SkygramWidgetsSettings.enabled))
    entries.append(.toggle(id: 1265, section: .weather, key: .yandexWeather, symbol: "sun.max.fill", tint: .orange, title: swipeRussian ? "Яндекс Погода" : "Yandex Weather", subtitle: swipeRussian ? "Координаты города передаются через V.Music в Яндекс. Резервный прогноз — Open-Meteo." : "City coordinates are sent to Yandex through V.Music. Backup forecast by Open-Meteo.", value: UserDefaults.standard.bool(forKey: "nortgram.yandex.weather"), enabled: true))
    entries.append(.link(id: 1270, section: .weather, link: .weatherCity, symbol: "location.fill", tint: .blue, title: swipeRussian ? "Город для прогноза" : "Forecast city", label: SkygramWidgetsSettings.city.name))
    entries.append(.toggle(id: 1280, section: .weather, key: .widgetWind, symbol: "wind", tint: .teal, title: swipeRussian ? "Ветер" : "Wind", subtitle: nil, value: SkygramWidgetsSettings.wind, enabled: SkygramWidgetsSettings.enabled))
    entries.append(.toggle(id: 1290, section: .weather, key: .widgetRain, symbol: "cloud.rain.fill", tint: .teal, title: swipeRussian ? "Вероятность осадков" : "Chance of precipitation", subtitle: nil, value: SkygramWidgetsSettings.rain, enabled: SkygramWidgetsSettings.enabled))

    entries.append(.header(id: 1300, section: .widgetsList, text: swipeRussian ? "Другие виджеты" : "Other Widgets"))
    entries.append(.toggle(id: 1310, section: .widgetsList, key: .widgetClock, symbol: "clock.fill", tint: .teal, title: swipeRussian ? "Местное время" : "Local time", subtitle: nil, value: SkygramWidgetsSettings.clock, enabled: SkygramWidgetsSettings.enabled))
    entries.append(.toggle(id: 1320, section: .widgetsList, key: .widgetCalendar, symbol: "calendar", tint: .teal, title: swipeRussian ? "Дата" : "Date", subtitle: nil, value: SkygramWidgetsSettings.calendar, enabled: SkygramWidgetsSettings.enabled))
    entries.append(.toggle(id: 1330, section: .widgetsList, key: .widgetEvents, symbol: "calendar.badge.plus", tint: .blue, title: swipeRussian ? "События на неделю" : "Week planner", subtitle: swipeRussian ? "Локальные записи. Удерживайте виджет для смены размера, перетащите для сортировки." : "Local events. Hold a widget to resize or drag to reorder.", value: SkygramWidgetsSettings.events, enabled: SkygramWidgetsSettings.enabled))
    entries.append(.toggle(id: 1340, section: .widgetsList, key: .widgetContacts, symbol: "person.2.fill", tint: .teal, title: swipeRussian ? "Быстрые контакты" : "Quick contacts", subtitle: swipeRussian ? "Из локальных закреплений" : "From local pins", value: SkygramWidgetsSettings.contacts, enabled: SkygramWidgetsSettings.enabled))
    entries.append(.toggle(id: 1350, section: .widgetsList, key: .widgetMusic, symbol: "music.note", tint: .blue, title: swipeRussian ? "Сейчас играет" : "Now playing", subtitle: "V.Music", value: SkygramWidgetsSettings.music, enabled: SkygramWidgetsSettings.enabled))
    entries.append(.toggle(id: 1360, section: .widgetsList, key: .currency, symbol: "banknote.fill", tint: .blue, title: swipeRussian ? "Курсы ЦБ" : "Currency rates", subtitle: nil, value: SkygramWidgetsSettings.currency, enabled: SkygramWidgetsSettings.enabled))

    entries.append(.header(id: 1370, section: .island, text: swipeRussian ? "Уведомления" : "Notifications"))
    entries.append(.toggle(id: 1380, section: .island, key: .islandAlerts, symbol: "bell.fill", tint: .blue, title: swipeRussian ? "Уведомления из острова" : "Dynamic Island notifications", subtitle: swipeRussian ? "Баннеры внутри NortGram. Системные уведомления iOS останутся прежними." : "Banners inside NortGram. System notifications stay unchanged.", value: SkygramDetail.islandAlerts.enabled, enabled: true))
    entries.append(.link(id: 1390, section: .island, link: .islandPreview, symbol: "play.circle.fill", tint: .blue, title: swipeRussian ? "Показать пример уведомления" : "Preview notification", label: ""))

    entries.append(.header(id: 1400, section: .activities, text: swipeRussian ? "Активные действия" : "Activities"))
    entries.append(.toggle(id: 1410, section: .activities, key: .islandActivities, symbol: "waveform", tint: .purple, title: swipeRussian ? "Остров активности" : "Activity island", subtitle: swipeRussian ? "Музыка, загрузки, запись голоса и таймер сна. Коснитесь для раскрытия, смахните вверх, чтобы скрыть." : "Music, downloads, voice recording and sleep timer. Tap to expand or swipe up to hide.", value: SkygramDetail.islandActivities.enabled, enabled: true))
    entries.append(.toggle(id: 1420, section: .activities, key: .islandPrivate, symbol: "eye.slash.fill", tint: .gray, title: swipeRussian ? "Скрывать название трека" : "Hide track title", subtitle: swipeRussian ? "В острове и виджете музыки" : "In the island and music widget", value: SkygramDetail.islandPrivate.enabled, enabled: true))
    entries.append(.footer(id: 1430, section: .activities, text: swipeRussian ? "Остров работает внутри приложения, в том числе на iPhone без Dynamic Island." : "Works inside the app, including on iPhones without Dynamic Island."))

    entries.append(.header(id: 1440, section: .video, text: swipeRussian ? "Камера и видеосообщения" : "Camera and Video Messages"))
    entries.append(.link(id: 1450, section: .video, link: .camera, symbol: "camera.fill", tint: .gray, title: swipeRussian ? "Камера и качество видео" : "Camera and video quality", label: ""))
    entries.append(.toggle(id: 1460, section: .video, key: .chatFeature(.roundSlider), symbol: "plus.magnifyingglass", tint: .blue, title: swipeRussian ? "Зум в видеосообщениях" : "Video message zoom slider", subtitle: nil, value: SkygramChatFeature.roundSlider.enabled, enabled: true))
    entries.append(.toggle(id: 1470, section: .video, key: .chatFeature(.roundFlip), symbol: "camera.rotate", tint: .blue, title: swipeRussian ? "Поворот при смене камеры" : "Flip camera animation", subtitle: nil, value: SkygramChatFeature.roundFlip.enabled, enabled: true))

    entries.append(.header(id: 1480, section: .voice, text: swipeRussian ? "Голосовые и расшифровка" : "Voice Messages and Transcription"))
    entries.append(.toggle(id: 1490, section: .voice, key: .chatFeature(.voiceSequence), symbol: "play.circle", tint: .blue, title: swipeRussian ? "Следующее голосовое автоматически" : "Autoplay next voice message", subtitle: swipeRussian ? "Включая видеосообщения" : "Includes video messages", value: SkygramChatFeature.voiceSequence.enabled, enabled: true))
    entries.append(.toggle(id: 1500, section: .voice, key: .chatFeature(.timedSpeech), symbol: "waveform", tint: .blue, title: swipeRussian ? "Расшифровка по фразам" : "Transcript by phrase", subtitle: swipeRussian ? "Нажмите на фразу для перехода к примерному времени." : "Tap a phrase to seek to its estimated time.", value: SkygramChatFeature.timedSpeech.enabled, enabled: true))

    entries.append(.header(id: 1510, section: .music, text: swipeRussian ? "Плеер" : "Player"))
    entries.append(.toggle(id: 1515, section: .music, key: .musicTab, symbol: "music.note", tint: .pink, title: swipeRussian ? "Вкладка «Музыка»" : "Music tab", subtitle: nil, value: SkygramMusicPreferences.showTab, enabled: true))
    entries.append(.toggle(id: 1520, section: .music, key: .legacyPlayer, symbol: "music.note", tint: .pink, title: s("Ayu.LegacyPlayer"), subtitle: s("Ayu.LegacyPlayerInfo"), value: extra.legacyPlayer, enabled: true))
    entries.append(.toggle(id: 1530, section: .music, key: .lyricsRomanization, symbol: "character.textbox", tint: .purple, title: s("Ayu.LyricsRomanization"), subtitle: s("Ayu.LyricsRomanizationInfo"), value: extra.lyricsRomanization, enabled: true))
    entries.append(.toggle(id: 1540, section: .music, key: .musicLinkCards, symbol: "music.note.list", tint: .pink, title: s("Ayu.MusicLinkCards"), subtitle: s("Ayu.MusicLinkCardsInfo"), value: extra.musicLinkCards, enabled: true))
    entries.append(.toggle(id: 1550, section: .music, key: .musicIsland, symbol: "waveform.circle.fill", tint: .indigo, title: s("Ayu.MusicIsland"), subtitle: s("Ayu.MusicIslandInfo"), value: extra.musicIsland, enabled: true))

    entries.append(.header(id: 1560, section: .musicServices, text: swipeRussian ? "Музыкальные сервисы" : "Music Services"))
    entries.append(.toggle(id: 1570, section: .musicServices, key: .uploadLikes, symbol: "music.note", tint: .blue, title: swipeRussian ? "Добавлять лайки V.Music в музыку профиля Telegram" : "Save V.Music likes to Telegram profile music", subtitle: nil, value: SkygramMusicPreferences.uploadsLikes(account: account), enabled: true))
    if AyuSpotify.shared.isAvailable {
        entries.append(.link(id: 1580, section: .musicServices, link: .spotify, symbol: "dot.radiowaves.left.and.right", tint: .green, title: s("Ayu.Spotify.Title"), label: ayuGramSpotifyStatusText(locale: locale)))
        entries.append(.toggle(id: 1590, section: .musicServices, key: .appleMusic, symbol: "music.note.list", tint: .red, title: s("Ayu.AppleMusic"), subtitle: s(AyuSpotify.shared.isAppleMusicDenied ? "Ayu.AppleMusicDenied" : "Ayu.AppleMusicInfo"), value: AyuSpotify.shared.isAppleMusicEnabled && !AyuSpotify.shared.isAppleMusicDenied, enabled: true))
    }

    entries.append(.header(id: 1600, section: .ghost, text: s("Ayu.Ghost")))
    entries.append(.toggle(id: 1610, section: .ghost, key: .ghost, symbol: "eye.slash.fill", tint: .purple, title: s("Ayu.Ghost"), subtitle: s("Ayu.GhostSubtitle"), value: ghost, enabled: true))
    let ghostExceptionCount = AyuGramSettings.shared.ghostExceptions.count
    entries.append(.link(id: 1620, section: .ghost, link: .ghostExceptions, symbol: "person.crop.circle.badge.checkmark", tint: .indigo, title: s("Ayu.GhostExceptions.Title"), label: ghostExceptionCount > 0 ? "\(ghostExceptionCount)" : ""))
    entries.append(.footer(id: 1630, section: .ghost, text: s("Ayu.GhostFooter")))

    entries.append(.header(id: 1640, section: .hide, text: s("Ayu.HideSection")))
    entries.append(.toggle(id: 1650, section: .hide, key: .read, symbol: "checkmark.circle.fill", tint: .blue, title: s("Ayu.HideRead"), subtitle: nil, value: privacy.suppressRead, enabled: !ghost))
    entries.append(.toggle(id: 1660, section: .hide, key: .online, symbol: "wifi.slash", tint: .green, title: s("Ayu.HideOnline"), subtitle: nil, value: privacy.suppressOnline, enabled: !ghost))
    entries.append(.toggle(id: 1670, section: .hide, key: .typing, symbol: "keyboard", tint: .teal, title: s("Ayu.HideTyping"), subtitle: nil, value: privacy.suppressTyping, enabled: !ghost))
    entries.append(.toggle(id: 1680, section: .hide, key: .recording, symbol: "mic.slash.fill", tint: .red, title: s("Ayu.HideRecording"), subtitle: nil, value: privacy.suppressRecording, enabled: !ghost))
    entries.append(.toggle(id: 1690, section: .hide, key: .uploading, symbol: "icloud.and.arrow.up.fill", tint: .indigo, title: s("Ayu.HideUploading"), subtitle: nil, value: privacy.suppressUploading, enabled: !ghost))
    entries.append(.toggle(id: 1700, section: .hide, key: .stories, symbol: "camera.circle.fill", tint: .pink, title: s("Ayu.HideStories"), subtitle: nil, value: privacy.suppressStoryViews, enabled: !ghost))

    entries.append(.header(id: 1710, section: .behavior, text: s("Ayu.BehaviorSection")))
    entries.append(.toggle(id: 1720, section: .behavior, key: .offlineAfterSending, symbol: "moon.fill", tint: .indigo, title: s("Ayu.OfflineAfterSending"), subtitle: s("Ayu.OfflineAfterSendingInfo"), value: extra.offlineAfterSending, enabled: true))
    entries.append(.toggle(id: 1725, section: .behavior, key: .alwaysOnline, symbol: "person.crop.circle.badge.checkmark", tint: .green, title: swipeRussian ? "Всегда онлайн" : "Always online", subtitle: swipeRussian ? "Использует нативное присутствие Telegram, пока приложение может работать в фоне. iOS может приостановить или завершить приложение." : "Uses Telegram's native presence while the app can run in the background. iOS may still suspend or terminate the app.", value: extra.alwaysOnline && !privacy.suppressOnline, enabled: !privacy.suppressOnline))
    entries.append(.toggle(id: 1730, section: .behavior, key: .readOnSend, symbol: "arrowshape.turn.up.left.fill", tint: .blue, title: s("Ayu.ReadOnSend"), subtitle: s("Ayu.ReadOnSendInfo"), value: extra.readOnSend, enabled: true))
    let silentLabels = ["Ayu.SilentNever", "Ayu.SilentInGhost", "Ayu.SilentAlways"]
    entries.append(.link(id: 1740, section: .behavior, link: .silentSending, symbol: "bell.slash.fill", tint: .gray, title: s("Ayu.SilentSending"), label: s(silentLabels[Int(max(0, min(2, extra.silentSending)))])))
    entries.append(.toggle(id: 1750, section: .behavior, key: .scheduleInGhost, symbol: "clock.badge.checkmark.fill", tint: .teal, title: s("Ayu.ScheduleInGhost"), subtitle: s("Ayu.ScheduleInGhostInfo"), value: extra.scheduleInGhost, enabled: true))
    entries.append(.footer(id: 1760, section: .behavior, text: s("Ayu.QuickToggleInfo")))

    entries.append(.header(id: 1770, section: .content, text: s("Ayu.ContentSection")))
    entries.append(.toggle(id: 1780, section: .content, key: .ignoreProtection, symbol: "lock.open.fill", tint: .orange, title: s("Ayu.IgnoreProtection"), subtitle: s("Ayu.IgnoreProtectionInfo"), value: extra.ignoreCopyProtection, enabled: true))
    entries.append(.toggle(id: 1790, section: .content, key: .screenshots, symbol: "camera.fill", tint: .gray, title: s("Ayu.AllowScreenshots"), subtitle: s("Ayu.AllowScreenshotsInfo"), value: extra.allowScreenshots, enabled: true))
    entries.append(.toggle(id: 1800, section: .content, key: .ignoreIOSRestrictions, symbol: "eye.fill", tint: .blue, title: s("Ayu.IgnoreIOSRestrictions"), subtitle: s("Ayu.IgnoreIOSRestrictionsInfo"), value: extra.ignoreIOSRestrictions, enabled: true))
    entries.append(.link(id: 1810, section: .content, link: .sensitiveContent, symbol: "exclamationmark.shield.fill", tint: .red, title: s("Ayu.SensitiveContent"), label: ""))
    entries.append(.toggle(id: 1820, section: .content, key: .nsfwFilter, symbol: "eye.trianglebadge.exclamationmark.fill", tint: .pink, title: s("Ayu.NSFWFilter"), subtitle: s("Ayu.NSFWFilterInfo"), value: extra.nsfwFilter, enabled: true))
    entries.append(.toggle(id: 1830, section: .content, key: .loudWarning, symbol: "speaker.wave.3.fill", tint: .orange, title: s("Ayu.LoudWarning"), subtitle: s("Ayu.LoudWarningInfo"), value: extra.loudWarning, enabled: true))
    entries.append(.footer(id: 1840, section: .content, text: s("Ayu.ContentFooter")))

    entries.append(.header(id: 1850, section: .security, text: swipeRussian ? "Блокировка и скрытые чаты" : "Locks and Hidden Chats"))
    let security = AyuGramSecurity.shared
    entries.append(.link(id: 1860, section: .security, link: .hiddenChats, symbol: "eye.slash.fill", tint: .gray, title: s("Ayu.Hidden.Title"), label: ""))
    entries.append(.toggle(id: 1870, section: .security, key: .quickLock, symbol: "lock.shield.fill", tint: .blue, title: swipeRussian ? "Быстрая блокировка" : "Quick lock", subtitle: swipeRussian ? "Дважды нажмите вкладку «Чаты». Требуется код-пароль приложения." : "Double-tap Chats. Requires an app passcode.", value: UserDefaults.standard.bool(forKey: "skygram.quickLock"), enabled: true))
    entries.append(.toggle(id: 1880, section: .security, key: .chatLockGrace, symbol: "lock.fill", tint: .green, title: swipeRussian ? "Запоминать разблокировку чата" : "Remember chat unlock", subtitle: swipeRussian ? "Интервал — \(SkygramChatLock.graceMinutes) мин. При выключении код запрашивается при каждом открытии." : "Interval · \(SkygramChatLock.graceMinutes) min. Disable to ask on each open.", value: SkygramChatLock.graceMinutes > 0, enabled: true))

    entries.append(.header(id: 1890, section: .safety, text: swipeRussian ? "Ссылки, спам и сеансы" : "Links, Spam and Sessions"))
    entries.append(.link(id: 1900, section: .safety, link: .spamFilter, symbol: "hand.raised.fill", tint: .red, title: swipeRussian ? "Анти-спам" : "Anti-spam", label: SkygramSpamFilter.enabled ? "\(SkygramSpamFilter.words.count)" : (swipeRussian ? "выкл" : "off")))
    entries.append(.toggle(id: 1910, section: .safety, key: .disableLinkWarning, symbol: "link", tint: .blue, title: s("Ayu.DisableLinkWarning"), subtitle: nil, value: extra.disableLinkWarning, enabled: true))
    entries.append(.toggle(id: 1915, section: .safety, key: .botWarnings, symbol: "exclamationmark.bubble.fill", tint: .orange, title: s("NortGram.BotWarning.Title"), subtitle: s("NortGram.BotWarning.Info"), value: NortGramBotWarnings.enabled(account: account), enabled: true))
    let vulnerable = AyuGramLinkSafety.isVulnerableSystem
    entries.append(.toggle(id: 1920, section: .safety, key: .scriptGuard, symbol: vulnerable ? "exclamationmark.triangle.fill" : "checkmark.shield.fill", tint: vulnerable ? .red : .green, title: s("Ayu.Guard.Script"), subtitle: i18n(vulnerable ? "Ayu.Guard.ScriptVulnerable" : "Ayu.Guard.ScriptSafe", data.strings.baseLanguageCode, AyuGramLinkSafety.systemVersionText), value: AyuGramLinkSafety.scriptGuard, enabled: true))
    entries.append(.toggle(id: 1930, section: .safety, key: .sessionGuard, symbol: "person.badge.key.fill", tint: .orange, title: s("Ayu.Guard.Session"), subtitle: s("Ayu.Guard.SessionInfo"), value: AyuGramLinkSafety.sessionGuard, enabled: true))
    entries.append(.link(id: 1940, section: .safety, link: .sessionLog, symbol: "doc.text.fill", tint: .gray, title: s("Ayu.SessionLog"), label: ""))

    if !AyuGramLegacySettingsLayout.isEnabled {
        entries.append(.link(id: 1949, section: .network, link: .page(.proxy), symbol: "network", tint: .teal, title: s(AyuScreenPage.proxy.titleKey), label: ""))
    }
    entries.append(.header(id: 1950, section: .proxy, text: locale.lowercased().hasPrefix("ru") ? "Прокси и сеть" : "Proxy and network"))
    entries.append(.toggle(id: 1960, section: .proxy, key: .autoProxy, symbol: "network", tint: .teal, title: locale.hasPrefix("ru") ? "Автопрокси" : "Auto proxy", subtitle: SkygramAutoProxySettings.savedWebSocketsOnly ? nil : locale.lowercased().hasPrefix("ru") ? "Подбирает публичные MTProxy из @proxynet и переключает сервер при потере связи. Ручной прокси имеет приоритет; оператор прокси видит ваш IP." : "Picks public MTProxy servers from @proxynet and switches on connection failure. Manual proxies take priority; the proxy operator can see your IP.", value: SkygramAutoProxySettings.enabled, enabled: true))
    entries.append(.toggle(id: 1962, section: .proxy, key: .savedWebSockets, symbol: "point.3.connected.trianglepath.dotted", tint: .blue, title: locale.hasPrefix("ru") ? "Только свои WebSocket" : "Saved WebSockets only", subtitle: locale.hasPrefix("ru") ? "Добавьте WEB-прокси с адресом wss://сервер/путь и секретом. Нужен ретранслятор TProxy v1 на порту 443. Автопрокси перебирает сохранённые адреса без загрузки публичного списка." : "Add a WEB proxy with a wss://host/path and secret. Requires a TProxy v1 relay on port 443. Auto mode rotates saved relays without fetching public proxies.", value: SkygramAutoProxySettings.savedWebSocketsOnly, enabled: true))
    entries.append(.toggle(id: 1965, section: .proxy, key: .proxyDNS, symbol: "network.badge.shield.half.filled", tint: .blue, title: s("ProxySettings.UseSystemDNS"), subtitle: s("ProxySettings.UseSystemDNS.Notice"), value: SGSimpleSettings.shared.localDNSForProxyHost, enabled: true))
    entries.append(.toggle(id: 1970, section: .proxy, key: .proxyOffVPN, symbol: "lock.shield.fill", tint: .indigo, title: locale.lowercased().hasPrefix("ru") ? "Отключать прокси в VPN" : "Disable proxy on VPN", subtitle: nil, value: SkygramProxyConditions.disableOnVPN, enabled: true))
    entries.append(.toggle(id: 1980, section: .proxy, key: .proxyOffCellular, symbol: "antenna.radiowaves.left.and.right", tint: .green, title: locale.lowercased().hasPrefix("ru") ? "Отключать прокси в мобильной сети" : "Disable proxy on mobile data", subtitle: nil, value: SkygramProxyConditions.disableOnCellular, enabled: true))
    entries.append(.toggle(id: 1990, section: .proxy, key: .proxyOffWiFi, symbol: "wifi", tint: .blue, title: locale.lowercased().hasPrefix("ru") ? "Отключать прокси в Wi-Fi" : "Disable proxy on Wi-Fi", subtitle: nil, value: SkygramProxyConditions.disableOnWiFi, enabled: true))
    entries.append(.link(id: 2000, section: .proxy, link: .refreshProxies, symbol: "arrow.clockwise", tint: .teal, title: locale.lowercased().hasPrefix("ru") ? "Обновить список прокси" : "Refresh proxy list", label: ""))

    entries.append(.header(id: 2010, section: .storage, text: swipeRussian ? "Хранилище и расход энергии" : "Storage and Power"))
    entries.append(.link(id: 2020, section: .storage, link: .cacheCleanup, symbol: "trash.circle.fill", tint: .orange, title: swipeRussian ? "Автоочистка кэша" : "Auto cache cleanup", label: SkygramCacheCleanupInterval.title(SkygramCacheCleanupSettings.interval, russian: swipeRussian)))
    if !AyuGramLegacySettingsLayout.isEnabled {
        entries.append(.link(id: 2030, section: .storage, link: .page(.power), symbol: "battery.100percent", tint: .green, title: s("Ayu.Power.Section"), label: ""))
    }

    entries.append(.header(id: 2040, section: .power, text: s("Ayu.Power.Section")))
    let powerAll = AyuGramPower.thermalAdaptive && AyuGramPower.allRulesEnabled && AyuGramPower.backgroundPause && AyuGramPower.heatGuard && (UIScreen.main.maximumFramesPerSecond <= 60 || AyuGramPower.cap60)
    entries.append(.toggle(id: 2050, section: .power, key: .powerAll, symbol: "bolt.shield.fill", tint: .green, title: s("Ayu.Power.All"), subtitle: s("Ayu.Power.AllInfo"), value: powerAll, enabled: true))
    if UIScreen.main.maximumFramesPerSecond > 60 {
        entries.append(.toggle(id: 2060, section: .power, key: .cap60, symbol: "battery.75percent", tint: .green, title: s("Ayu.Power.Cap60"), subtitle: s("Ayu.Power.Cap60Info"), value: AyuGramPower.cap60, enabled: true))
    }
    entries.append(.toggle(id: 2070, section: .power, key: .thermalAdaptive, symbol: "thermometer.medium", tint: .orange, title: s("Ayu.Power.Thermal"), subtitle: s("Ayu.Power.ThermalInfo"), value: AyuGramPower.thermalAdaptive, enabled: true))
    entries.append(.toggle(id: 2080, section: .power, key: .backgroundPause, symbol: "pause.circle.fill", tint: .blue, title: s("Ayu.Power.BackgroundPause"), subtitle: s("Ayu.Power.BackgroundPauseInfo"), value: AyuGramPower.backgroundPause, enabled: true))
    entries.append(.toggle(id: 2090, section: .power, key: .heatGuard, symbol: "flame.fill", tint: .red, title: s("Ayu.Power.HeatGuard"), subtitle: s("Ayu.Power.HeatGuardInfo"), value: AyuGramPower.heatGuard, enabled: true))

    entries.append(.header(id: 2100, section: .powerRules, text: s("Ayu.Power.Rules.Header")))
    let rulesEnabled = AyuGramPower.thermalAdaptive
    for (index, rule) in AyuGramPowerRule.allCases.enumerated() {
        let config = AyuGramPower.rule(rule)
        let meta = ayuPowerRuleMeta(rule)
        let subtitle = s(meta.infoKey) + "\n" + ayuPowerRuleSummary(rule, config: config, locale: data.strings.baseLanguageCode)
        entries.append(.rule(id: 2200 + index, rule: rule, symbol: meta.symbol, tint: meta.tint, title: s(meta.titleKey), subtitle: subtitle, value: config.enabled, enabled: rulesEnabled))
    }
    entries.append(.toggle(id: 2310, section: .powerRules, key: .lowPowerAsHeat, symbol: "battery.25percent", tint: .orange, title: s("Ayu.Power.LowPowerAsHeat"), subtitle: s("Ayu.Power.LowPowerAsHeatInfo"), value: AyuGramPower.lowPowerAsHeat, enabled: rulesEnabled))
    entries.append(.footer(id: 2320, section: .powerRules, text: s(rulesEnabled ? "Ayu.Power.Rules.Info" : "Ayu.Power.Rules.Disabled")))

    entries.append(.header(id: 2330, section: .client, text: swipeRussian ? "Профили настроек" : "Settings Profiles"))
    entries.append(.toggle(id: 2340, section: .client, key: .profileSwitch, symbol: "person.2.fill", tint: .blue, title: swipeRussian ? "Профили настроек" : "Settings profiles", subtitle: nil, value: SkygramSettingsProfiles.enabled, enabled: true))
    if SkygramSettingsProfiles.enabled {
        entries.append(.link(id: 2350, section: .client, link: .skygramProfiles, symbol: "slider.horizontal.3", tint: .indigo, title: swipeRussian ? "Управление профилями" : "Manage Profiles", label: ""))
    }

    entries.append(.header(id: 2360, section: .backup, text: swipeRussian ? "Перенос и экспорт" : "Transfer and Export"))
    entries.append(.toggle(id: 2370, section: .backup, key: .transferSwitch, symbol: "arrow.left.arrow.right", tint: .green, title: swipeRussian ? "Перенос настроек" : "Settings transfer", subtitle: nil, value: SkygramSettingsProfiles.transferEnabled, enabled: true))
    if SkygramSettingsProfiles.transferEnabled {
        entries.append(.link(id: 2380, section: .backup, link: .exportSettings, symbol: "square.and.arrow.up.fill", tint: .green, title: s("Ayu.Settings.Export"), label: ""))
        entries.append(.link(id: 2390, section: .backup, link: .importSettings, symbol: "square.and.arrow.down.fill", tint: .orange, title: s("Ayu.Settings.Import"), label: ""))
    }

    entries.append(.link(id: 2395, section: .backup, link: .accountArchive, symbol: "square.and.arrow.up", tint: .blue, title: swipeRussian ? "Экспорт данных аккаунта" : "Export Account Data", label: ""))

    entries.append(.header(id: 2400, section: .addons, text: swipeRussian ? "Дополнительные возможности" : "More Options"))
    entries.append(.link(id: 2410, section: .addons, link: .additionalSettings, symbol: "slider.horizontal.3", tint: .blue, title: s("Skygram.AdditionalSettings"), label: ""))
    entries.append(.link(id: 2420, section: .addons, link: .plugins, symbol: "puzzlepiece.extension.fill", tint: .green, title: s("Ayu.Plugins.Title"), label: AyuGramPluginManager.shared.plugins.isEmpty ? "" : "\(AyuGramPluginManager.shared.plugins.filter { $0.enabled }.count)"))
    entries.append(.toggle(id: 2430, section: .addons, key: .legacyLayout, symbol: "list.bullet.rectangle.fill", tint: .gray, title: s("Ayu.LegacyLayout"), subtitle: s("Ayu.LegacyLayoutInfo") + (AyuGramLegacySettingsLayout.isEnabledOnNextLaunch != AyuGramLegacySettingsLayout.isEnabled ? "\n" + s("Ayu.RestartPending") : ""), value: AyuGramLegacySettingsLayout.isEnabledOnNextLaunch, enabled: true))

    entries.append(.header(id: 2440, section: .simulation, text: swipeRussian ? "Локальное отображение баланса и подписки" : "Local Balance and Subscription Display"))
    entries.append(.toggle(id: 2450, section: .simulation, key: .premium, symbol: "star.fill", tint: .purple, title: s("Ayu.LocalPremium"), subtitle: s("Ayu.LocalPremiumInfo"), value: client.localPremium, enabled: true))
    entries.append(.link(id: 2460, section: .simulation, link: .larpStars, symbol: "star.circle.fill", tint: .orange, title: s("Ayu.LarpStars"), label: AyuGramLarpBalance.stars.map { "\($0)" } ?? s("Ayu.LarpOff")))
    entries.append(.link(id: 2470, section: .simulation, link: .larpTon, symbol: "diamond.fill", tint: .blue, title: s("Ayu.LarpTon"), label: AyuGramLarpBalance.tonNano.map { AyuGramLarpBalance.formatTon($0) } ?? s("Ayu.LarpOff")))
    entries.append(.footer(id: 2480, section: .simulation, text: s("Ayu.LocalOnly")))

    entries.append(.header(id: 2490, section: .support, text: swipeRussian ? "Сообщество NortGram" : "NortGram Community"))
    entries.append(.link(id: 2500, section: .support, link: .channel, symbol: "paperplane.fill", tint: .blue, title: swipeRussian ? "Канал NortGram" : "NortGram channel", label: "@NortGram"))
    entries.append(.link(id: 2510, section: .support, link: .developer, symbol: "person.crop.circle.fill", tint: .purple, title: s("Ayu.SupportDeveloper"), label: ""))
    entries.append(.toggle(id: 2520, section: .support, key: .chatFeature(.nortBadges), symbol: "checkmark.seal", tint: .blue, title: swipeRussian ? "Бейджи NortGram" : "NortGram badges", subtitle: swipeRussian ? "Показывает ваш значок пользователя NortGram. Для проверки значков сервисы NortGram получают ваш ID и ID открытых профилей и чатов." : "Show your NortGram user badge. Badge lookups share your ID and IDs of opened chats and profiles with NortGram services.", value: SkygramChatFeature.nortBadges.enabled, enabled: true))
    entries.append(.link(id: 2525, section: .support, link: .nortProfile, symbol: "person.crop.circle.badge.checkmark", tint: .blue, title: swipeRussian ? "Мой профиль NortGram" : "My NortGram profile", label: ""))
    entries.append(.link(id: 2530, section: .support, link: .upstreamPro, symbol: "star.fill", tint: .purple, title: "Swiftgram Pro", label: ""))

    entries.append(.header(id: 2540, section: .diagnostics, text: swipeRussian ? "Версия и справка" : "Version and Help"))
    entries.append(.link(id: 2550, section: .diagnostics, link: .checkUpdates, symbol: "arrow.clockwise", tint: .blue, title: s("Ayu.CheckUpdates"), label: ""))
    entries.append(.link(id: 2560, section: .diagnostics, link: .buildInfo, symbol: security.status == .official ? "checkmark.shield.fill" : "exclamationmark.shield.fill", tint: security.status == .official ? .green : (security.status == .modified ? .red : .gray), title: s("Ayu.BuildStatus"), label: ayuGramBuildStatusTitle(security.status, locale: data.strings.baseLanguageCode)))
    entries.append(.link(id: 2570, section: .diagnostics, link: .deepLinks, symbol: "link.circle.fill", tint: .teal, title: s("Ayu.DeepLink.Title"), label: ""))

    return entries
}

private func ayuScreenApplyToggle(context: AccountContext, key: AyuScreenToggle, value: Bool, present: @escaping (ViewController) -> Void) {
    let settings = AyuGramSettings.shared
    switch key {
    case .ghost: settings.update { $0.ghostMode = value }
    case .read: settings.update { $0.antiRead = value }
    case .online: settings.update { $0.antiOnline = value }
    case .typing: settings.update { $0.antiTyping = value }
    case .recording: settings.update { $0.antiRecording = value }
    case .uploading: settings.update { $0.antiUploading = value }
    case .stories: settings.update { $0.storyPrivacy = value }
    case .history: settings.update { $0.messageHistory = value }
    case .offlineAfterSending: settings.updateExtra { $0.offlineAfterSending = value }
    case .alwaysOnline: settings.updateExtra { $0.alwaysOnline = value }
    case .readOnSend: settings.updateExtra { $0.readOnSend = value }
    case .quickToggle: settings.updateExtra { $0.ghostQuickToggle = value }
    case .ignoreProtection: settings.updateExtra { $0.ignoreCopyProtection = value }
    case .screenshots: settings.updateExtra { $0.allowScreenshots = value }
    case .nsfwFilter: settings.updateExtra { $0.nsfwFilter = value }
    case .loudWarning: settings.updateExtra { $0.loudWarning = value }
    case .sensitiveContent:
        let locale = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
        let _ = (contentSettingsConfiguration(network: context.account.network)
        |> deliverOnMainQueue).startStandalone(next: { config in
            guard config.canAdjustSensitiveContent else {
                settings.updateExtra { $0.sensitiveContent = config.sensitiveContentEnabled }
                ayuHiddenSettingsToast(context: context, text: i18n("Ayu.SensitiveContentUnavailable", locale), present: present)
                return
            }
            settings.updateExtra { $0.sensitiveContent = value }
            let _ = (updateRemoteContentSettingsConfiguration(postbox: context.account.postbox, network: context.account.network, sensitiveContentEnabled: value)
            |> deliverOnMainQueue).startStandalone(completed: {
                ayuHiddenSettingsToast(context: context, text: i18n(value ? "Ayu.SensitiveContentEnabled" : "Ayu.SensitiveContentDisabled", locale), present: present)
            })
        })
    case .ignoreIOSRestrictions: settings.updateExtra { $0.ignoreIOSRestrictions = value }
    case .premium: settings.updateClient { $0.localPremium = value }
    case .scheduleInGhost: settings.updateExtra { $0.scheduleInGhost = value }
    case .disableAds: settings.updateExtra { $0.disableAds = value }
    case .botWarnings: NortGramBotWarnings.setEnabled(value, account: context.account.id.int64)
    case .disableLinkWarning: settings.updateExtra { $0.disableLinkWarning = value }
    case .disableGreeting: settings.updateExtra { $0.disableGreetingSticker = value }
    case .retainMine: settings.updateExtra { $0.retainMyDeletedMessages = value }
    case .hideDeletedBots: settings.updateExtra { $0.hideDeletedBotMessages = value }
    case .dimDeleted: settings.updateExtra { $0.dimDeletedMessages = value }
    case .repeatMessage: settings.updateExtra { $0.repeatMessage = value }
    case .confirmStickers: settings.updateExtra { $0.confirmStickers = value }
    case .confirmGifs: settings.updateExtra { $0.confirmGifs = value }
    case .replyReminder:
        UserDefaults.standard.set(value, forKey: "skygram.replyReminder.enabled")
        if value {
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "skygram.replyReminder.enabledSince")
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound], completionHandler: { _, _ in })
        } else {
            UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
                let ids = requests.map(\.identifier).filter { $0.hasPrefix("skygram.reply.") }
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
            }
        }
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .confirmRead: settings.updateExtra { $0.confirmReadReceipt = value }
    case .anonymousStats: settings.updateExtra { $0.anonymousStats = value }
    case .showSeconds:
        SkygramMessageTime.showSeconds = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .customSwipes:
        SkygramSwipeSettings.enabled = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .snippetSuggestions:
        SkygramSnippets.suggestionsEnabled = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .shortcuts:
        SkygramSnippets.enabled = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .uploadLikes:
        SkygramMusicPreferences.setUploadsLikes(value, account: context.account.id.int64)
    case .islandAlerts: SkygramDetail.islandAlerts.enabled = value
    case .islandActivities: SkygramDetail.islandActivities.enabled = value
    case .islandPrivate:
        SkygramDetail.islandPrivate.enabled = value
        NotificationCenter.default.post(name: SkygramWidgetsSettings.didChange, object: nil)
    case let .styledSurface(surface):
        surface.enabled = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case let .chatFeature(feature):
        feature.enabled = value
        if feature == .nortBadges, !context.account.testingEnvironment {
            NortGramProfileService.membership(context.account.peerId.id._internalGetInt64Value(), enabled: value, force: true)
        }
        if feature == .localFolders || feature == .localPins {
            NotificationCenter.default.post(name: SkygramLocalFolders.didChange, object: nil)
        }
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .profileSwitch:
        SkygramSettingsProfiles.enabled = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .transferSwitch:
        SkygramSettingsProfiles.transferEnabled = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .quickLock:
        UserDefaults.standard.set(value, forKey: "skygram.quickLock")
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .styleSchedule:
        SkygramSchedule.current.enabled = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .folderTabs:
        SkygramLocalFolders.showAsTabs = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .folderShortcut:
        SkygramLocalFolders.showInChatList = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .cancelSendButton:
        UserDefaults.standard.set(value, forKey: "skygram.cancelSendingButton")
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .lightCharts:
        SkygramChartSettings.light = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .widgetMaster:
        SkygramWidgetsSettings.enabled = value
    case .currency:
        SkygramWidgetsSettings.currency = value
    case .yandexWeather:
        let service = "weather"
        let preference = "nortgram.yandex." + service
        func apply(_ enabled: Bool) {
            UserDefaults.standard.set(enabled, forKey: preference)
            NotificationCenter.default.post(name: SkygramWidgetsSettings.didChange, object: nil)
            NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
        }
        guard value, let url = URL(string: NortGramProfileService.base + "/health") else { apply(false); return }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        URLSession.shared.dataTask(with: request) { data, _, _ in
            let flags = data.flatMap { try? JSONDecoder().decode([String: Bool].self, from: $0) }
            DispatchQueue.main.async {
                let ready = flags?[service] == true
                apply(ready)
                if !ready {
                    let presentation = context.sharedContext.currentPresentationData.with { $0 }
                    let ru = presentation.strings.baseLanguageCode.hasPrefix("ru")
                    let reason = flags == nil ? (ru ? "Сервер V.Music недоступен." : "V.Music is unavailable.") : (ru ? "Для этого сервиса ещё нет ключа на сервере V.Music." : "The V.Music server has no key for this service yet.")
                    present(textAlertController(context: context, title: ru ? "Яндекс" : "Yandex", text: reason, actions: [TextAlertAction(type: .defaultAction, title: presentation.strings.Common_OK, action: {})]))
                }
            }
        }.resume()
    case .weather:
        SkygramWidgetsSettings.weather = value
    case .widgetWind:
        SkygramWidgetsSettings.wind = value
    case .widgetRain:
        SkygramWidgetsSettings.rain = value
    case .widgetClock:
        SkygramWidgetsSettings.clock = value
    case .widgetCalendar:
        SkygramWidgetsSettings.calendar = value
    case .widgetEvents: SkygramWidgetsSettings.events = value
    case .widgetContacts: SkygramWidgetsSettings.contacts = value
    case .widgetMusic: SkygramWidgetsSettings.music = value
    case .hideWidgets:
        SkygramWidgetsSettings.hideInSearch = value
    case .typingAnimation:
        SkygramTypingAnimation.enabled = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .streaks:
        SkygramStreakSettings.enabled = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .chatLockGrace:
        SkygramChatLock.graceMinutes = value ? 5 : 0
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .proxyDNS:
        SGSimpleSettings.shared.localDNSForProxyHost = value
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let lang = data.strings.baseLanguageCode
        present(textAlertController(context: context, title: i18n("Common.RestartRequired", lang), text: i18n("Ayu.RestartToApply", lang), actions: [
            TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})
        ]))
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .autoProxy: SkygramAutoProxySettings.enabled = value
    case .savedWebSockets: SkygramAutoProxySettings.savedWebSocketsOnly = value
    case .alreadyAnswered: UserDefaults.standard.set(value, forKey: "nortgram.alreadyAnswered")
    case .holdReaction: UserDefaults.standard.set(value, forKey: "nortgram.holdReaction")
    case .stayOnReply: UserDefaults.standard.set(value, forKey: "nortgram.stayOnReply")
    case .quickStickers: UserDefaults.standard.set(value, forKey: "nortgram.quickStickers")
    case .photoPreview: UserDefaults.standard.set(value, forKey: "nortgram.photoPreview")
    case .festiveIcons: UserDefaults.standard.set(value, forKey: "nortgram.festiveIcons")
    case .proxyOffWiFi: SkygramProxyConditions.disableOnWiFi = value
    case .proxyOffCellular: SkygramProxyConditions.disableOnCellular = value
    case .proxyOffVPN: SkygramProxyConditions.disableOnVPN = value
    case .checkLinks: AyuGramLinkSafety.checkLinks = value
    case .powerAll:
        if UIScreen.main.maximumFramesPerSecond > 60 {
            AyuGramPower.cap60 = value
        }
        AyuGramPower.thermalAdaptive = value
        AyuGramPower.setAllRulesEnabled(value)
        AyuGramPower.backgroundPause = value
        AyuGramPower.heatGuard = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .cap60:
        AyuGramPower.cap60 = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .thermalAdaptive:
        AyuGramPower.thermalAdaptive = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .backgroundPause:
        AyuGramPower.backgroundPause = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .heatGuard:
        AyuGramPower.heatGuard = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .lowPowerAsHeat:
        AyuGramPower.lowPowerAsHeat = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    case .scriptGuard: AyuGramLinkSafety.scriptGuard = value
    case .sessionGuard: AyuGramLinkSafety.sessionGuard = value
    case .webSearch: NortGramAssistantPreferences.webSearch = value
    case .automaticWebSearch: NortGramAssistantPreferences.automaticWebSearch = value
    case .gigaRecognition:
        guard !value || AyuGramAssistantConfig.recognition != nil else {
            let data = context.sharedContext.currentPresentationData.with { $0 }
            let ru = data.strings.baseLanguageCode.hasPrefix("ru")
            NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
            present(textAlertController(context: context, title: "GigaChat", text: ru ? "Выберите GigaChat в «Подключении ИИ» и добавьте ключ. Затем можно вернуть основной провайдер и включить распознавание." : "Choose GigaChat under AI Connection and add a key. Then return to your regular provider and enable recognition.", actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
            return
        }
        NortGramAssistantPreferences.gigaRecognition = value
    case .assistantTab: NortGramAssistantPreferences.showTab = value
    case .assistantRow: NortGramAssistantPreferences.showRow = value
    case .assistantSearch: NortGramAssistantPreferences.showSearch = value
    case .contextualTools: NortGramAssistantPreferences.setContextualTools(value, account: context.account.id.int64)
    case .assistantBubble: settings.updateExtra { $0.assistantBubble = value }
    case .chatCopilot: settings.updateExtra { $0.chatCopilot = value }
    case .styleLearning: AyuGramStyleLearning.enabled = value
    case .telegramControl: NortGramTelegramSession.setEnabled(value, account: context.account.id.int64)
    case .aiChatCommand: AyuGramAIStreamSettings.chatCommandEnabled = value
    case .aiSignature: AyuGramAIStreamSettings.signatureEnabled = value
    case .aiServerHelp: AyuGramAssistantPreferences.serverHelp = value
    case .legacyLayout:
        AyuGramLegacySettingsLayout.isEnabledOnNextLaunch = value
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let lang = data.strings.baseLanguageCode
        if value != AyuGramLegacySettingsLayout.isEnabled {
            present(textAlertController(context: context, title: i18n("Common.RestartRequired", lang), text: i18n("Ayu.RestartToApply", lang), actions: [
                TextAlertAction(type: .genericAction, title: i18n("Ayu.Later", lang), action: {}),
                TextAlertAction(type: .defaultAction, title: i18n("Common.RestartNow", lang), action: {
                    exit(0)
                })
            ]))
        }
    case .profileV2:
        settings.updateExtra { $0.profileV2 = value }
    case .musicTab: SkygramMusicPreferences.showTab = value
    case .legacyPlayer:
        settings.updateExtra { $0.legacyPlayer = value }
    case .lyricsRomanization:
        settings.updateExtra { $0.lyricsRomanization = value }
    case .musicLinkCards:
        settings.updateExtra { $0.musicLinkCards = value }
    case .musicIsland:
        settings.updateExtra { $0.musicIsland = value }
    case .appleMusic:
        AyuSpotify.shared.isAppleMusicEnabled = value
    case .chatListV2:
        settings.updateExtra { $0.chatListV2 = value }
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let lang = data.strings.baseLanguageCode
        if value != AyuGramSettings.chatListV2AtLaunch {
            present(textAlertController(context: context, title: i18n("Common.RestartRequired", lang), text: i18n("Ayu.RestartToApply", lang), actions: [
                TextAlertAction(type: .genericAction, title: i18n("Ayu.Later", lang), action: {}),
                TextAlertAction(type: .defaultAction, title: i18n("Common.RestartNow", lang), action: {
                    exit(0)
                })
            ]))
        }
    case .disableLiquidGlass:
        settings.updateExtra {
            $0.disableLiquidGlass = value
            if !value {
                $0.androidInterface = false
            }
        }
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let lang = data.strings.baseLanguageCode
        if value != AyuLegacyUI.isEnabled || AyuAndroidUI.isEnabled {
            present(textAlertController(context: context, title: i18n("Common.RestartRequired", lang), text: i18n("Ayu.RestartToApply", lang), actions: [
                TextAlertAction(type: .genericAction, title: i18n("Ayu.Later", lang), action: {}),
                TextAlertAction(type: .defaultAction, title: i18n("Common.RestartNow", lang), action: {
                    exit(0)
                })
            ]))
        }
    case .androidInterface:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let lang = data.strings.baseLanguageCode
        if value && !settings.extra.disableLiquidGlass {
            ayuHiddenSettingsToast(context: context, text: i18n("Ayu.AndroidInterfaceNeedsLegacy", lang), present: present)
            return
        }
        settings.updateExtra { $0.androidInterface = value }
        let nextEnabled = settings.extra.disableLiquidGlass && value
        if nextEnabled != AyuAndroidUI.isEnabled {
            present(textAlertController(context: context, title: i18n("Common.RestartRequired", lang), text: i18n("Ayu.RestartToApply", lang), actions: [
                TextAlertAction(type: .genericAction, title: i18n("Ayu.Later", lang), action: {}),
                TextAlertAction(type: .defaultAction, title: i18n("Common.RestartNow", lang), action: {
                    exit(0)
                })
            ]))
        }
    }
}

private func ayuHiddenSettingsToast(context: AccountContext, text: String, present: @escaping (ViewController) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return true }))
}

func ayuGramHiddenChatsMenu(context: AccountContext, present: @escaping (ViewController) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let locale = presentationData.strings.baseLanguageCode
    let hidden = AyuGramHiddenChats.shared
    var actions: [TextAlertAction] = []
    actions.append(TextAlertAction(type: .defaultAction, title: i18n("Ayu.Hidden.AddPhrase", locale), action: {
        present(securePromptController(context: context, text: i18n("Ayu.Hidden.NewPhrase", locale), subtitle: i18n("Ayu.Hidden.NewPhraseInfo", locale), placeholder: i18n("Ayu.Hidden.PhrasePlaceholder", locale), characterLimit: 128, apply: { value in
            guard let value else {
                return
            }
            if hidden.addPhrase(value) != nil {
                ayuHiddenSettingsToast(context: context, text: i18n("Ayu.Hidden.PhraseAdded", locale), present: present)
            } else {
                ayuHiddenSettingsToast(context: context, text: i18n("Ayu.Hidden.PhraseInvalid", locale), present: present)
            }
        }))
    }))
    if !hidden.phrases.isEmpty {
        actions.append(TextAlertAction(type: .defaultAction, title: i18n("Skygram.Hidden.ViewChats", locale), action: {
            present(securePromptController(context: context, text: i18n("Ayu.Hidden.EnterPhrase", locale), placeholder: i18n("Ayu.Hidden.PhrasePlaceholder", locale), characterLimit: 128, apply: { value in
                guard let value else { return }
                guard let phraseId = hidden.match(value), let info = hidden.phrases.first(where: { $0.id == phraseId }) else {
                    ayuHiddenSettingsToast(context: context, text: i18n("Ayu.Hidden.WrongPhrase", locale), present: present)
                    return
                }
                let ids = info.peerIds.map { EnginePeer.Id($0) }
                guard !ids.isEmpty else {
                    ayuHiddenSettingsToast(context: context, text: i18n("Skygram.Hidden.NoChats", locale), present: present)
                    return
                }
                let _ = (context.engine.data.get(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) }))
                |> deliverOnMainQueue).startStandalone(next: { peers in
                    let names = ids.compactMap { peers[$0] ?? nil }.map { $0.compactDisplayTitle }.sorted()
                    let description = names.isEmpty ? i18n("Skygram.Hidden.NoChats", locale) : names.joined(separator: "\n")
                    present(textAlertController(context: context, title: i18n("Skygram.Hidden.ViewChats", locale), text: description, actions: [
                        TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Close, action: {}),
                        TextAlertAction(type: .defaultAction, title: i18n("Skygram.Hidden.ShowChats", locale), action: { hidden.reveal(id: phraseId) })
                    ], actionLayout: .vertical))
                })
            }))
        }))
        actions.append(TextAlertAction(type: .defaultAction, title: i18n("Skygram.Hidden.ChangePhrase", locale), action: {
            present(securePromptController(context: context, text: i18n("Skygram.Hidden.OldPhrase", locale), placeholder: i18n("Ayu.Hidden.PhrasePlaceholder", locale), characterLimit: 128, apply: { old in
                guard let old, hidden.match(old) != nil else {
                    ayuHiddenSettingsToast(context: context, text: i18n("Ayu.Hidden.WrongPhrase", locale), present: present)
                    return
                }
                present(securePromptController(context: context, text: i18n("Ayu.Hidden.NewPhrase", locale), placeholder: i18n("Ayu.Hidden.PhrasePlaceholder", locale), characterLimit: 128, apply: { new in
                    guard let new else { return }
                    let key = hidden.changePhrase(old: old, new: new) ? "Skygram.Hidden.PhraseChanged" : "Ayu.Hidden.PhraseInvalid"
                    ayuHiddenSettingsToast(context: context, text: i18n(key, locale), present: present)
                }))
            }))
        }))
        actions.append(TextAlertAction(type: .destructiveAction, title: i18n("Ayu.Hidden.RemovePhrase", locale), action: {
            present(securePromptController(context: context, text: i18n("Ayu.Hidden.RemovePhraseInfo", locale), placeholder: i18n("Ayu.Hidden.PhrasePlaceholder", locale), characterLimit: 128, apply: { value in
                guard let value else {
                    return
                }
                guard let phraseId = hidden.match(value), let info = hidden.phrases.first(where: { $0.id == phraseId }) else {
                    ayuHiddenSettingsToast(context: context, text: i18n("Ayu.Hidden.WrongPhrase", locale), present: present)
                    return
                }
                for rawPeerId in info.peerIds {
                    if let wasMuted = hidden.unhide(peerId: rawPeerId), !wasMuted {
                        let _ = context.engine.peers.updatePeerMuteSetting(peerId: EnginePeer.Id(rawPeerId), threadId: nil, muteInterval: nil).startStandalone()
                    }
                }
                let _ = hidden.removePhrase(id: phraseId)
                ayuHiddenSettingsToast(context: context, text: i18n("Ayu.Hidden.PhraseRemoved", locale), present: present)
            }))
        }))
    }
    if hidden.isRevealing {
        actions.append(TextAlertAction(type: .genericAction, title: i18n("Ayu.Hidden.Conceal", locale), action: {
            hidden.concealAll()
        }))
    }
    actions.append(TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}))
    present(textAlertController(context: context, title: i18n("Ayu.Hidden.Title", locale), text: i18n("Ayu.Hidden.Info", locale), actions: actions, actionLayout: .vertical))
}

func nortGramOpenModelPicker(context: AccountContext, push: @escaping (ViewController) -> Void, present: @escaping (ViewController) -> Void) {
    let config = AyuGramAssistantConfig.current
    let catalog = SkygramAIModel.catalogURL(for: config.provider.endpoint) != nil
    ayuScreenOpenLink(context: context, link: catalog ? .aiModels : .aiModel, push: push, present: present)
}

private func nortGramMapTitle(_ provider: NortGramMapProvider, ru: Bool) -> String {
    switch provider {
    case .apple: return ru ? "Карты Apple" : "Apple Maps"
    case .openStreetMap: return "OpenStreetMap"
    case .yandex: return ru ? "Яндекс Карты" : "Yandex Maps"
    }
}

private var nortGramMapSelection: UUID?

private func ayuScreenOpenLink(context: AccountContext, link: AyuScreenLink, push: @escaping (ViewController) -> Void, present: @escaping (ViewController) -> Void) {
    switch link {
    case .mapProvider:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: ru ? "Источник получает координаты участков карты и превью. Яндекс подключается через V.Music. Для спутника и при сбоях используются карты Apple." : "The provider receives map and preview tile coordinates. Yandex uses V.Music. Satellite and fallback use Apple Maps.")]
        for provider in NortGramMapProvider.allCases {
            let mark = provider == .current ? "✓ " : ""
            items.append(ActionSheetButtonItem(title: mark + nortGramMapTitle(provider, ru: ru), color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                let selection = UUID()
                nortGramMapSelection = selection
                func apply() {
                    NortGramMapProvider.current = provider
                    NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
                }
                guard provider == .yandex else { apply(); return }
                guard let url = URL(string: NortGramProfileService.base + "/health") else { return }
                let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
                URLSession.shared.dataTask(with: request) { bytes, _, _ in
                    let flags = bytes.flatMap { try? JSONDecoder().decode([String: Bool].self, from: $0) }
                    DispatchQueue.main.async {
                        guard selection == nortGramMapSelection else { return }
                        if flags?["maps"] == true { apply(); return }
                        let message = flags == nil ? (ru ? "Сервер V.Music недоступен." : "V.Music is unavailable.") : (ru ? "На сервере V.Music пока нет ключа Яндекс Карт." : "V.Music has no Yandex Maps key yet.")
                        present(textAlertController(context: context, title: nortGramMapTitle(provider, ru: ru), text: message, actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
                    }
                }.resume()
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in sheet?.dismissAnimated() })])])
        present(sheet)
    case .information:
        push(sgInformationSettingsController(context: context))
    case .camera:
        push(ayuGramVideoSettingsController(context: context))
    case .glass:
        push(skygramGlassSettingsController(context: context))
    case .interfaceSettings:
        push(sgInterfaceSettingsController(context: context))
    case .islandPreview:
        NotificationCenter.default.post(name: SkygramDetail.previewIsland, object: context.account.id.int64)
    case .visualStyle:
        push(skygramVisualStyleController(context: context))
    case .messageStyle:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: data)
        let styles = [
            (bubbles: true, outlined: false, title: russian ? "Пузыри" : "Bubbles"),
            (bubbles: false, outlined: false, title: russian ? "Без пузырей" : "Plain"),
            (bubbles: false, outlined: true, title: russian ? "Без пузырей с обводкой" : "Plain with outline")
        ]
        let items: [ActionSheetItem] = styles.map { style in
            let selected = style.bubbles == data.chatBubbleCorners.bubbleMode && style.outlined == data.chatBubbleCorners.bubblelessOutline
            return ActionSheetButtonItem(title: (selected ? "✓ " : "") + style.title, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                let _ = updatePresentationThemeSettingsInteractively(accountManager: context.sharedContext.accountManager, { current in
                    var current = current
                    current.setMessageBubbleMode(style.bubbles, outlined: style.outlined)
                    return current
                }).start()
            })
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        present(sheet)
    case .tapSounds:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let sheet = ActionSheetController(presentationData: data)
        let keys = ["Skygram.TapSounds.Off", "Skygram.TapSounds.Soft", "Skygram.TapSounds.Glass", "Skygram.TapSounds.Pop"]
        var items: [ActionSheetItem] = keys.enumerated().map { index, key in
            ActionSheetButtonItem(title: (SkygramTapSound.preset == index ? "✓ " : "") + i18n(key, data.strings.baseLanguageCode), color: .accent, action: { [weak sheet] in
                SkygramTapSound.preset = index
                SkygramTapSound.play()
                NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
                sheet?.dismissAnimated()
            })
        }
        if SkygramTapSound.hasCustomSound {
            items.append(ActionSheetButtonItem(title: (SkygramTapSound.preset == 4 ? "✓ " : "") + i18n("Skygram.TapSounds.Custom", data.strings.baseLanguageCode), color: .accent, action: { [weak sheet] in
                SkygramTapSound.preset = 4
                SkygramTapSound.play()
                NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
                sheet?.dismissAnimated()
            }))
        }
        items.append(ActionSheetButtonItem(title: i18n("Skygram.TapSounds.Choose", data.strings.baseLanguageCode), color: .accent, action: { [weak sheet] in
            sheet?.dismissAnimated()
            SkygramTapSoundPicker.show(context: context, present: present)
        }))
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])])
        present(sheet)
    case .snippets:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: i18n("Skygram.Snippets.Info", locale))]
        items.append(ActionSheetButtonItem(title: i18n("Skygram.Snippets.Add", locale), color: .accent, action: { [weak sheet] in
            sheet?.dismissAnimated()
            present(promptController(context: context, text: i18n("Skygram.Snippets.Command", locale), value: "", placeholder: "/hello", characterLimit: 32, apply: { command in
                guard let command, SkygramSnippets.normalizedCommand(command) != nil else { return }
                present(promptController(context: context, text: i18n("Skygram.Snippets.Text", locale), value: "", placeholder: "", characterLimit: 4096, apply: { text in
                    guard let text else { return }
                    if SkygramSnippets.set(command: command, text: text) {
                        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
                    }
                }))
            }))
        }))
        for command in SkygramSnippets.all.keys.sorted() {
            items.append(ActionSheetButtonItem(title: command, color: .destructive, action: { [weak sheet] in
                sheet?.dismissAnimated()
                present(textAlertController(context: context, title: command, text: SkygramSnippets.all[command] ?? "", actions: [
                    TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                    TextAlertAction(type: .destructiveAction, title: i18n("Skygram.Snippets.Delete", locale), action: {
                        SkygramSnippets.remove(command: command)
                        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
                    })
                ]))
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])])
        present(sheet)
    case .localFolders:
        push(skygramLocalFoldersScreen(context: context))
    case .nortProfile:
        nortGramProfile(context: context, present: present)
    case .nortAdmin:
        nortGramAdmin(context: context, push: push, present: present)
    case .quickSwipes:
        push(skygramSwipeSettingsController(context: context))
    case .swipeUp, .swipeDown, .swipeHorizontal:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: data)
        var actions: [ActionSheetItem] = []
        for action in SkygramSwipeAction.allCases {
            actions.append(ActionSheetButtonItem(title: SkygramSwipeAction.title(action, russian: russian), color: .accent, font: .default, action: { [weak sheet] in
                sheet?.dismissAnimated()
                switch link {
                case .swipeUp:
                    SkygramSwipeSettings.up = action
                case .swipeDown:
                    SkygramSwipeSettings.down = action
                default:
                    SkygramSwipeSettings.right = action
                }
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: actions), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in sheet?.dismissAnimated() })])])
        present(sheet)
    case .cacheCleanup:
        skygramCacheCleanupMenu(context: context, present: present)
    case .spamFilter:
        skygramSpamFilterMenu(context: context, present: present)
    case .refreshProxies:
        SkygramAutoProxySettings.requestRefresh()
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let russian = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        present(textAlertController(context: context, title: nil, text: russian ? "Список прокси обновится в ближайшие секунды." : "The proxy list will refresh within a few seconds.", actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
    case .additionalSettings:
        push(sgSettingsController(context: context))
    case .upstreamPro:
        if context.sharedContext.immediateSGStatus.status > 1 {
            push(context.sharedContext.makeSGProController(context: context))
        } else if let controller = context.sharedContext.makeSGPayWallController(context: context) {
            present(controller)
        } else {
            present(context.sharedContext.makeSGUpdateIOSController())
        }
    case .hiddenChats:
        ayuGramHiddenChatsMenu(context: context, present: present)
    case .spotify:
        ayuGramSpotifySettingsMenu(context: context, showPlayer: true, present: present)
    case .sensitiveContent:
        let locale = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
        let _ = (contentSettingsConfiguration(network: context.account.network)
        |> deliverOnMainQueue).startStandalone(next: { config in
            guard config.canAdjustSensitiveContent else {
                ayuHiddenSettingsToast(context: context, text: i18n("Ayu.SensitiveContentUnavailable", locale), present: present)
                return
            }
            let nextValue = !config.sensitiveContentEnabled
            let _ = (updateRemoteContentSettingsConfiguration(postbox: context.account.postbox, network: context.account.network, sensitiveContentEnabled: nextValue)
            |> deliverOnMainQueue).startStandalone(completed: {
                ayuHiddenSettingsToast(context: context, text: i18n(nextValue ? "Ayu.SensitiveContentEnabled" : "Ayu.SensitiveContentDisabled", locale), present: present)
            })
        })
    case .deepLinks:
        push(ayuGramDeepLinksController(context: context))
    case .effects:
        push(ayuGramEffectsController(context: context))
    case .profileDesigner:
        ayuGramOpenProfileDesigner(context: context, push: push, present: present)
    case .expand:
        // Handled by the owning list controller.
        return
    case let .page(page):
        push(ayuGramSettingsScreen(context: context, page: page))
    case .history:
        push(ayuGramDeletedChatsController(context: context, keptMessages: true))
    case .appearance:
        if let controller = ayuGramAppearanceEntryController(context: context) {
            push(controller)
        }
    case .profileExtras:
        push(ayuGramProfileExtrasController(context: context))
    case .plugins:
        push(ayuGramPluginsController(context: context))
    case .larpStars:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        present(promptController(context: context, text: i18n("Ayu.LarpStarsInfo", data.strings.baseLanguageCode), value: AyuGramLarpBalance.stars.map { "\($0)" } ?? "", placeholder: "1000000", characterLimit: 15, apply: { value in
            if let value {
                AyuGramLarpBalance.stars = AyuGramLarpBalance.parseStars(value)
                NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
            }
        }))
    case .larpTon:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        present(promptController(context: context, text: i18n("Ayu.LarpTonInfo", data.strings.baseLanguageCode), value: AyuGramLarpBalance.tonNano.map { AyuGramLarpBalance.formatTon($0) } ?? "", placeholder: "12.5", characterLimit: 20, apply: { value in
            if let value {
                AyuGramLarpBalance.tonNano = AyuGramLarpBalance.parseTon(value)
                NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
            }
        }))
    case .update, .checkUpdates, .channel:
        ayuGramOpenLink(context: context, url: AyuGramUpdates.channelURL)
    case .donate:
        push(ayuGramDonateController(context: context))
    case .developer:
        ayuGramOpenDeveloper(context: context)
    case .sessionLog:
        guard let path = AyuGramSessionLog.path, !AyuGramSessionLog.read().isEmpty, let window = context.sharedContext.mainWindow else {
            let data = context.sharedContext.currentPresentationData.with { $0 }
            present(textAlertController(context: context, title: nil, text: i18n("Ayu.SessionLogEmpty", data.strings.baseLanguageCode), actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
            return
        }
        var items: [Any] = [URL(fileURLWithPath: path)]
        if let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first, let files = try? FileManager.default.contentsOfDirectory(at: library.appendingPathComponent("ayu-diagnostics", isDirectory: true), includingPropertiesForKeys: nil) {
            items.append(contentsOf: files.filter { $0.pathExtension == "json" }.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).prefix(12).map { $0 as Any })
        }
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let view = window.viewController?.view {
            activity.popoverPresentationController?.sourceView = view
            activity.popoverPresentationController?.sourceRect = CGRect(origin: CGPoint(x: view.bounds.midX, y: view.bounds.midY), size: CGSize(width: 1.0, height: 1.0))
        }
        window.presentNative(activity)
    case .buildInfo:
        present(ayuGramBuildInfoAlert(context: context))
    case .ghostExceptions:
        push(ayuGramGhostExceptionsController(context: context))
    case .sendingSettings:
        push(ayuGramSendingSettingsController(context: context))
    case .panels:
        push(ayuGramPanelsController(context: context))
    case .editSchedule:
        skygramEditSchedule(context: context, present: present)
    case .skygramProfiles:
        if SkygramSettingsProfiles.enabled { skygramSettingsProfiles(context: context, present: present) }
    case .weatherCity:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let title = ru ? "Город для прогноза" : "Forecast city"
        present(promptController(context: context, text: title, subtitle: ru ? "Название города отправляется в Open-Meteo. Геолокация не нужна." : "The city name is sent to Open-Meteo. No GPS required.", value: SkygramWidgetsSettings.city.name, placeholder: title, characterLimit: 80, apply: { input in
            guard let query = input?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty,
                  var url = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search") else { return }
            url.queryItems = [URLQueryItem(name: "name", value: query), URLQueryItem(name: "language", value: ru ? "ru" : "en"), URLQueryItem(name: "count", value: "6")]
            guard let endpoint = url.url else { return }
            URLSession.shared.dataTask(with: endpoint) { bytes, _, _ in
                struct Matches: Decodable { let results: [SkygramWidgetsSettings.City]? }
                let result = bytes.flatMap { try? JSONDecoder().decode(Matches.self, from: $0) }
                let cities = result?.results?.filter { $0.valid } ?? []
                DispatchQueue.main.async {
                    let sheet = ActionSheetController(presentationData: data)
                    var choices: [ActionSheetItem] = cities.map { city in
                        let label = [city.name, city.admin1, city.country].compactMap { $0 }.joined(separator: ", ")
                        return ActionSheetButtonItem(title: label, color: .accent, action: { [weak sheet] in
                            sheet?.dismissAnimated()
                            SkygramWidgetsSettings.city = city
                        })
                    }
                    if choices.isEmpty {
                        choices.append(ActionSheetTextItem(title: result == nil ? (ru ? "Ошибка соединения" : "Connection failed") : (ru ? "Город не найден" : "City not found")))
                    }
                    sheet.setItemGroups([ActionSheetItemGroup(items: choices), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])])
                    present(sheet)
                }
            }.resume()
        }))
    case .typingStyle:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let sheet = ActionSheetController(presentationData: data)
        let items: [ActionSheetItem] = SkygramTypingAnimation.Style.allCases.map { style in
            ActionSheetButtonItem(title: (style == SkygramTypingAnimation.style ? "✓ " : "") + style.title(data.strings.baseLanguageCode.hasPrefix("ru")), color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                SkygramTypingAnimation.style = style
                NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
            })
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])])
        present(sheet)
    case .wrappedReport:
        if SkygramChatFeature.wrapped.enabled { push(SkygramWrappedController(context: context)) }
    case .accountArchive:
        skygramAccountArchive(context: context, present: present)
    case .exportSettings:
        ayuGramExportSettings(context: context, present: present)
    case .importSettings:
        ayuGramImportSettings(context: context, present: present)
    case .reportScam:
        present(ayuGramScamReportPrompt(context: context, completion: {}))
    case .importChat:
        ayuGramImportChat(context: context)
    case .searchEngine:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let sheet = ActionSheetController(presentationData: data)
        let current = Int(AyuGramSettings.shared.extra.searchEngine)
        var items: [ActionSheetItem] = []
        for (index, engine) in AyuGramSearchEngine.all.enumerated() {
            items.append(ActionSheetButtonItem(title: (index == current ? "✓ " : "") + engine.title, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                AyuGramSettings.shared.updateExtra { $0.searchEngine = Int32(index) }
            }))
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        present(sheet)
    case .assistantPlacement:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let settings = AyuGramSettings.shared
        let current = AssistantListPlacement(button: settings.extra.assistantBubble, row: NortGramAssistantPreferences.showRow)
        let sheet = ActionSheetController(presentationData: data)
        let items: [ActionSheetItem] = AssistantListPlacement.allCases.map { choice in
            let mark = choice == current ? "✓ " : ""
            return ActionSheetButtonItem(title: mark + choice.title(locale), color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                if settings.extra.assistantBubble != choice.showsButton {
                    settings.updateExtra { $0.assistantBubble = choice.showsButton }
                }
                if NortGramAssistantPreferences.showRow != choice.showsRow {
                    NortGramAssistantPreferences.showRow = choice.showsRow
                }
            })
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        present(sheet)
    case .assistantThreshold:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let sheet = ActionSheetController(presentationData: data)
        let items: [ActionSheetItem] = NortGramAssistantPreferences.thresholds.map { length in
            let suffix = data.strings.baseLanguageCode.hasPrefix("ru") ? " символов" : " characters"
            let mark = length == NortGramAssistantPreferences.threshold ? "✓ " : ""
            return ActionSheetButtonItem(title: mark + String(length) + suffix, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                NortGramAssistantPreferences.threshold = length
            })
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in sheet?.dismissAnimated() })])])
        present(sheet)
    case .assistant:
        push(ayuGramAssistantController(context: context))
    case .aiProvider:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let sheet = ActionSheetController(presentationData: data)
        let current = AyuGramAssistantConfig.providerIndex
        var items: [ActionSheetItem] = []
        for (index, provider) in AyuGramAssistantProvider.all.enumerated() {
            items.append(ActionSheetButtonItem(title: (index == current ? "✓ " : "") + provider.title, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                AyuGramAssistantConfig.providerIndex = index
            }))
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        present(sheet)
    case .aiConnections:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let ru = locale.hasPrefix("ru")
        let config = AyuGramAssistantConfig.current
        let connections = NortGramAIConnections.all(providerID: config.provider.id)
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = []
        for connection in connections {
            let selected = config.connection?.id == connection.id
            items.append(ActionSheetButtonItem(title: (selected ? "✓ " : "") + connection.name, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                NortGramAIConnections.select(connection)
                NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
            }))
        }
        items.append(ActionSheetButtonItem(title: ru ? "Добавить аккаунт" : "Add account", color: .accent, action: { [weak sheet] in
            sheet?.dismissAnimated()
            present(promptController(context: context, text: ru ? "Название подключения" : "Connection name", subtitle: ru ? "Например: рабочий аккаунт" : "For example: work account", value: nil, placeholder: config.provider.title, characterLimit: 48, apply: { name in
                guard let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                present(securePromptController(context: context, text: (ru ? "Ключ API для " : "API key for ") + config.provider.title, subtitle: config.provider.accountURL ?? config.provider.endpoint, placeholder: config.provider.keyHint.isEmpty ? "API key" : config.provider.keyHint, characterLimit: 4096, apply: { secret in
                    guard let secret, !secret.isEmpty, ayuGramAssistantClean(secret) == secret else {
                        ayuHiddenSettingsToast(context: context, text: ru ? "Проверьте символы в ключе." : "Invalid key characters.", present: present)
                        return
                    }
                    guard let connection = NortGramAIConnections.add(providerID: config.provider.id, name: name, secret: secret) else {
                        ayuHiddenSettingsToast(context: context, text: ru ? "Не удалось сохранить подключение." : "Could not save the connection.", present: present)
                        return
                    }
                    NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
                    ayuHiddenSettingsToast(context: context, text: (ru ? "Подключено как " : "Connected as ") + connection.name, present: present)
                }))
            }))
        }))
        if !connections.isEmpty {
            items.append(ActionSheetButtonItem(title: ru ? "Удалить выбранное подключение" : "Remove selected connection", color: .destructive, action: { [weak sheet] in
                sheet?.dismissAnimated()
                guard let connection = config.connection else { return }
                present(textAlertController(context: context, title: ru ? "Удалить подключение?" : "Remove connection?", text: connection.name, actions: [
                    TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
                    TextAlertAction(type: .destructiveAction, title: data.strings.Common_Delete, action: {
                        NortGramAIConnections.remove(connection)
                        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
                    })
                ]))
            }))
        }
        if let accountURL = config.provider.accountURL {
            items.append(ActionSheetButtonItem(title: ru ? "Открыть страницу ключей" : "Open API key page", color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                ayuGramOpenLink(context: context, url: accountURL)
            }))
        }
        items.append(ActionSheetTextItem(title: ru ? "Официальный вход ChatGPT, Claude и DeepSeek не выдаёт сторонним приложениям доступ к их веб-сессиям. NortGram использует официальный API-ключ провайдера и хранит его только в Keychain." : "Official ChatGPT, Claude and DeepSeek sign-in does not grant third-party apps access to web sessions. NortGram uses the provider API key and keeps it only in the Keychain."))
        items.append(ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() }))
        sheet.setItemGroups([ActionSheetItemGroup(items: items)])
        present(sheet)
    case .aiAdd:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        present(promptController(context: context, text: ru ? "Свой провайдер ИИ" : "Custom AI provider", subtitle: ru ? "Укажите доверенный HTTPS-адрес совместимого с OpenAI API без ключа. Например, https://example.com/v1. После добавления выберите модель и введите ключ отдельно." : "Enter a trusted OpenAI-compatible HTTPS base URL without a key, e.g. https://example.com/v1. Set the model and key separately.", value: nil, placeholder: "https://example.com/v1", characterLimit: 512, apply: { value in
            guard let value else { return }
            if !AyuGramAssistantProvider.add(value) {
                ayuHiddenSettingsToast(context: context, text: ru ? "Проверьте HTTPS-адрес. Уберите логин, параметры и фрагмент ссылки." : "Check the HTTPS URL. Remove credentials, query and fragment.", present: present)
            } else if AyuGramAssistantConfig.current.model.isEmpty {
                ayuScreenOpenLink(context: context, link: .aiModel, push: push, present: present)
            }
        }))
    case .aiKey:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let config = AyuGramAssistantConfig.current
        present(securePromptController(context: context, text: i18n("Ayu.AIKey", locale), subtitle: config.provider.id == "gigachat" ? (locale.hasPrefix("ru") ? "Ключ авторизации GigaChat для физических лиц (GIGACHAT_API_PERS)" : "GigaChat personal authorization key (GIGACHAT_API_PERS)") : config.provider.endpoint, placeholder: config.provider.keyHint.isEmpty ? "API key" : config.provider.keyHint, characterLimit: 1024, apply: { value in
            guard var key = value?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return }
            if config.provider.id == "gigachat" && key.lowercased().hasPrefix("basic ") { key = String(key.dropFirst(6)).trimmingCharacters(in: .whitespaces) }
            if key.lowercased().hasPrefix("bearer ") { key = String(key.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
            let ru = locale.hasPrefix("ru")
            guard !key.isEmpty, ayuGramAssistantClean(key) == key else {
                ayuHiddenSettingsToast(context: context, text: ru ? "Проверьте символы в ключе." : "Invalid key characters.", present: present)
                return
            }
            let candidate = AyuGramAssistantConfig(provider: config.provider, key: key, model: config.model, connection: config.connection)
            func save(_ error: String?) {
                guard config.provider.id == AyuGramAssistantConfig.current.provider.id, config.key == AyuGramAssistantConfig.current.key else { return }
                if let error {
                    ayuHiddenSettingsToast(context: context, text: error, present: present)
                } else {
                    let saved: Bool
                    if let connection = config.connection {
                        saved = NortGramAIConnections.updateSecret(key, for: connection)
                    } else {
                        saved = config.setKey(key)
                    }
                    if !saved {
                        ayuHiddenSettingsToast(context: context, text: ru ? "Не удалось сохранить ключ." : "Could not save key.", present: present)
                    } else {
                        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
                        ayuHiddenSettingsToast(context: context, text: ru ? "Ключ проверен и сохранён." : "Key verified and saved.", present: present)
                    }
                }
            }
            if candidate.model.isEmpty || candidate.provider.id == "gigachat", let url = SkygramAIModel.catalogURL(for: candidate.provider.endpoint) {
                skygramAIModelsTask(config: candidate, url: url, locale: locale) { _, error in save(error) }
            } else {
                skygramTestAI(candidate, locale: locale, completion: save)
            }
        }))
    case .aiRemove, .aiDeleteKey:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let config = AyuGramAssistantConfig.current
        let remove = link == .aiRemove
        guard !remove || config.provider.isCustom else { return }
        let title = remove ? (ru ? "Удалить провайдера и ключ?" : "Remove provider and key?") : (ru ? "Удалить API-ключ?" : "Delete API key?")
        let detail = config.provider.endpoint + (remove ? (ru ? "\nБудет выбран Pollinations." : "\nPollinations will be selected.") : "")
        present(textAlertController(context: context, title: title, text: detail, actions: [
            TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: data.strings.Common_Delete, action: {
                let success: Bool
                if remove {
                    success = config.provider.remove()
                } else if let connection = config.connection {
                    success = NortGramAIConnections.removeSecret(for: connection)
                    if success { NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil) }
                } else {
                    success = config.setKey("")
                }
                if !success { ayuHiddenSettingsToast(context: context, text: ru ? "Не удалось удалить ключ." : "Could not delete the key.", present: present) }
            })
        ]))
    case .aiTest:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let ru = locale.hasPrefix("ru")
        let config = AyuGramAssistantConfig.current
        if let failure = config.configurationError(locale) {
            ayuHiddenSettingsToast(context: context, text: failure, present: present)
            return
        }
        let detail = config.provider.endpoint + "\n" + config.model + (ru ? "\nОтправится только «Reply OK». Провайдер может списать плату за запрос." : "\nOnly “Reply OK” will be sent. Your provider may charge for this request.")
        present(textAlertController(context: context, title: ru ? "Проверить подключение?" : "Test connection?", text: detail, actions: [
            TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .defaultAction, title: ru ? "Проверить" : "Test", action: {
                ayuHiddenSettingsToast(context: context, text: ru ? "Проверяю подключение…" : "Testing connection…", present: present)
                skygramTestAI(config, locale: locale) { failure in
                    ayuHiddenSettingsToast(context: context, text: config.provider.title + " · " + (failure ?? (ru ? "Модель ответила" : "Model responded")), present: present)
                }
            })
        ]))
    case .aiLanguage:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        present(promptController(context: context, text: i18n("Ayu.AILanguageInfo", data.strings.baseLanguageCode), value: AyuGramAssistantPreferences.language, placeholder: "English", characterLimit: 40, apply: { value in
            if let value {
                AyuGramAssistantPreferences.language = value
            }
        }))
    case .aiStyle:
        push(ayuGramWritingStyleController(context: context))
    case .aiPersona:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        present(promptController(context: context, text: i18n("Ayu.AIPersonaInfo", data.strings.baseLanguageCode), value: AyuGramAssistantPreferences.persona, placeholder: i18n("Ayu.AIPersonaHint", data.strings.baseLanguageCode), characterLimit: 600, apply: { value in
            if let value {
                AyuGramAssistantPreferences.persona = value
            }
        }))
    case .aiChatPrefix:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        present(promptController(context: context, text: i18n("Ayu.AIChatPrefixInfo", data.strings.baseLanguageCode), value: AyuGramAIStreamSettings.chatCommandPrefix, placeholder: ".ai", characterLimit: 16, apply: { value in
            if let value {
                AyuGramAIStreamSettings.chatCommandPrefix = value
            }
        }))
    case .aiTypingSpeed:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let sheet = ActionSheetController(presentationData: data)
        let current = AyuGramAIStreamSettings.typingSpeed
        var items: [ActionSheetItem] = []
        for (index, key) in ["Ayu.AITypingSpeedFast", "Ayu.AITypingSpeedNormal", "Ayu.AITypingSpeedSlow"].enumerated() {
            let value = Int32(index)
            items.append(ActionSheetButtonItem(title: (value == current ? "✓ " : "") + i18n(key, locale), color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                AyuGramAIStreamSettings.typingSpeed = value
            }))
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        present(sheet)
    case .supporter:
        push(ayuGramSupporterController(context: context))
    case .video:
        push(ayuGramVideoSettingsController(context: context))
    case .readAllMessages:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        present(textAlertController(context: context, title: i18n("Ayu.ReadAll.ConfirmTitle", locale), text: i18n("Ayu.ReadAll.ConfirmText", locale), actions: [
            TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: i18n("Ayu.ReadAll.Confirm", locale), action: {
                ayuHiddenSettingsToast(context: context, text: i18n("Ayu.ReadAll.Progress", locale), present: present)
                let _ = (context.engine.messages.ayuGramReadAllMessagesOnServer()
                |> deliverOnMainQueue).startStandalone(next: { count in
                    ayuHiddenSettingsToast(context: context, text: i18n("Ayu.ReadAll.Done", locale, "\(count)"), present: present)
                })
            })
        ]))
    case .aiModels:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let ru = locale.hasPrefix("ru")
        let config = AyuGramAssistantConfig.current
        guard let url = SkygramAIModel.catalogURL(for: config.provider.endpoint) else { return }
        if config.provider.needsKey && config.key.isEmpty && config.provider.id != "openrouter" {
            ayuScreenOpenLink(context: context, link: .aiKey, push: push, present: present)
            return
        }
        let providerID = config.provider.id
        let selected = config.model
        var cancelled = false
        var request: Task<Void, Never>?
        let progress = OverlayStatusController(theme: data.theme, type: .loading(cancelled: {
            cancelled = true
            request?.cancel()
        }))
        present(progress)
        request = skygramAIModelsTask(config: config, url: url, locale: locale) { models, failure in
            request = nil
            progress.dismiss()
            guard !cancelled, AyuGramAssistantConfig.current.provider.id == providerID, AyuGramAssistantConfig.current.connection?.id == config.connection?.id else { return }
            if let failure {
                ayuHiddenSettingsToast(context: context, text: failure, present: present)
                return
            }
            weak var picker: ViewController?
            var options = models
            if providerID == "nortgram" && !models.contains(where: { $0.id == "nortgram" }) {
                options.insert(SkygramAIModel(id: "nortgram", name: ru ? "Автоматически" : "Automatic"), at: 0)
            }
            var rows = options.map { model in
                SkygramListRow(title: (model.id == selected ? "✓ " : "") + model.name, detail: model.detail(providerID: providerID, russian: ru), keywords: model.id, open: {
                    let current = AyuGramAssistantConfig.current
                    if current.provider.id == providerID && current.connection?.id == config.connection?.id { current.setModel(model.id) }
                    picker?.dismiss()
                })
            }
            rows.append(SkygramListRow(title: ru ? "Сменить провайдера" : "Change provider", detail: config.provider.title, open: {
                picker?.dismiss()
                ayuScreenOpenLink(context: context, link: .aiProvider, push: push, present: present)
            }))
            if providerID != "nortgram" {
                rows.append(SkygramListRow(title: ru ? "Ввести ID модели" : "Enter model ID", open: {
                    guard AyuGramAssistantConfig.current.provider.id == providerID else { return }
                    picker?.dismiss()
                    ayuScreenOpenLink(context: context, link: .aiModel, push: push, present: present)
                }))
            }
            let empty = ru ? "Модели не найдены" : "No models found"
            let screen = skygramSearchList(context: context, title: ru ? "Доступные модели" : "Available models", placeholder: ru ? "Название или ID модели" : "Model name or ID", rows: rows, empty: empty, noResults: empty, matches: skygramSearchMatches)
            picker = screen
            push(screen)
        }
    case .aiModel:
        if AyuGramAssistantConfig.current.provider.id == "nortgram" {
            ayuScreenOpenLink(context: context, link: .aiModels, push: push, present: present)
            return
        }
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let config = AyuGramAssistantConfig.current
        present(promptController(context: context, text: i18n("Ayu.AIModel", data.strings.baseLanguageCode) + " · " + config.provider.title, value: config.model, placeholder: config.provider.isCustom ? "model-id" : config.provider.model, characterLimit: 200, apply: { value in
            if let value {
                config.setModel(value.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }))
    case .silentSending:
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let sheet = ActionSheetController(presentationData: data)
        let current = AyuGramSettings.shared.extra.silentSending
        var items: [ActionSheetItem] = []
        for (index, key) in ["Ayu.SilentNever", "Ayu.SilentInGhost", "Ayu.SilentAlways"].enumerated() {
            let value = Int32(index)
            items.append(ActionSheetButtonItem(title: (value == current ? "✓ " : "") + i18n(key, locale), color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                AyuGramSettings.shared.updateExtra { $0.silentSending = value }
            }))
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        present(sheet)
    }
}

/// Redesigned AyuGram settings: summary card, grouped Ghost Mode controls,
/// behaviour, content protection, history and client options with icons.
public func ayuGramSettingsScreen(context: AccountContext) -> ViewController {
    return ayuGramSettingsScreen(context: context, page: .main)
}

func skygramIslandSettingsController(context: AccountContext) -> ViewController {
    return ayuGramSettingsScreen(context: context, page: .island)
}

func skygramAISettingsController(context: AccountContext) -> ViewController {
    return ayuGramSettingsScreen(context: context, page: .ai, searchID: 680)
}

private func skygramSearchGroups(context: AccountContext, data: PresentationData) -> [(String, [SkygramSearchRow])] {
    let ru = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
    return [
        (ru ? "Дополнительно" : "Additional", skygramAdditionalSearch(context: context, data: data)),
        (ru ? "Информация" : "Information", skygramInformationSearch(data: data)),
        (ru ? "Камера" : "Camera", skygramVideoSearch(data: data)),
        (ru ? "Отправка" : "Sending", skygramSendingSearch(data: data, accountPeerId: context.account.peerId.toInt64())),
        (ru ? "Панели" : "Panels", skygramPanelsSearch(data: data)),
        (ru ? "Стиль" : "Style", skygramStyleSearch(data: data)),
        ("Liquid Glass", skygramGlassSearch(data: data)),
        (ru ? "Эффекты" : "Effects", skygramEffectsSearch(data: data))
    ]
}

// Only expose destinations, never action links (export, reset, credentials, etc.).
struct NortGramAssistantSetting {
    let title: String
    let current: Bool?
    let open: (AccountContext) -> ViewController
    let apply: ((AccountContext, Bool) -> Bool)?

    static func find(_ query: String, context: AccountContext, togglesOnly: Bool) -> [Self] {
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let settings = AyuGramSettings.shared
        let account = context.account.id.int64
        let entries = ayuScreenAllEntries(account: account, data: data, privacy: settings.storedSnapshot, extra: settings.extra, client: settings.client, hasAppearance: ayuGramHasAppearanceEntry, update: nil)
        var exact: [Self] = []
        var matches: [Self] = []
        for entry in entries {
            guard case let .toggle(id, _, key, _, _, title, _, value, enabled) = entry else { continue }
            let isExact = ([title] + key.assistantAliases).contains { $0.caseInsensitiveCompare(query) == .orderedSame }
            guard isExact || skygramSearchMatches(query, title) else { continue }
            let apply: ((AccountContext, Bool) -> Bool)?
            if enabled && key.assistantWritable {
                apply = { context, desired in
                    guard context.account.id.int64 == account else { return false }
                    func read() -> Bool? {
                        let fresh = ayuScreenAllEntries(account: account, data: context.sharedContext.currentPresentationData.with { $0 }, privacy: settings.storedSnapshot, extra: settings.extra, client: settings.client, hasAppearance: ayuGramHasAppearanceEntry, update: nil)
                        for entry in fresh {
                            if case let .toggle(index, _, candidate, _, _, name, _, current, true) = entry, index == id, candidate == key, name == title { return current }
                        }
                        return nil
                    }
                    guard read() == value else { return false }
                    ayuScreenApplyToggle(context: context, key: key, value: desired, present: { _ in })
                    return read() == desired
                }
            } else { apply = nil }
            let result = Self(title: title, current: value, open: { context in
                let destination = ayuScreenTarget(for: key, context: context)
                return ayuGramSettingsScreen(context: context, page: destination.page, searchID: destination.id)
            }, apply: apply)
            if isExact { exact.append(result) } else { matches.append(result) }
        }
        if !togglesOnly {
            for (group, rows) in skygramSearchGroups(context: context, data: data) {
                for row in rows where skygramSearchMatches(query, row.title + " " + row.detail) {
                    let result = Self(title: group + " › " + row.title, current: nil, open: row.controller, apply: nil)
                    if row.title.caseInsensitiveCompare(query) == .orderedSame { exact.append(result) } else { matches.append(result) }
                }
            }
        }
        return exact.isEmpty ? matches : exact
    }
}

private extension AyuScreenToggle {
    var assistantWritable: Bool {
        switch self {
        case .assistantRow, .assistantTab, .assistantSearch, .musicTab, .musicIsland, .legacyPlayer, .lyricsRomanization, .musicLinkCards, .showSeconds, .customSwipes,
             .shortcuts, .snippetSuggestions, .typingAnimation, .styledSurface(_), .disableLiquidGlass, .profileV2, .chatListV2,
             .widgetMaster, .widgetClock, .widgetCalendar, .widgetWind, .widgetRain, .widgetMusic, .hideWidgets, .lightCharts,
             .folderTabs, .folderShortcut, .cancelSendButton, .dimDeleted, .hideDeletedBots, .streaks, .cap60, .thermalAdaptive,
             .chatFeature(.miniAuthors), .chatFeature(.chatSnow), .chatFeature(.roundSlider), .chatFeature(.roundFlip),
             .chatFeature(.titlePortrait), .chatFeature(.voiceSequence), .chatFeature(.timedSpeech), .chatFeature(.smartFolders): return true
        default: return false
        }
    }

    var assistantAliases: [String] {
        switch self {
        case .chatFeature(.chatSnow): return ["снег", "снег в чатах", "snow in chats"]
        case .chatFeature(.miniAuthors): return ["мини-аватарки", "мини аватарки", "mini avatars"]
        case .chatFeature(.roundSlider): return ["зум в кружках", "round video zoom"]
        case .showSeconds: return ["секунды", "точное время", "секунды в сообщениях", "seconds"]
        case .assistantRow: return ["ии в чатах", "ии в списке чатов", "ai in chats"]
        case .assistantTab: return ["вкладку ии", "вкладку ai", "ai tab"]
        case .assistantSearch: return ["ии в поиске", "ai в поиске", "ai in search"]
        case .musicTab: return ["вкладку музыки", "вкладку музыка", "music tab"]
        case .customSwipes: return ["быстрые свайпы", "quick swipes"]
        case .typingAnimation: return ["анимацию печатания", "typing animation"]
        case .widgetMaster: return ["виджеты", "виджеты в поиске", "search widgets"]
        case .streaks: return ["огоньки", "streaks"]
        case .ghost: return ["режим призрака", "ghost mode"]
        default: return []
        }
    }
}

private func skygramSearchSettings(context: AccountContext, push: @escaping (ViewController) -> Void, open: @escaping (AyuScreenLink) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let locale = data.strings.baseLanguageCode
    let settings = AyuGramSettings.shared
    let entries = ayuScreenAllEntries(account: context.account.id.int64, data: data, privacy: settings.storedSnapshot, extra: settings.extra, client: settings.client, hasAppearance: ayuGramHasAppearanceEntry, update: AyuGramUpdates.shared.availableUpdate)
    var matches: [SkygramListRow] = []
    var headings: [ItemListSectionId: String] = [:]
    for entry in ayuMenuRows(entries, locale: locale) {
        if case let .header(_, _, text) = entry {
            headings[entry.section] = text
            continue
        }
        let title: String
        let destination: AyuScreenLink
        let searchText: String
        switch entry {
        case let .toggle(_, section, _, _, _, name, subtitle, _, _):
            title = name
            searchText = name + " " + (subtitle ?? "")
            guard let page = AyuScreenPage.subpages.first(where: { $0.sections.contains(section) }) else { continue }
            destination = .page(AyuGramLegacySettingsLayout.isEnabled ? .main : page)
        case let .rule(_, _, _, _, name, subtitle, _, _):
            title = name
            searchText = name + " " + subtitle
            destination = .page(AyuGramLegacySettingsLayout.isEnabled ? .main : .power)
        case let .link(_, _, link, _, _, name, _):
            title = name
            switch link {
            case .assistantPlacement:
                searchText = [i18n("Ayu.AIBubble", locale), AssistantListPlacement.button.title(locale), AssistantListPlacement.row.title(locale), "NortGram AI"].joined(separator: " ")
            case .page(.island): searchText = "остров уведомления динамик айленд notifications"
            case .page(.client): searchText = "клиент дополнительные настройки перенос резервная копия client preferences backup"
            case .page(.media), .camera: searchText = "видео кружки фото микрофон video camera microphone"
            case .page(.network): searchText = "прокси кэш кеш батарея proxy cache battery"
            case .information: searchText = "информация ID дата регистрации information"
            case .wrappedReport: searchText = "wrapped статистика"
            case .quickSwipes: searchText = "быстрые свайпы ответить quick swipes reply"
            case .accountArchive: searchText = "архив все чаты контакты сессии archive chats contacts sessions"
            default: searchText = ""
            }
            destination = link
        default:
            continue
        }
        let section = AyuScreenPage.subpages.first { page in page.sections.contains { $0.rawValue == entry.section } }
        let pageTitle = section.map { i18n($0.titleKey, locale) }
        let heading = headings[entry.section]
        let group = [pageTitle, heading == pageTitle ? nil : heading].compactMap { $0 }.joined(separator: " › ")
        matches.append(SkygramListRow(title: title, detail: group, keywords: searchText, open: {
            if case let .page(page) = destination {
                let screen = ayuGramSettingsScreen(context: context, page: page, searchID: page.sections.contains { $0.rawValue == entry.section } ? entry.stableId : nil)
                push(screen)
            } else {
                open(destination)
            }
        }))
    }
    let groups = skygramSearchGroups(context: context, data: data)
    for (group, rows) in groups {
        for row in rows {
            matches.append(SkygramListRow(title: row.title, detail: group, keywords: row.detail, open: {
                push(row.controller(context))
            }))
        }
    }
    let empty = i18n("Skygram.SettingsSearch.Empty", locale)
    push(skygramSearchList(context: context, title: i18n("Skygram.SettingsSearch.Title", locale), placeholder: i18n("Skygram.SettingsSearch.Placeholder", locale), rows: matches, empty: empty, noResults: empty, matches: skygramSearchMatches))
}

public func nortGramProxyOptions(context: AccountContext) -> ViewController {
    return ayuGramSettingsScreen(context: context, page: .proxy)
}

func nortGramLegacyStyle(context: AccountContext, enabled: Bool, present: @escaping (ViewController) -> Void) {
    ayuScreenApplyToggle(context: context, key: .disableLiquidGlass, value: enabled, present: present)
}

func nortGramAssistantSettingsPage(_ page: NortGramTelegramCommand.Page, context: AccountContext) -> ViewController? {
    let target: AyuScreenPage
    switch page {
    case .widgets: target = .widgets
    case .musicSettings: target = .music
    case .local: target = .local
    case .interface, .maps: target = .appearance
    case .power: target = .power
    case .security: target = .security
    case .support: target = .support
    default: return nil
    }
    return ayuGramSettingsScreen(context: context, page: target, searchID: page == .maps ? 1105 : nil)
}

private func ayuGramSettingsScreen(context: AccountContext, page: AyuScreenPage, searchID: Int? = nil) -> ViewController {
    var pushController: ((ViewController) -> Void)?
    var presentController: ((ViewController) -> Void)?
    var expansion: [AyuScreenSection: Bool] = [:]
    let expansionState = ValuePromise(expansion, ignoreRepeated: true)
    let changes = Signal<Int, NoError> { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: AyuGramSettings.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        let updatesObserver = NotificationCenter.default.addObserver(forName: AyuGramUpdates.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        let securityObserver = NotificationCenter.default.addObserver(forName: AyuGramSecurity.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        let proxyObserver = NotificationCenter.default.addObserver(forName: SkygramAutoProxySettings.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        let proxyConditionsObserver = NotificationCenter.default.addObserver(forName: SkygramProxyConditions.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        let swipeObserver = NotificationCenter.default.addObserver(forName: SkygramSwipeSettings.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        let cacheCleanupObserver = NotificationCenter.default.addObserver(forName: SkygramCacheCleanupSettings.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        let spamFilterObserver = NotificationCenter.default.addObserver(forName: SkygramSpamFilter.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        let designObserver = NotificationCenter.default.addObserver(forName: DesignStyle.didChange, object: nil, queue: .main) { _ in subscriber.putNext(0) }
        let widgetsObserver = NotificationCenter.default.addObserver(forName: SkygramWidgetsSettings.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
            NotificationCenter.default.removeObserver(updatesObserver)
            NotificationCenter.default.removeObserver(securityObserver)
            NotificationCenter.default.removeObserver(proxyObserver)
            NotificationCenter.default.removeObserver(proxyConditionsObserver)
            NotificationCenter.default.removeObserver(swipeObserver)
            NotificationCenter.default.removeObserver(cacheCleanupObserver)
            NotificationCenter.default.removeObserver(spamFilterObserver)
            NotificationCenter.default.removeObserver(designObserver)
            NotificationCenter.default.removeObserver(widgetsObserver)
        }
    }
    let arguments = AyuScreenArguments(favorite: { key, title in
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let ru = data.strings.baseLanguageCode.lowercased().hasPrefix("ru")
        let account = context.account.id.int64
        let favorites = SkygramFavoriteSettings(account: account)
        let pinned = favorites.keys.contains(key)
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: title)]
        let action = pinned ? (ru ? "Убрать из избранного" : "Remove from Favorites") : (ru ? "Добавить в избранное" : "Add to Favorites")
        if pinned || favorites.keys.count < 48 {
            items.append(ActionSheetButtonItem(title: action, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                var latest = SkygramFavoriteSettings(account: account)
                latest.set(key, pinned: !pinned)
                NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
            }))
        } else {
            items.append(ActionSheetTextItem(title: ru ? "В избранном уже 48 настроек. Сначала уберите одну." : "Favorites is full (48). Remove a setting first."))
        }
        if favorites.keys.count > 1 {
            items.append(ActionSheetButtonItem(title: ru ? "Очистить избранное…" : "Clear Favorites…", color: .destructive, action: { [weak sheet] in
                sheet?.dismissAnimated()
                let confirm = ActionSheetController(presentationData: data)
                confirm.setItemGroups([ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: ru ? "Убрать все настройки из избранного" : "Remove all settings from Favorites", color: .destructive, action: { [weak confirm] in
                        confirm?.dismissAnimated()
                        favorites.clear()
                        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
                    })
                ]), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak confirm] in confirm?.dismissAnimated() })])])
                presentController?(confirm)
            }))
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])])
        presentController?(sheet)
    }, toggle: { key, value in
        ayuScreenApplyToggle(context: context, key: key, value: value, present: { presentController?($0) })
    }, open: { link in
        if case let .expand(group, isOpen) = link {
            expansion[group] = !isOpen
            expansionState.set(expansion)
            return
        }
        ayuScreenOpenLink(context: context, link: link, push: { pushController?($0) }, present: { presentController?($0) })
    }, rule: { rule, value in
        var config = AyuGramPower.rule(rule)
        config.enabled = value
        AyuGramPower.setRule(rule, config)
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    }, configureRule: { rule in
        ayuPresentPowerRuleSheet(context: context, rule: rule, present: { presentController?($0) })
    })
    let hasAppearance = ayuGramHasAppearanceEntry
    let _ = (contentSettingsConfiguration(network: context.account.network)
    |> deliverOnMainQueue).startStandalone(next: { config in
        if AyuGramSettings.shared.extra.sensitiveContent != config.sensitiveContentEnabled {
            AyuGramSettings.shared.updateExtra { $0.sensitiveContent = config.sensitiveContentEnabled }
        }
    })
    let signal = combineLatest(context.sharedContext.presentationData, changes, expansionState.get())
    |> deliverOnMainQueue
    |> map { data, _, expanded -> (ItemListControllerState, (ItemListNodeState, AyuScreenArguments)) in
        let settings = AyuGramSettings.shared
        let rows = ayuScreenEntries(account: context.account.id.int64, page: page, data: data, privacy: settings.storedSnapshot, extra: settings.extra, client: settings.client, hasAppearance: hasAppearance, update: AyuGramUpdates.shared.availableUpdate)
        let entries = page == .main ? rows : compactSettingsRows(rows, expanded: expanded, searchID: searchID, russian: data.strings.baseLanguageCode.lowercased().hasPrefix("ru"))
        let searchButton = ItemListNavigationButton(content: .icon(.search), style: .regular, enabled: true, action: {
            skygramSearchSettings(context: context, push: { pushController?($0) }, open: { link in
                ayuScreenOpenLink(context: context, link: link, push: { pushController?($0) }, present: { presentController?($0) })
            })
        })
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text(page == .main ? "NortGram" : i18n(page.titleKey, data.strings.baseLanguageCode)), leftNavigationButton: nil, rightNavigationButton: searchButton, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, initialScrollToItem: skygramSearchScroll(searchID, ids: entries.map { $0.stableId }), animateChanges: true)
        return (state, (listState, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    pushController = { [weak controller] next in
        if let navigation = controller?.navigationController as? NavigationController {
            navigation.pushViewController(next)
        } else {
            controller?.present(next, in: .window(.root))
        }
    }
    presentController = { [weak controller] next in
        controller?.present(next, in: .window(.root))
    }
    return controller
}

private enum AyuDeepTarget {
    case main
    case geminiKey
    case effects
    case link(AyuScreenLink)
    case deletedChats
    case swiftgram
    case market
    case submitPlugin
    case links
    case spotifyPlayer
}

private let ayuDeepTargets: [(String, AyuDeepTarget, String, Bool)] = [
    ("settings", .main, "NortGram", false),
    ("history", .link(.history), "Ayu.ViewDeleted", false),
    ("deletedchats", .deletedChats, "Ayu.DeepLink.DeletedChats", false),
    ("appearancesettings", .link(.appearance), "Ayu.DeepLink.Appearance", true),
    ("effects", .effects, "Ayu.DeepLink.Effects", true),
    ("profileextras", .link(.profileExtras), "Ayu.ProfileExtras.Title", true),
    ("profiledesigner", .link(.profileDesigner), "Ayu.Designer.Title", true),
    ("spotify", .link(.spotify), "Ayu.Spotify.Title", true),
    ("spotifyplayer", .spotifyPlayer, "Ayu.Spotify.OpenPlayer", true),
    ("plugins", .link(.plugins), "Ayu.Plugins.Title", false),
    ("marketplace", .market, "Ayu.Market.Title", false),
    ("submitplugin", .submitPlugin, "Ayu.Market.Form.Title", false),
    ("assistant", .link(.assistant), "Ayu.Assistant", false),
    ("searchengine", .link(.searchEngine), "Ayu.SearchEngine", false),
    ("aiprovider", .link(.aiProvider), "Ayu.AIProvider", false),
    ("aikey", .link(.aiKey), "Ayu.AIKey", false),
    ("geminikey", .geminiKey, "Ayu.DeepLink.GeminiKey", false),
    ("aimodel", .link(.aiModel), "Ayu.AIModel", false),
    ("ailanguage", .link(.aiLanguage), "Ayu.AILanguage", false),
    ("aipersona", .link(.aiPersona), "Ayu.AIPersona", false),
    ("aistyle", .link(.aiStyle), "Ayu.AIStyle", false),
    ("silentsending", .link(.silentSending), "Ayu.SilentSending", false),
    ("importchat", .link(.importChat), "Ayu.ImportChat", false),
    ("video", .link(.video), "Ayu.Video.Title", false),
    ("larpstars", .link(.larpStars), "Ayu.LarpStars", false),
    ("larpton", .link(.larpTon), "Ayu.LarpTon", false),
    ("buildinfo", .link(.buildInfo), "Ayu.BuildStatus", false),
    ("channel", .link(.channel), "Ayu.SupportChannel", false),
    ("developer", .link(.developer), "Ayu.SupportDeveloper", false),
    ("sessionlog", .link(.sessionLog), "Ayu.SessionLog", false),
    ("exportsettings", .link(.exportSettings), "Ayu.Settings.Export", false),
    ("ghostexceptions", .link(.ghostExceptions), "Ayu.GhostExceptions.Title", false),
    ("sendingsettings", .link(.sendingSettings), "Ayu.Sending.Title", false),
    ("panels", .link(.panels), "Ayu.Panels.Title", false),
    ("readall", .link(.readAllMessages), "Ayu.ReadAll.Title", false),
    ("importsettings", .link(.importSettings), "Ayu.Settings.Import", false),
    ("checkupdates", .link(.checkUpdates), "Ayu.CheckUpdates", false),
    ("swiftgram", .swiftgram, "Skygram.AdditionalSettings", false),
    ("links", .links, "Ayu.DeepLink.Title", false)
]

private let ayuDeepAliases: [String: String] = [
    "nortgram": "settings", "ayugram": "settings", "skygram": "settings", "main": "settings", "appearance": "appearancesettings", "messagehistory": "history",
    "market": "marketplace", "profile": "profileextras", "ai": "assistant", "aisettings": "aiprovider", "settingsai": "aiprovider", "ghostmode": "ghost", "updates": "checkupdates",
    "log": "sessionlog", "build": "buildinfo", "import": "importchat", "badge": "supporter",
    "stars": "larpstars", "ton": "larpton", "videosettings": "video", "sgsettings": "swiftgram",
    "apikey": "aikey", "key": "aikey", "aiapikey": "aikey", "token": "aikey", "groqkey": "aikey", "gemini": "geminikey", "geminiapikey": "geminikey",
    "provider": "aiprovider", "model": "aimodel", "language": "ailanguage", "persona": "aipersona", "style": "aistyle", "search": "searchengine",
    "plugin": "plugins", "marketplaces": "marketplace", "store": "marketplace", "submit": "submitplugin", "assistantsettings": "assistant",
    "deleted": "deletedchats", "effect": "effects", "profileextra": "profileextras", "support": "developer",
    "proxy": "autoproxy", "прокси": "autoproxy", "автопрокси": "autoproxy",
    "свайп": "swipeup", "swipe": "swipeup"
]

private let ayuDeepSettingsAliases: [String: String] = [
    "ai": "aiprovider", "assistant": "aiprovider", "aisettings": "aiprovider", "privacy": "ghost", "ghostmode": "ghost"
]

private let ayuDeepToggles: [(String, AyuScreenToggle, String, Bool)] = [
    ("ghost", .ghost, "Ayu.Ghost", false),
    ("hideread", .read, "Ayu.HideRead", false),
    ("hideonline", .online, "Ayu.HideOnline", false),
    ("hidetyping", .typing, "Ayu.HideTyping", false),
    ("hiderecording", .recording, "Ayu.HideRecording", false),
    ("hideuploading", .uploading, "Ayu.HideUploading", false),
    ("hidestories", .stories, "Ayu.HideStories", false),
    ("savehistory", .history, "Ayu.History", false),
    ("offlineaftersending", .offlineAfterSending, "Ayu.OfflineAfterSending", false),
    ("alwaysonline", .alwaysOnline, "Всегда онлайн", false),
    ("readonsend", .readOnSend, "Ayu.ReadOnSend", false),
    ("scheduleinghost", .scheduleInGhost, "Ayu.ScheduleInGhost", false),
    ("ignoreprotection", .ignoreProtection, "Ayu.IgnoreProtection", false),
    ("screenshots", .screenshots, "Ayu.AllowScreenshots", false),
    ("nsfwfilter", .nsfwFilter, "Ayu.NSFWFilter", false),
    ("loudwarning", .loudWarning, "Ayu.LoudWarning", false),
    ("ignoreiosrestrictions", .ignoreIOSRestrictions, "Ayu.IgnoreIOSRestrictions", false),
    ("disableads", .disableAds, "Ayu.DisableAds", false),
    ("botwarnings", .botWarnings, "NortGram.BotWarning.Title", false),
    ("disablelinkwarning", .disableLinkWarning, "Ayu.DisableLinkWarning", false),
    ("disablegreeting", .disableGreeting, "Ayu.DisableGreeting", false),
    ("dimdeleted", .dimDeleted, "Ayu.DimDeleted", false),
    ("repeatmessage", .repeatMessage, "Ayu.RepeatMessage", false),
    ("confirmstickers", .confirmStickers, "Ayu.ConfirmStickers", false),
    ("confirmgifs", .confirmGifs, "Ayu.ConfirmGifs", false),
    ("assistantbubble", .assistantBubble, "Ayu.AIBubble", false),
    ("copilot", .chatCopilot, "Ayu.CopilotToggle", false),
    ("stylelearning", .styleLearning, "Ayu.AIStyleLearn", false),
    ("localpremium", .premium, "Ayu.LocalPremium", false),
    ("anonymousstats", .anonymousStats, "Ayu.AnonymousStats", false),
    ("cap60", .cap60, "Ayu.Power.Cap60", false),
    ("thermaladaptive", .thermalAdaptive, "Ayu.Power.Thermal", false),
    ("backgroundpause", .backgroundPause, "Ayu.Power.BackgroundPause", false),
    ("heatguard", .heatGuard, "Ayu.Power.HeatGuard", false),
    ("checklinks", .checkLinks, "Ayu.Guard.CheckLinks", false),
    ("scriptguard", .scriptGuard, "Ayu.Guard.Script", false),
    ("sessionguard", .sessionGuard, "Ayu.Guard.Session", false),
    ("profilev2", .profileV2, "Ayu.ProfileV2", false),
    ("chatlistv2", .chatListV2, "Ayu.ChatListV2", false),
    ("legacyplayer", .legacyPlayer, "Ayu.LegacyPlayer", false),
    ("romanization", .lyricsRomanization, "Ayu.LyricsRomanization", false),
    ("musiclinkcards", .musicLinkCards, "Ayu.MusicLinkCards", false),
    ("musicisland", .musicIsland, "Ayu.MusicIsland", false),
    ("applemusic", .appleMusic, "Ayu.AppleMusic", false),
    ("disableliquidglass", .disableLiquidGlass, "Ayu.DisableLiquidGlass", true),
    ("autoproxy", .autoProxy, "Auto proxy · @proxynet", false),
    ("proxynovpn", .proxyOffVPN, "Disable proxy on VPN", false),
    ("proxynocellular", .proxyOffCellular, "Disable proxy on mobile data", false),
    ("proxynov2", .proxyOffCellular, "Disable proxy on mobile data", false),
    ("proxynowifi", .proxyOffWiFi, "Disable proxy on Wi-Fi", false)
]

private func ayuDeepTitle(_ key: String, locale: String) -> String {
    return (key.hasPrefix("Ayu.") || key.hasPrefix("Skygram.") || key.hasPrefix("Settings.")) ? i18n(key, locale) : key
}

private func ayuDeepOpenCustomPost(context: AccountContext) {
    AyuGramUpdates.customPost(completion: { url in
        ayuGramOpenLink(context: context, url: url)
    })
}

public func ayuGramHandleDeepLink(context: AccountContext, url: URL, navigationController: NavigationController) -> Bool {
    guard let scheme = url.scheme?.lowercased(), ["nortgram", "skygram", "ayugram"].contains(scheme) else {
        return false
    }
    if AyuSpotify.shared.handleOpenURL(url) {
        return true
    }
    var parts = [(url.host ?? "").lowercased()] + url.pathComponents.filter { $0 != "/" }.map { $0.lowercased() }
    parts = parts.filter { !$0.isEmpty }
    guard var name = parts.first else {
        return false
    }
    if (name == "settings" || name == "ayugram" || name == "skygram" || name == "nortgram") && parts.count >= 2 {
        parts.removeFirst()
        name = ayuDeepSettingsAliases[parts[0]] ?? parts[0]
    }
    name = ayuDeepAliases[name] ?? name
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let locale = presentationData.strings.baseLanguageCode
    let push: (ViewController) -> Void = { controller in
        navigationController.pushViewController(controller)
    }
    let present: (ViewController) -> Void = { controller in
        context.sharedContext.mainWindow?.present(controller, on: .root)
    }
    if name == "open" {
        return true
    }
    if name == "customicon" {
        push(ayuGramCustomIconController(context: context))
        return true
    }
    if name == "set" || name == "toggle" {
        guard parts.count >= 2, let toggle = ayuDeepToggles.first(where: { $0.0 == parts[1] }) else {
            push(ayuGramSettingsScreen(context: context))
            return true
        }
        if toggle.3 && !ayuGramHasAppearanceEntry {
            ayuDeepOpenCustomPost(context: context)
            return true
        }
        let raw = parts.count >= 3 ? parts[2] : (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "value" })?.value ?? "").lowercased()
        let value: Bool
        if ["on", "1", "true", "yes", "enable"].contains(raw) {
            value = true
        } else if ["off", "0", "false", "no", "disable"].contains(raw) {
            value = false
        } else {
            push(ayuGramSettingsScreen(context: context))
            return true
        }
        let title = ayuDeepTitle(toggle.2, locale: locale)
        present(textAlertController(context: context, title: nil, text: i18n(value ? "Ayu.DeepLink.TurnOn" : "Ayu.DeepLink.TurnOff", locale, title), actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {
                ayuScreenApplyToggle(context: context, key: toggle.1, value: value, present: present)
            })
        ]))
        return true
    }
    if let toggle = ayuDeepToggles.first(where: { $0.0 == name }) {
        if toggle.3 && !ayuGramHasAppearanceEntry {
            ayuDeepOpenCustomPost(context: context)
        } else if toggle.1 == .disableLiquidGlass {
            push(skygramVisualStyleController(context: context, searchID: 41))
        } else {
            let target = ayuScreenTarget(for: toggle.1, context: context)
            push(ayuGramSettingsScreen(context: context, page: target.page, searchID: target.id))
        }
        return true
    }
    guard let target = ayuDeepTargets.first(where: { $0.0 == name }) else {
        push(ayuGramSettingsScreen(context: context))
        return true
    }
    if target.3 && !ayuGramHasAppearanceEntry {
        ayuDeepOpenCustomPost(context: context)
        return true
    }
    switch target.1 {
    case .main:
        push(ayuGramSettingsScreen(context: context))
    case let .link(link):
        ayuScreenOpenLink(context: context, link: link, push: push, present: present)
    case .geminiKey:
        if let index = AyuGramAssistantProvider.all.firstIndex(where: { $0.id == "gemini" }) {
            AyuGramAssistantConfig.providerIndex = index
        }
        if !AyuGramAssistantConfig.current.key.isEmpty {
            ayuScreenOpenLink(context: context, link: .aiKey, push: push, present: present)
            return true
        }
        present(textAlertController(context: context, title: i18n("Ayu.DeepLink.GeminiKey", locale), text: i18n("Ayu.DeepLink.GeminiKeyInfo", locale), actions: [
            TextAlertAction(type: .defaultAction, title: i18n("Ayu.DeepLink.GeminiPaste", locale), action: {
                ayuScreenOpenLink(context: context, link: .aiKey, push: push, present: present)
            }),
            TextAlertAction(type: .genericAction, title: i18n("Ayu.DeepLink.GeminiGet", locale), action: {
                ayuGramOpenLink(context: context, url: "https://aistudio.google.com/apikey")
            }),
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {})
        ], actionLayout: .vertical))
    case .effects:
        if let controller = ayuGramEffectsEntryController(context: context) {
            push(controller)
        } else {
            ayuDeepOpenCustomPost(context: context)
        }
    case .deletedChats:
        push(ayuGramDeletedChatsController(context: context))
    case .swiftgram:
        push(sgSettingsController(context: context))
    case .market:
        let slug = parts.count >= 2 ? parts[1] : (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "slug" })?.value ?? "")
        push(slug.isEmpty ? ayuGramMarketController(context: context) : ayuGramMarketPluginController(context: context, slug: slug))
    case .submitPlugin:
        push(ayuGramMarketSubmitController(context: context, completed: {}))
    case .links:
        push(ayuGramDeepLinksController(context: context))
    case .spotifyPlayer:
        if AyuSpotify.shared.isConfigured {
            ayuGramOpenSpotifyPlayer(context: context, present: present)
        } else {
            ayuGramSpotifySettingsMenu(context: context, showPlayer: true, present: present)
        }
    }
    return true
}

private final class AyuDeepLinksArguments {
    let copy: (String) -> Void

    init(copy: @escaping (String) -> Void) {
        self.copy = copy
    }
}

private enum AyuDeepLinksEntry: ItemListNodeEntry {
    case header(Int, Int32, String)
    case item(Int, Int32, String, String)
    case footer(Int, Int32, String)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .item(_, section, _, _), let .footer(_, section, _):
            return section
        }
    }

    var stableId: Int {
        switch self {
        case let .header(id, _, _), let .item(id, _, _, _), let .footer(id, _, _):
            return id
        }
    }

    static func < (lhs: AyuDeepLinksEntry, rhs: AyuDeepLinksEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let args = arguments as! AyuDeepLinksArguments
        switch self {
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .item(_, _, title, link):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: link, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                args.copy(link)
            })
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

public func ayuGramDeepLinksController(context: AccountContext) -> ViewController {
    var presentImpl: ((ViewController) -> Void)?
    let arguments = AyuDeepLinksArguments(copy: { link in
        UIPasteboard.general.string = link
        let data = context.sharedContext.currentPresentationData.with { $0 }
        presentImpl?(UndoOverlayController(presentationData: data, content: .copy(text: i18n("Ayu.DeepLink.Copied", data.strings.baseLanguageCode)), elevatedLayout: false, animateInAsReplacement: false, action: { _ in return false }))
    })
    let signal = context.sharedContext.presentationData
    |> map { data -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let locale = data.strings.baseLanguageCode
        var entries: [AyuDeepLinksEntry] = []
        entries.append(.header(0, 0, i18n("Ayu.DeepLink.Screens", locale)))
        for (index, target) in ayuDeepTargets.enumerated() {
            entries.append(.item(10 + index, 0, ayuDeepTitle(target.2, locale: locale) + (target.3 ? " · Custom" : ""), "nortgram://" + target.0))
        }
        entries.append(.header(500, 1, i18n("Ayu.DeepLink.Toggles", locale)))
        for (index, toggle) in ayuDeepToggles.enumerated() {
            entries.append(.item(510 + index, 1, ayuDeepTitle(toggle.2, locale: locale) + (toggle.3 ? " · Custom" : ""), "nortgram://set/" + toggle.0 + "/on"))
        }
        entries.append(.footer(900, 1, i18n("Ayu.DeepLink.Footer", locale)))
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text(i18n("Ayu.DeepLink.Title", locale)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks), arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] next in
        controller?.present(next, in: .window(.root))
    }
    return controller
}

private func ayuPowerRuleMeta(_ rule: AyuGramPowerRule) -> (symbol: String, tint: AyuScreenTint, titleKey: String, infoKey: String) {
    let base = ayuPowerRuleMetaBase(rule)
    let tint: AyuScreenTint
    switch base.tint {
    case .blue: tint = .blue
    case .indigo: tint = .indigo
    case .teal: tint = .teal
    case .purple: tint = .purple
    case .pink: tint = .pink
    case .orange: tint = .orange
    case .red: tint = .red
    case .green: tint = .green
    }
    return (base.symbol, tint, base.titleKey, base.infoKey)
}
