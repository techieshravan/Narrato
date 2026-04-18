import SwiftUI

@main
struct NarratoMacApp: App {
    @StateObject private var library = LibraryStore()
    @StateObject private var speech = SpeechEngine()
    @StateObject private var kokoro = KokoroManager()
    @StateObject private var kokoroPlayback = KokoroPlaybackEngine()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(library)
                .environmentObject(speech)
                .environmentObject(kokoro)
                .environmentObject(kokoroPlayback)
                .preferredColorScheme(library.settings.darkMode ? .dark : .light)
                .frame(minWidth: 1100, minHeight: 760)
        }
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
