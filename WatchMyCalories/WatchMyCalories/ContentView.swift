import SwiftUI
import SwiftData
import AVFoundation

struct ContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedTab: Tab = .dashboard

    // Log Food sheet + flow state
    @State private var showLogFoodSheet = false
    @State private var showScanFoodFlow = false
    @State private var showPhotoLibraryFlow = false
    @State private var showManualEntryFlow = false
    @State private var showRecentMealsFlow = false

    // Scan Menu sheet + flow state
    @State private var showScanMenuSheet = false
    @State private var showScanMenuCameraFlow = false
    @State private var showMenuPhotoLibraryFlow = false
    @State private var showStoredMenusFlow = false

    // State to trigger scrolling / past-date toast after food is logged
    @State private var scrollToMeal: MealType?
    @State private var pastDateToastDate: Date? = nil

    @ObservedObject private var store = SettingsStore.shared

    /// Always concrete `.light` or `.dark` (never `nil`) so full-screen camera/library
    /// covers can transition away from `.dark` cleanly even when `appTheme == .system`.
    private var resolvedColorScheme: ColorScheme {
        store.appTheme.colorScheme ?? colorScheme
    }

    enum Tab: Hashable {
        case dashboard, logFood, scanMenu, history
    }

    /// Log Food and Scan Menu are action tabs: selecting one opens its sheet and the
    /// current tab stays selected. `TabBarInterceptor` vetoes the selection in UIKit
    /// before the placeholder is drawn; this binding is the fallback if it ever
    /// isn't installed (the placeholder would then flash for one frame).
    private var tabSelection: Binding<Tab> {
        Binding(
            get: { selectedTab },
            set: { newTab in
                switch newTab {
                case .logFood: showLogFoodSheet = true
                case .scanMenu: showScanMenuSheet = true
                case .dashboard, .history: selectedTab = newTab
                }
            }
        )
    }

    var body: some View {
        TabView(selection: tabSelection) {
            DashboardView(
                onLogFood: { showLogFoodSheet = true },
                scrollToMeal: $scrollToMeal,
                pastDateToastDate: $pastDateToastDate,
                onViewHistory: { selectedTab = .history }
            )
                .background(
                    TabBarInterceptor(
                        onLogFood: { showLogFoodSheet = true },
                        onScanMenu: { showScanMenuSheet = true }
                    )
                )
                .tabItem {
                    Label("Today", systemImage: "flame.fill")
                }
                .tag(Tab.dashboard)

            // Placeholder view for the action tab — never actually shown
            Color(.systemBackground)
                .tabItem {
                    Label("Log Food", systemImage: "plus.circle.fill")
                }
                .tag(Tab.logFood)

            // Placeholder view for the scan menu tab — never actually shown
            Color(.systemBackground)
                .tabItem {
                    Label("Scan Menu", systemImage: "doc.viewfinder")
                }
                .tag(Tab.scanMenu)

            HistoryView(onLogFood: { showLogFoodSheet = true })
                .tabItem {
                    Label("History", systemImage: "calendar")
                }
                .tag(Tab.history)
        }
        .tint(Color.cwPrimary)
        .preferredColorScheme(store.appTheme.colorScheme)
        .onAppear {
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor { tc in
                tc.userInterfaceStyle == .dark ? .secondarySystemBackground : .white
            }

            UITabBar.appearance().standardAppearance = appearance
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
        .sheet(isPresented: $showLogFoodSheet) {
            LogFoodSheet(
                onScanFood: {
                    showLogFoodSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showScanFoodFlow = true
                    }
                },
                onChooseFromLibrary: {
                    showLogFoodSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showPhotoLibraryFlow = true
                    }
                },
                onLogManually: {
                    showLogFoodSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showManualEntryFlow = true
                    }
                },
                onQuickLogged: { mealType in
                    showLogFoodSheet = false
                    selectedTab = .dashboard
                    scrollToMeal = mealType
                },
                onSeeAllRecent: {
                    showLogFoodSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showRecentMealsFlow = true
                    }
                }
            )
        }
        .sheet(isPresented: $showRecentMealsFlow) {
            RecentMealsView(onLogged: { mealType in
                showRecentMealsFlow = false
                selectedTab = .dashboard
                scrollToMeal = mealType
            })
        }
        .fullScreenCover(isPresented: $showScanFoodFlow) {
            CameraRootView(appColorScheme: resolvedColorScheme, onDone: { mealType, date in
                showScanFoodFlow = false
                handleLoggedResult(mealType: mealType, date: date)
            })
        }
        .fullScreenCover(isPresented: $showPhotoLibraryFlow) {
            PhotoLibraryRootView(appColorScheme: resolvedColorScheme, onDone: { mealType, date in
                showPhotoLibraryFlow = false
                handleLoggedResult(mealType: mealType, date: date)
            }, onCancel: {
                showPhotoLibraryFlow = false
            })
        }
        .sheet(isPresented: $showManualEntryFlow) {
            ManualEntryRootView(onDone: { date in
                showManualEntryFlow = false
                selectedTab = .dashboard
                // Intentionally do not set scrollToMeal on Today so earlier meal sections stay visible.
                if !Calendar.current.isDateInToday(date) {
                    pastDateToastDate = date
                }
            })
        }
        .sheet(isPresented: $showScanMenuSheet) {
            ScanMenuSheet(
                onScanMenu: {
                    showScanMenuSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showScanMenuCameraFlow = true
                    }
                },
                onChooseFromLibrary: {
                    showScanMenuSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showMenuPhotoLibraryFlow = true
                    }
                },
                onStoredMenus: {
                    showScanMenuSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showStoredMenusFlow = true
                    }
                }
            )
        }
        .fullScreenCover(isPresented: $showMenuPhotoLibraryFlow) {
            MenuPhotoLibraryRootView(appColorScheme: resolvedColorScheme, onDone: {
                showMenuPhotoLibraryFlow = false
                selectedTab = .dashboard
            }, onCancel: {
                showMenuPhotoLibraryFlow = false
            })
        }
        .fullScreenCover(isPresented: $showScanMenuCameraFlow) {
            MenuCameraRootView(appColorScheme: resolvedColorScheme, onDone: {
                showScanMenuCameraFlow = false
                selectedTab = .dashboard
            })
        }
        .sheet(isPresented: $showStoredMenusFlow) {
            NavigationStack {
                ScannedMenusView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { showStoredMenusFlow = false }
                        }
                    }
            }
        }
    }

    private func handleLoggedResult(mealType: MealType?, date: Date) {
        selectedTab = .dashboard
        guard let mealType else { return }
        if Calendar.current.isDateInToday(date) {
            scrollToMeal = mealType
        } else {
            pastDateToastDate = date
        }
    }
}

