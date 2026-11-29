import SwiftUI
import CoreData
@main
struct PHASApp: App {
    @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding = false
    @AppStorage("isLoggedIn") var isLoggedIn = false

    // CoreData persistent container shared across app
    let persistenceController = PersistenceController.shared

    init() {
        ProfileLimits.sanitizeStored()
        NotificationManager.shared.configure()
        BackgroundCoordinator.shared.register()   // must happen before the app finishes launching
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
                .environmentObject(HealthKitManager.shared)
                .environmentObject(MotionManager.shared)
                .preferredColorScheme(.dark)
        }
    }
}
