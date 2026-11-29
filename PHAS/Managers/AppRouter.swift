import SwiftUI
import Combine

/// Lets any screen switch the bottom tab (e.g. Home cards → Gait tab).
final class AppRouter: ObservableObject {
    static let shared = AppRouter()
    @Published var selectedTab = 0
}
