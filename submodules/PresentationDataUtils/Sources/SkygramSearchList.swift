import Foundation
import UIKit
import AccountContext
import Display
import ItemListUI
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData

public struct SkygramListRow {
    public let title: String
    let detail: String
    let keywords: String
    public let peer: EnginePeer?
    public let open: () -> Void

    public init(title: String, detail: String = "", keywords: String = "", peer: EnginePeer? = nil, open: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.keywords = keywords
        self.peer = peer
        self.open = open
    }
}

private struct SearchArguments {
    let context: AccountContext
    let rows: [SkygramListRow]
    let update: (String) -> Void
}

private enum SearchEntry: ItemListNodeEntry {
    case input(String, String)
    case result(Int)
    case empty(String)

    var section: ItemListSectionId {
        if case .input = self { return 0 }
        return 1
    }

    var stableId: Int {
        switch self {
        case .input: return 0
        case let .result(index): return index + 1
        case .empty: return Int.max
        }
    }

    static func < (lhs: SearchEntry, rhs: SearchEntry) -> Bool { lhs.stableId < rhs.stableId }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let args = arguments as! SearchArguments
        switch self {
        case let .input(text, placeholder):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(), text: text, placeholder: placeholder, type: .regular(capitalization: false, autocorrection: false), returnKeyType: .search, clearType: .always, sectionId: section, textUpdated: args.update, action: {}, dismissKeyboardOnEnter: true)
        case let .result(index):
            let row = args.rows[index]
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, context: args.context, iconPeer: row.peer, title: row.title, label: "", additionalDetailLabel: row.detail.isEmpty ? nil : row.detail, sectionId: section, style: .blocks, action: row.open)
        case let .empty(message):
            return ItemListTextItem(presentationData: presentationData, text: .plain(message), sectionId: section)
        }
    }
}

public func skygramSearchList(context: AccountContext, title: String, placeholder: String, rows: [SkygramListRow], empty: String, noResults: String, visibilityChanges: [Notification.Name] = [], makeVisibilityFilter: @escaping () -> ((SkygramListRow) -> Bool) = { { _ in true } }, matches: @escaping (String, String) -> Bool) -> ViewController {
    let query = ValuePromise<String>("", ignoreRepeated: true)
    let args = SearchArguments(context: context, rows: rows, update: { query.set($0) })
    let index = rows.map { [$0.title, $0.detail, $0.keywords].joined(separator: " ") }
    let updates = Signal<Bool, NoError> { subscriber in
        let observers = visibilityChanges.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in subscriber.putNext(true) }
        }
        subscriber.putNext(true)
        return ActionDisposable {
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
        }
    }
    |> deliverOnMainQueue
    |> map { _ in makeVisibilityFilter() }
    let signal = combineLatest(context.sharedContext.presentationData, query.get(), updates)
    |> deliverOnMainQueue
    |> map { data, text, visible -> (ItemListControllerState, (ItemListNodeState, SearchArguments)) in
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var entries: [SearchEntry] = [.input(text, placeholder)]
        for i in index.indices where visible(rows[i]) && (term.isEmpty || matches(term, index[i])) {
            entries.append(.result(i))
        }
        if entries.count == 1 { entries.append(.empty(rows.isEmpty || term.isEmpty ? empty : noResults)) }
        let presentation = ItemListPresentationData(data)
        let state = ItemListControllerState(presentationData: presentation, title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: presentation, entries: entries, style: .blocks, animateChanges: false), args))
    }
    return ItemListController(context: context, state: signal)
}