// MARK: - Camera Root (presented modally now, not as a tab)

struct CameraRootView: View {
    var appColorScheme: ColorScheme = .light
    var onDone: (MealType?, Date) -> Void
    @StateObject private var cameraManager = CameraManager()
    @State private var capturedImages: [UIImage] = []
    @State private var reviewData: [Data]?
    @State private var capturedDate: Date? = nil
    @State private var selectedMealType: MealType? = nil
    @State private var cameraAuthStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    private var isCameraDenied: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        if case .unauthorized = cameraManager.alert { return true }
        return cameraAuthStatus == .denied || cameraAuthStatus == .restricted
        #endif
    }

    var body: some View {
        NavigationStack {
            CameraView(model: cameraManager, appColorScheme: appColorScheme) { images, mealType in
                self.capturedImages = images
                self.reviewData = images.compactMap { $0.downscaled(maxDimension: 2048).jpegData(compressionQuality: 0.8) }
                self.capturedDate = Date()
                self.selectedMealType = mealType
            }
            .navigationDestination(isPresented: Binding(
                get: { reviewData != nil },
                set: { if !$0 {
                    reviewData = nil
                    capturedImages.removeAll()
                    capturedDate = nil
                    selectedMealType = nil
                    cameraManager.reset()
                } }
            )) {
                if let data = reviewData, let date = capturedDate, let mealType = selectedMealType {
                    EstimationReviewView(images: data, captureDate: date, mealType: mealType, onDone: { finalMeal, finalDate in
                        onDone(finalMeal, finalDate)
                    })
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                if cameraManager.hasTorch && cameraManager.capturedImages.isEmpty && !isCameraDenied {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            cameraManager.toggleTorch()
                        } label: {
                            Image(systemName: cameraManager.isTorchOn ? "bolt.fill" : "bolt.slash.fill")
                                .foregroundStyle(cameraManager.isTorchOn ? Color.cwAccent : Color.white)
                        }
                        .accessibilityLabel(cameraManager.isTorchOn ? "Turn flash off" : "Turn flash on")
                        .accessibilityIdentifier(AccessibilityID.Camera.toggleFlash)
                    }
                }
            }
        }
        .preferredColorScheme(reviewData == nil && !isCameraDenied ? .dark : appColorScheme)
        .onAppear {
            cameraAuthStatus = AVCaptureDevice.authorizationStatus(for: .video)
            capturedImages.removeAll()
            reviewData = nil
            cameraManager.reset()
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                cameraAuthStatus = AVCaptureDevice.authorizationStatus(for: .video)
            }
        }
    }
}

