import Foundation

enum AccessibilityID {

    enum Tab {
        static let dashboard = "tab_dashboard"
        static let camera = "tab_camera"
        static let history = "tab_history"
        static let settings = "tab_settings"
    }

    enum Dashboard {
        static let addButton = "dashboard_addButton"
        static let emptyStateCard = "dashboard_emptyStateCard"
        static let manualEntryLink = "dashboard_manualEntryLink"
        static let heroCard = "dashboard_heroCard"
        static let consumedCalories = "dashboard_consumedCalories"
        static let mealSection = "dashboard_mealSection"
        static let goalValue = "dashboard_goalValue"
        static let remainingValue = "dashboard_remainingValue"
    }

    enum ManualEntry {
        static let foodName = "manualEntry_foodName"
        static let calories = "manualEntry_calories"
        static let quantity = "manualEntry_quantity"
        static let mealPicker = "manualEntry_mealPicker"
        static let datePicker = "manualEntry_datePicker"
        static let saveButton = "manualEntry_saveButton"
        static let cancelButton = "manualEntry_cancelButton"
    }

    enum Settings {
        static let saveButton = "settings_saveButton"
        static let targetCalories = "settings_targetCalories"
        static let calculateGoal = "settings_calculateGoal"
        static let genderPicker = "settings_genderPicker"
        static let activityPicker = "settings_activityPicker"
        static let aiConsentToggle = "settings_aiConsentToggle"
        static let themePicker = "settings_themePicker"
        static let unitPicker = "settings_unitPicker"
    }

    enum History {
        static let title = "history_title"
        static let emptyState = "history_emptyState"
        static let dayCard = "history_dayCard"
        static let dayCardMacros = "history_dayCard_macros"
    }

    enum PhotoLibrary {
        static let chooseAgainButton = "photoLibrary_chooseAgainButton"
        static let usePhotoButton = "photoLibrary_usePhotoButton"
        static let datePicker = "photoLibrary_datePicker"
    }

    enum Camera {
        static let captureButton = "camera_captureButton"
        static let toggleFlash = "camera_toggleFlash"
        static let retakeButton = "camera_retakeButton"
        static let usePhotoButton = "camera_usePhotoButton"
    }

    enum Onboarding {
        static let skipButton = "onboarding_skipButton"
        static let getStartedButton = "onboarding_getStartedButton"
        static let nextButton = "onboarding_nextButton"
        static let finishButton = "onboarding_finishButton"
        static let calculateGoalButton = "onboarding_calculateGoal"
        static let targetCaloriesField = "onboarding_targetCalories"
        static let connectHealthButton = "onboarding_connectHealth"
        static let aiConsentToggle = "onboarding_aiConsentToggle"
    }

    enum MealTypePicker {
        static let picker = "mealTypePicker"
    }

    enum AppMenu {
        static let menuButton = "appMenu_button"
    }

    enum About {
        static let versionLabel = "about_versionLabel"
        static let helpAndSupport = "about_helpAndSupport"
        static let privacyPolicy = "about_privacyPolicy"
        static let rateOnAppStore = "about_rateOnAppStore"
    }

    enum Disclaimer {
        static let dontShowToggle = "disclaimer_dontShowToggle"
        static let continueButton = "disclaimer_continueButton"
    }

    enum ScanMenuSheet {
        static let scanButton = "scanMenuSheet_scan"
        static let chooseFromLibraryButton = "scanMenuSheet_chooseFromLibrary"
        static let storedMenusButton = "scanMenuSheet_storedMenus"
    }

    enum ScannedMenus {
        static let emptyState = "scannedMenus_emptyState"
    }

    enum MenuAnalysis {
        static let budgetHeader = "menuAnalysis_budgetHeader"
        static let fitsBudgetFilter = "menuAnalysis_fitsBudgetFilter"
        static let logItemButton = "menuAnalysis_logItemButton"
    }

    enum LogFoodSheet {
        static let recentSection = "logFoodSheet_recentSection"
        static let recentPill = "logFoodSheet_recentPill"
        static let seeAllRecent = "logFoodSheet_seeAllRecent"
    }

    enum RecentMeals {
        static let row = "recentMeals_row"
    }

    enum Ads {
        static let banner = "ads_banner"
        static let native = "ads_native"
        static let viewResultsButton = "ads_viewResultsButton"
    }

    enum EstimationReview {
        static let loadingView = "review_loading"
        static let errorView = "review_error"
        static let successView = "review_success"
        static let noFoodView = "review_noFood"
        static let doneButton = "review_doneButton"
        static let tryAgainButton = "review_tryAgainButton"
        static let cancelButton = "review_cancelButton"
        static let portionPicker = "review_portionPicker"
        static let removeItemButton = "review_removeItemButton"
    }
}
