import EventKit
import SwiftUI

/// Audit only, never shipped: puts events on the simulator's calendar so Pop In (which is read only) meets a real one.
/// Each launch argument after "-seed" is "title|minutes from now|length in minutes|link". Earlier seeds are removed.
@main
struct SeederApp: App {
    @State private var status = "Working"
    var body: some Scene {
        WindowGroup {
            Text(status).task { status = await seed() }
        }
    }

    private func seed() async -> String {
        let store = EKEventStore()
        guard (try? await store.requestFullAccessToEvents()) == true else { return "Refused" }
        do {
            let span = store.predicateForEvents(withStart: .now.addingTimeInterval(-86400), end: .now.addingTimeInterval(4 * 86400), calendars: nil)
            for e in store.events(matching: span) where e.calendar.allowsContentModifications { try store.remove(e, span: .thisEvent) }
            let args = ProcessInfo.processInfo.arguments
            guard let i = args.firstIndex(of: "-seed") else { return "Seeded 0" }
            var n = 0
            let minute = Date(timeIntervalSinceReferenceDate: (Date.now.timeIntervalSinceReferenceDate / 60).rounded(.up) * 60)
            for spec in args[(i + 1)...] {
                let p = spec.components(separatedBy: "|")
                guard p.count == 4, let from = Double(p[1]), let length = Double(p[2]) else { continue }
                let e = EKEvent(eventStore: store)
                e.title = p[0]
                e.startDate = minute.addingTimeInterval(from * 60)
                e.endDate = e.startDate.addingTimeInterval(length * 60)
                if !p[3].isEmpty { e.location = p[3] }
                e.calendar = store.defaultCalendarForNewEvents ?? store.calendars(for: .event).first { $0.allowsContentModifications }
                try store.save(e, span: .thisEvent)
                n += 1
            }
            return "Seeded \(n)"
        } catch { return "Failed: \(error)" }
    }
}