// MARK: - Photo Library Root (presented modally)

struct PhotoLibraryRootView: View {
    var appColorScheme: ColorScheme = .light
    var onDone: (MealType?, Date) -> Void
    var onCancel: () -> Void
    @State private var capturedImages: [UIImage] = []
    @State private var reviewData: [Data]?
    @State private var capturedDate: Date? = nil
    @State private var selectedMealType: MealType? = nil

    var body: some View {
        NavigationStack {
            PhotoLibraryReviewView(onImagesCaptured: { images, mealType, date in
                self.capturedImages = images
                self.reviewData = images.compactMap { $0.downscaled(maxDimension: 2048).jpegData(compressionQuality: 0.8) }
                self.capturedDate = date
                self.selectedMealType = mealType
            }, onCancel: {
                onCancel()
            }, appColorScheme: appColorScheme)
            .navigationDestination(isPresented: Binding(
                get: { reviewData != nil },
                set: { if !$0 {
                    reviewData = nil
                    capturedImages.removeAll()
                    capturedDate = nil
                    selectedMealType = nil
                } }
            )) {
                if let data = reviewData, let date = capturedDate, let mealType = selectedMealType {
                    EstimationReviewView(images: data, captureDate: date, mealType: mealType, onDone: { finalMeal, finalDate in
                        onDone(finalMeal, finalDate)
                    })
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { onCancel() }
                }
            }
        }
        .preferredColorScheme(reviewData == nil ? .dark : appColorScheme)
    }
}

// MARK: - Manual Entry Root (presented as sheet)

struct ManualEntryRootView: View {
    @Environment(\.modelContext) private var modelContext
    var onDone: (Date) -> Void

    var body: some View {
        NavigationStack {
            ManualEntryView(onSave: { entry in
                modelContext.insert(entry)
                try? modelContext.save()
                onDone(entry.timestamp)
            })
        }
    }
}

// MARK: - Action-tab interception

/// Vetoes selection of the Log Food / Scan Menu tabs at the UIKit level and opens
/// their sheets instead, so the placeholder tab is never drawn. Installs itself as
/// the tab bar controller's delegate and forwards everything else to SwiftUI's
/// original delegate.
private struct TabBarInterceptor: UIViewControllerRepresentable {
    var onLogFood: () -> Void
    var onScanMenu: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        context.coordinator.onLogFood = onLogFood
        context.coordinator.onScanMenu = onScanMenu
        DispatchQueue.main.async {
            guard let tabBarController = uiViewController.tabBarController,
                  tabBarController.delegate !== context.coordinator else { return }
            context.coordinator.originalDelegate = tabBarController.delegate
            tabBarController.delegate = context.coordinator
        }
    }

    final class Coordinator: NSObject, UITabBarControllerDelegate {
        var onLogFood: (() -> Void)?
        var onScanMenu: (() -> Void)?
        weak var originalDelegate: UITabBarControllerDelegate?

        /// Tab order matches `ContentView.Tab`: 1 = Log Food, 2 = Scan Menu.
        private func allowSelection(at index: Int?) -> Bool {
            switch index {
            case 1: onLogFood?(); return false
            case 2: onScanMenu?(); return false
            default: return true
            }
        }

        // iOS 18+ with UITab-based tab bars (SwiftUI TabView on iOS 26+).
        func tabBarController(_ tabBarController: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
            guard allowSelection(at: tabBarController.tabs.firstIndex(of: tab)) else { return false }
            return originalDelegate?.tabBarController?(tabBarController, shouldSelectTab: tab) ?? true
        }

        // View-controller-based tab bars (SwiftUI TabView on iOS 18).
        func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
            guard allowSelection(at: tabBarController.viewControllers?.firstIndex(of: viewController)) else { return false }
            return originalDelegate?.tabBarController?(tabBarController, shouldSelect: viewController) ?? true
        }

        override func responds(to aSelector: Selector!) -> Bool {
            super.responds(to: aSelector) || (originalDelegate?.responds(to: aSelector) ?? false)
        }

        override func forwardingTarget(for aSelector: Selector!) -> Any? {
            originalDelegate?.responds(to: aSelector) == true ? originalDelegate : super.forwardingTarget(for: aSelector)
        }
    }
}

private extension UIImage {
    func downscaled(maxDimension: CGFloat) -> UIImage {
        let maxSide = max(size.width, size.height)
        guard maxSide > maxDimension else { return self }
        let scale = maxDimension / maxSide
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in draw(in: CGRect(origin: .zero, size: newSize)) }
    }
}
