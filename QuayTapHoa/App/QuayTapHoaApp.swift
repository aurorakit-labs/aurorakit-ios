import SwiftUI

@main
struct QuayTapHoaApp: App {
    @State private var store: AppStore

    init() {
        let database: AppDatabase
        do {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let directory = support.appendingPathComponent("QuayTapHoa", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            database = try AppDatabase(path: directory.appendingPathComponent("quaytaphoa.sqlite").path)
            try database.seedFixtureIfNeeded()
        } catch {
            // Safety net: the app must still launch even if the on-disk DB fails.
            // A fresh in-memory database cannot fail its v1 migration in practice.
            database = try! AppDatabase()
            try? database.seedFixtureIfNeeded()
        }
        _store = State(initialValue: AppStore(database: database))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .onAppear { store.load() }
        }
    }
}
