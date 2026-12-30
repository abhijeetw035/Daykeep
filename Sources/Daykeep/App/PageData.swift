import DaykeepDomain
import DaykeepServices
import Foundation

/// What a page shows first, loaded before the page appears, so none opens empty and fills in a moment later.
/// It holds one page's data at a time. The page itself keeps up with changes afterwards.
@MainActor final class PageData {
    static let shared = PageData()
    private var ready: (page: Page, data: Any)?

    func first<T>(_ page: Page) -> T? { ready?.page == page ? ready?.data as? T : nil }

    func prepare(_ page: Page, _ store: DaykeepStore, _ nav: Navigator) async {
        let data: Any? = switch page {
        case .board: nil
        case .week: await WeekView.Shown.load(store, offset: nav.weekOffset)
        case .scheduled: await store.reminders()
        case .review: await ReviewView.Shown.load(store, start: nil)
        case .label(let id): await store.cards(label: id)
        case .archive: await store.archive(offset: 0)
        case .trash: await store.trashed()
        }
        if !Task.isCancelled { ready = data.map { (page, $0) } }
    }
}
