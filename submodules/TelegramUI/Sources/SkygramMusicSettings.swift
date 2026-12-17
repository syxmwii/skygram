import Foundation
import SGSimpleSettings
import UIKit
import AccountContext
import Display
import ItemListUI
import PresentationDataUtils
import SwiftSignalKit
import TelegramPresentationData

enum SkygramMusicOption: Equatable {
    case account, refresh, signOut, resume, sleep, statistics, downloads, cache, clearHistory, importPlaylist, login
}

private enum MusicSwitch: Equatable {
    case tab, history, lyrics, uploads, rememberQueue, autoplay
}

private final class MusicForm {
    var username = ""
    var password = ""
    var perform: (SkygramMusicOption) -> Void = { _ in }
    let service: SkygramVMusicService
    init(_ service: SkygramVMusicService) { self.service = service }
}

private enum MusicEntry: ItemListNodeEntry {
    case header(Int, Int32, String)
    case field(Int, String, Bool)
    case link(Int, Int32, String, String, SkygramMusicOption)
    case action(Int, Int32, String, SkygramMusicOption, Bool, Bool)
    case toggle(Int, Int32, String, MusicSwitch, Bool)
    case info(Int, Int32, String)

    var section: ItemListSectionId {
        switch self {
        case .field: return 0
        case let .header(_, id, _), let .link(_, id, _, _, _), let .action(_, id, _, _, _, _),
             let .toggle(_, id, _, _, _), let .info(_, id, _): return id
        }
    }

    var stableId: Int {
        switch self {
        case let .field(id, _, _), let .header(id, _, _), let .link(id, _, _, _, _),
             let .action(id, _, _, _, _, _), let .toggle(id, _, _, _, _), let .info(id, _, _): return id
        }
    }

    static func < (lhs: MusicEntry, rhs: MusicEntry) -> Bool { lhs.stableId < rhs.stableId }

    func item(presentationData data: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let form = arguments as! MusicForm
        switch self {
        case let .header(_, _, title):
            return ItemListSectionHeaderItem(presentationData: data, text: title, sectionId: section)
        case let .info(_, _, value):
            return ItemListTextItem(presentationData: data, text: .plain(value), sectionId: section)
        case let .field(_, placeholder, password):
            return ItemListSingleLineInputItem(presentationData: data, systemStyle: skygramMusicGlass ? .glass : .legacy, title: NSAttributedString(), text: password ? form.password : form.username, placeholder: placeholder, type: password ? .password : .regular(capitalization: false, autocorrection: false), returnKeyType: password ? .done : .default, clearType: .always, sectionId: section, textUpdated: { value in
                if password { form.password = value } else { form.username = value }
            }, action: { if password { form.perform(.login) } }, dismissKeyboardOnEnter: password)
        case let .link(_, _, title, label, option):
            return ItemListDisclosureItem(presentationData: data, systemStyle: skygramMusicGlass ? .glass : .legacy, title: title, label: label, sectionId: section, style: .blocks, action: { form.perform(option) })
        case let .action(_, _, title, option, destructive, enabled):
            return ItemListActionItem(presentationData: data, systemStyle: skygramMusicGlass ? .glass : .legacy, title: title, kind: enabled ? (destructive ? .destructive : .generic) : .disabled, alignment: .natural, sectionId: section, style: .blocks, action: { if enabled { form.perform(option) } })
        case let .toggle(_, _, title, option, value):
            return ItemListSwitchItem(presentationData: data, systemStyle: skygramMusicGlass ? .glass : .legacy, title: title, value: value, maximumNumberOfLines: 0, sectionId: section, style: .blocks, updated: { enabled in
                switch option {
                case .tab: SkygramMusicPreferences.showTab = enabled
                case .history: form.service.historyPaused = !enabled
                case .lyrics: form.service.lyricsEnabled = enabled
                case .uploads: form.service.automaticTelegramUpload = enabled
                case .rememberQueue: form.service.rememberQueue = enabled
                case .autoplay: form.service.continueQueue = enabled
                }
            })
        }
    }
}

