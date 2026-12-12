import Foundation
import Display
import AccountContext

struct SkygramSearchRow {
    let title: String
    let detail: String
    let controller: (AccountContext) -> ViewController
}

func skygramSearchScroll(_ target: Int?, ids: [Int]) -> ListViewScrollToItem? {
    guard let target, let index = ids.firstIndex(of: target) else { return nil }
    return ListViewScrollToItem(index: index, position: .top(0.0), animated: false, curve: .Default(duration: nil), directionHint: .Down)
}

func skygramSearchMatches(_ query: String, _ text: String) -> Bool {
    let words = query.split(whereSeparator: { $0.isWhitespace })
    return !words.isEmpty && words.allSatisfy {
        text.range(of: String($0), options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
