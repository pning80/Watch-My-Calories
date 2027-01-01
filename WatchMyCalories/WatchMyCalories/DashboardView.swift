import SwiftUI
import SwiftData

struct DashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \FoodEntry.timestamp, order: .forward) private var foodEntries: [FoodEntry]
    @Query private var userProfiles: [UserProfile]
    
    @EnvironmentObject private var healthKitManager: HealthKitManager
    
    var onLogFood: () -> Void
    @Binding var scrollToMeal: MealType?
    @Binding var pastDateToastDate: Date?
    var onViewHistory: () -> Void

    @State private var selectedImage: UIImage?
    @State private var entryToEdit: FoodEntry?
    @State private var entryToView: FoodEntry?
    @State private var groupToEdit: FoodEntryGroupEdit?
    @State private var groupToView: FoodEntryGroupEdit?
    @State private var pastDateToastTask: Task<Void, Never>?

    init(
        onLogFood: @escaping () -> Void = {},
        scrollToMeal: Binding<MealType?> = .constant(nil),
        pastDateToastDate: Binding<Date?> = .constant(nil),
        onViewHistory: @escaping () -> Void = {}
    ) {
        self.onLogFood = onLogFood
        self._scrollToMeal = scrollToMeal
        self._pastDateToastDate = pastDateToastDate
        self.onViewHistory = onViewHistory
    }
    
    var todayEntries: [FoodEntry] {
        let calendar = Calendar.current
        return foodEntries.filter { calendar.isDateInToday($0.timestamp) }
    }
    
    var groupedMeals: [MealType: [FoodEntry]] {
        Dictionary(grouping: todayEntries) { entry in
            entry.mealType
        }
    }
    
    let mealOrder: [MealType] = [.breakfast, .lunch, .dinner, .snack]
    
    var activeProfileTarget: Double {
        CalorieBudget.activeTarget(from: userProfiles)
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color.cwBackground.ignoresSafeArea()
                
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 24) {
                            HStack(alignment: .center, spacing: 14) {
                                Image("MiniAppIcon")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 38, height: 38)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .shadow(color: Color.black.opacity(0.1), radius: 2, x: 0, y: 1)
                                    
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Watch My Calories")
                                        .cwTitle(role: .compact)
                                    
                                    Text(Date(), format: .dateTime.weekday(.wide).day().month())
                                        .font(.caption)
                                        .fontWeight(.medium)
                                        .textCase(.uppercase)
                                        .foregroundStyle(Color.cwTextSecondary)
                                        .kerning(0.5)
                                }
                                Spacer()

                                AppMenuButton()
                            }
                            .padding(.horizontal)
                            .padding(.top)
                            .id("top")
                            
                            HeroSummaryCard(
                                targetCalories: activeProfileTarget,
                                burnedCalories: healthKitManager.activeEnergyBurned,
                                entries: todayEntries
                            )

                            BannerAdView()

                            if todayEntries.isEmpty {
                                VStack(spacing: 12) {
                                    Button {
                                        onLogFood()
                                    } label: {
                                        EmptyStateCard()
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier(AccessibilityID.Dashboard.emptyStateCard)

                                    Button {
                                        onLogFood()
                                    } label: {
                                        Label("or log manually", systemImage: "square.and.pencil")
                                            .font(.subheadline)
                                            .fontWeight(.medium)
                                            .foregroundStyle(Color.cwPrimary)
                                    }
                                    .accessibilityIdentifier(AccessibilityID.Dashboard.manualEntryLink)
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 20) {
                                    ForEach(mealOrder, id: \.self) { mealType in
                                        if let entries = groupedMeals[mealType], !entries.isEmpty {
                                            MealSection(title: mealType.rawValue, entries: entries, onImageTap: { image in
                                                self.selectedImage = image
                                            }, onEdit: { entry in
                                                self.entryToEdit = entry
                                            }, onEditGroup: { items in
                                                self.groupToEdit = FoodEntryGroupEdit(items: items)
                                            }, onView: { entry in
                                                self.entryToView = entry
                                            }, onViewGroup: { items in
                                                self.groupToView = FoodEntryGroupEdit(items: items)
                                            }, onLogAgain: { entry, preserveGroupMetadata in
                                                logAgainToday(entries: [entry], preserveGroupMetadata: preserveGroupMetadata)
                                            }, onLogAgainGroup: { items in
                                                logAgainToday(entries: items, preserveGroupMetadata: true)
                                            })
                                            .id(mealType)
                                        }
                                    }
                                }
                                .padding(.bottom)
                            }
                        }
                        .padding(.bottom, 100)
                    }
                    .safeAreaInset(edge: .bottom) {
                        if let date = pastDateToastDate {
                            pastDateToast(for: date)
                                .padding(.horizontal)
                                .padding(.bottom, 8)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(.snappy, value: pastDateToastDate)
                    .refreshable {
                        healthKitManager.fetchTodayEnergyBurned()
                    }
                    .onChange(of: scrollToMeal) { _, newVal in
                        if let meal = newVal {
                            withAnimation {
                                proxy.scrollTo(meal, anchor: .top)
                            }
                            scrollToMeal = nil
                        }
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .fullScreenCover(item: Binding<ImageWrapper?>(
            get: { selectedImage.map { ImageWrapper(image: $0) } },
            set: { selectedImage = $0?.image }
        )) { wrapper in
            FullScreenImageView(image: wrapper.image)
        }
        .onAppear {
            if !WatchMyCaloriesApp.isUITesting {
                healthKitManager.requestAuthorization()
            }
        }
        .onChange(of: pastDateToastDate) { _, newDate in
            pastDateToastTask?.cancel()
            pastDateToastTask = nil
            guard let newDate else { return }
            let formatted = formattedPastDate(newDate)
            AccessibilityNotification.Announcement("Logged to \(formatted)").post()
            pastDateToastTask = Task {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    if pastDateToastDate == newDate {
                        pastDateToastDate = nil
                    }
                }
            }
        }
        .onDisappear {
            pastDateToastTask?.cancel()
            pastDateToastTask = nil
        }
        .sheet(item: $entryToEdit) { entry in
            EditFoodEntryView(entry: entry)
        }
        .sheet(item: $groupToEdit) { group in
            EditMealGroupView(entries: group.items)
        }
        .sheet(item: $entryToView) { entry in
            ViewFoodEntryView(entry: entry)
        }
        .sheet(item: $groupToView) { group in
            ViewMealGroupView(entries: group.items)
        }
    }

    private func logAgainToday(entries: [FoodEntry], preserveGroupMetadata: Bool) {
        guard let template = RecentMealsBuilder.template(
            from: entries,
            preserveGroupMetadata: preserveGroupMetadata
        ) else {
            return
        }
        let targetMeal = MealType.from(date: Date())
        RecentMealsBuilder.duplicate(
            template: template,
            into: modelContext,
            mealType: targetMeal,
            date: Date()
        )
        try? modelContext.save()
        scrollToMeal = targetMeal
    }

    private func formattedPastDate(_ date: Date) -> String {
        if Calendar.current.isDateInYesterday(date) {
            return "Yesterday"
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    private func pastDateToast(for date: Date) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar.badge.checkmark")
                .foregroundStyle(Color.cwPrimary)

            Text("Logged to \(formattedPastDate(date))")
                .font(.caption)
                .fontWeight(.medium)
                .foregroundStyle(Color.cwTextPrimary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button("View in History") {
                pastDateToastTask?.cancel()
                pastDateToastTask = nil
                pastDateToastDate = nil
                onViewHistory()
            }
            .font(.caption)
            .fontWeight(.bold)
            .foregroundStyle(Color.cwPrimary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: CWRadius.tile, style: .continuous))
        .shadow(color: Color.black.opacity(0.12), radius: 8, x: 0, y: 3)
    }

}

// MARK: - Manual Entry

struct ManualEntryView: View {
    @Environment(\.dismiss) private var dismiss
    var onSave: (FoodEntry) -> Void

    @State private var name = ""
    @State private var caloriesText = ""
    @State private var quantity = ""
    @State private var entryDate: Date = Date()
    @State private var mealType: MealType = MealType.from(date: Date())
    @State private var hasManuallySelectedMealType = false
    @State private var proteinText = ""
    @State private var carbsText = ""
    @State private var fatText = ""
    @State private var showNutrition = false

    private var mealTypeBinding: Binding<MealType> {
        Binding(
            get: { mealType },
            set: { newValue in
                mealType = newValue
                hasManuallySelectedMealType = true
            }
        )
    }

    private var canSave: Bool {
        let trimmedCalories = caloriesText.trimmingCharacters(in: .whitespaces)
        return !name.trimmingCharacters(in: .whitespaces).isEmpty
        && !trimmedCalories.isEmpty && (Double(trimmedCalories) ?? 0) > 0
        && !quantity.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.cwBackground.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        BannerAdView()

                        // Food info section
                        VStack(alignment: .leading, spacing: 16) {
                            Text("Food Details")
                                .font(.headline)
                                .foregroundStyle(Color.cwTextPrimary)

                            VStack(spacing: 12) {
                                TextField("Food name", text: $name)
                                    .textFieldStyle(.roundedBorder)
                                    .accessibilityIdentifier(AccessibilityID.ManualEntry.foodName)

                                TextField("Calories", text: $caloriesText)
                                    .textFieldStyle(.roundedBorder)
                                    .keyboardType(.decimalPad)
                                    .accessibilityIdentifier(AccessibilityID.ManualEntry.calories)

                                TextField(SettingsStore.shared.unitSystem == .metric ? "Quantity (e.g. 200 g, 250 ml)" : "Quantity (e.g. 1 cup, 6 oz)", text: $quantity)
                                    .textFieldStyle(.roundedBorder)
                                    .accessibilityIdentifier(AccessibilityID.ManualEntry.quantity)
                            }
                        }
                        .cwCard()
                        .padding(.horizontal)

                        // Meal type & date picker
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Meal")
                                .font(.headline)
                                .foregroundStyle(Color.cwTextPrimary)

                            Picker("Meal", selection: mealTypeBinding) {
                                ForEach(MealType.allCases, id: \.self) { type in
                                    Text(type.rawValue).tag(type)
                                }
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier(AccessibilityID.ManualEntry.mealPicker)

                            DatePicker(
                                "Date & Time",
                                selection: $entryDate,
                                in: ...Date(),
                                displayedComponents: [.date, .hourAndMinute]
                            )
                            .font(.subheadline)
                            .tint(Color.cwPrimary)
                            .accessibilityIdentifier(AccessibilityID.ManualEntry.datePicker)
                        }
                        .cwCard()
                        .padding(.horizontal)

                        // Optional nutrition
                        VStack(alignment: .leading, spacing: 12) {
                            DisclosureGroup("Nutrition Details (optional)", isExpanded: $showNutrition) {
                                VStack(spacing: 12) {
                                    HStack(spacing: 12) {
                                        NutrientField(label: "Protein (g)", text: $proteinText)
                                        NutrientField(label: "Carbs (g)", text: $carbsText)
                                        NutrientField(label: "Fat (g)", text: $fatText)
                                    }
                                }
                                .padding(.top, 8)
                            }
                            .font(.headline)
                            .foregroundStyle(Color.cwTextPrimary)
                        }
                        .cwCard()
                        .padding(.horizontal)
                    }
                    .padding(.top)
                }
            }
            .onChange(of: entryDate) { _, newDate in
                if !hasManuallySelectedMealType {
                    mealType = MealType.from(date: newDate)
                }
            }
            .navigationTitle("Log Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier(AccessibilityID.ManualEntry.cancelButton)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                        .accessibilityIdentifier(AccessibilityID.ManualEntry.saveButton)
                }
            }
        }
    }

    private func save() {
        let calories = Double(caloriesText.trimmingCharacters(in: .whitespaces)) ?? 0
        let protein = Double(proteinText.trimmingCharacters(in: .whitespaces))
        let carbs = Double(carbsText.trimmingCharacters(in: .whitespaces))
        let fat = Double(fatText.trimmingCharacters(in: .whitespaces))

        let entry = FoodEntry(
            name: name.trimmingCharacters(in: .whitespaces),
            calories: calories,
            quantity: quantity.trimmingCharacters(in: .whitespaces),
            timestamp: entryDate,
            protein: protein,
            carbs: carbs,
            fat: fat,
            mealType: mealType
        )
        onSave(entry)
    }
}

private struct NutrientField: View {
    let label: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(Color.cwTextSecondary)
            TextField("—", text: $text)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.decimalPad)
        }
    }
}