func skygramMusicSettings(context: AccountContext, service: SkygramVMusicService, login: Bool, perform: @escaping (SkygramMusicOption) -> Void) -> ViewController {
    let form = MusicForm(service)
    let changes = Signal<Bool, NoError> { subscriber in
        let observer = NotificationCenter.default.addObserver(forName: SkygramVMusicService.didChange, object: service, queue: .main) { _ in subscriber.putNext(true) }
        subscriber.putNext(true)
        return ActionDisposable { NotificationCenter.default.removeObserver(observer) }
    }
    let signal = combineLatest(context.sharedContext.presentationData, changes)
    |> deliverOnMainQueue
    |> map { data, _ -> (ItemListControllerState, (ItemListNodeState, MusicForm)) in
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let title = login ? (ru ? "Войти в V.Music" : "Sign in to V.Music") : (ru ? "Настройки музыки" : "Music settings")
        var rows: [MusicEntry] = []
        if login {
            rows.append(.field(0, ru ? "Имя пользователя или почта" : "Username or email", false))
            rows.append(.field(1, ru ? "Пароль" : "Password", true))
            rows.append(.action(2, 1, service.accountLoading ? (ru ? "Вход…" : "Signing in…") : (ru ? "Войти" : "Sign in"), .login, false, !service.accountLoading))
        } else {
            rows.append(.header(0, 0, service.accountName.map { "V.Music · @" + $0 } ?? "V.Music"))
            if service.hasSession {
                rows.append(.action(1, 0, ru ? "Обновить библиотеку" : "Refresh library", .refresh, false, !service.accountLoading && !service.favoriteBusy))
                rows.append(.action(2, 0, ru ? "Выйти из V.Music" : "Sign out of V.Music", .signOut, true, !service.accountLoading))
            } else {
                rows.append(.link(1, 0, ru ? "Войти" : "Sign in", "", .account))
            }
            let progress = service.importProgress.map { "\($0.done) / \($0.total)" }
            let importTitle = progress == nil ? (ru ? "Импорт плейлиста" : "Import playlist") : (ru ? "Остановить импорт" : "Stop import")
            rows.append(.link(8, 0, importTitle, progress ?? "Spotify, SoundCloud, Yandex", .importPlaylist))
            rows.append(.toggle(9, 0, ru ? "Вкладка «Музыка»" : "Music tab", .tab, SkygramMusicPreferences.showTab))
            rows.append(.header(10, 1, ru ? "Воспроизведение" : "Playback"))
            if let snapshot = service.savedQueue {
                rows.append(.link(11, 1, ru ? "Продолжить" : "Resume", snapshot.tracks[snapshot.index].title, .resume))
            }
            rows.append(.link(12, 1, ru ? "Таймер сна" : "Sleep timer", "", .sleep))
            rows.append(.toggle(13, 1, ru ? "Тексты песен" : "Lyrics", .lyrics, service.lyricsEnabled))
            rows.append(.toggle(14, 1, ru ? "Запоминать очередь" : "Remember queue", .rememberQueue, service.rememberQueue))
            rows.append(.toggle(15, 1, ru ? "Похожие треки после очереди" : "Autoplay similar tracks", .autoplay, service.continueQueue))
            rows.append(.info(16, 1, ru ? "На устройстве сохраняются до 200 треков и позиция воспроизведения. Если выключить запоминание, сохранённая очередь удалится. Похожие треки подбираются по исполнителю, когда выключены повтор и перемешивание." : "Save up to 200 tracks and the playback position on this device. Turning off Remember queue deletes the saved queue. Autoplay finds tracks by artist when repeat and shuffle are off."))
            rows.append(.header(20, 2, ru ? "Загрузки" : "Downloads"))
            rows.append(.link(21, 2, ru ? "Управление загрузками" : "Manage downloads", service.downloadBatch.map { "\($0.done) / \($0.total)" } ?? "", .downloads))
            rows.append(.link(22, 2, ru ? "Кэш музыки" : "Music cache", String(service.downloads.count), .cache))
            rows.append(.toggle(23, 2, ru ? "Загружать лайки в Telegram" : "Upload likes to Telegram", .uploads, service.automaticTelegramUpload))
            rows.append(.info(24, 2, ru ? "Понравившиеся треки добавляются в музыку вашего профиля Telegram." : "Liked tracks are added to the music on your Telegram profile."))
            rows.append(.header(30, 3, ru ? "История" : "History"))
            rows.append(.toggle(31, 3, ru ? "Сохранять историю" : "Save listening history", .history, !service.historyPaused))
            rows.append(.link(32, 3, ru ? "Статистика прослушивания" : "Listening statistics", "", .statistics))
            if !service.history.isEmpty { rows.append(.action(33, 3, ru ? "Очистить историю" : "Clear history", .clearHistory, true, true)) }
        }
        let presentation = ItemListPresentationData(data.skygramMusicPresentation)
        let state = ItemListControllerState(presentationData: presentation, title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: presentation, entries: rows, style: .blocks, animateChanges: false), form))
    }
    let controller = ItemListController(context: context, state: signal)
    form.perform = { [weak controller, weak form] option in
        guard let controller, let form else { return }
        guard option == .login else { perform(option); return }
        guard !service.accountLoading else { return }
        let data = context.sharedContext.currentPresentationData.with { $0.skygramMusicPresentation }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let username = form.username.trimmingCharacters(in: .whitespacesAndNewlines)
        let error: (String) -> Void = { [weak controller] text in
            controller?.present(textAlertController(context: context, title: "V.Music", text: text, actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]), in: .window(.root))
        }
        guard !username.isEmpty, !form.password.isEmpty else { error(ru ? "Введите логин и пароль." : "Enter your username and password."); return }
        service.login(username: username, password: form.password) { [weak controller, weak form] success in
            if success {
                form?.password = ""
                controller?.dismiss()
            } else {
                error(ru ? "Не удалось войти. Проверьте данные и соединение." : "Check your credentials and connection.")
            }
        }
    }
    return controller
}
