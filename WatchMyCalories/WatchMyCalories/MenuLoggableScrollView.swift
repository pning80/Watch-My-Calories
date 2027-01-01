import SwiftUI
import SwiftData

/// Reusable scrollable menu dish list with live remaining calorie budget header,
/// `"Fits budget"` filter chip, stable original-index logged badges, options sheet,
/// and non-blocking Undo toast. Shared by `MenuAnalysisView` and `MenuScanDetailView`.
struct MenuLoggableScrollView<Header: View>: View {
    let items: [MenuItemResult]
    @ViewBuilder let header: () -> Header

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitManager: HealthKitManager

    @Query private var todayEntries: [FoodEntry]
    @Query private var userProfiles: [UserProfile]

    @State private var showOnlyFitting = false
    @State private var loggedCounts: [Int: Int] = [:]
    @State private var optionsTarget: MenuLogOptionsTarget?
    @State private var toastState: LoggedMenuToast?
    @State private var toastDismissTask: Task<Void, Never>?

    private struct IndexedMenuItem: Identifiable {
        let offset: Int
        let element: MenuItemResult
        var id: Int { offset }
    }

    private struct MenuLogOptionsTarget: Identifiable {
        let id = UUID()
        let index: Int
        let item: MenuItemResult
    }

    private struct LoggedMenuToast: Equatable {
        let id = UUID()
        let itemIndex: Int
        let entry: FoodEntry
        let itemName: String
        let mealType: MealType

        static func == (lhs: LoggedMenuToast, rhs: LoggedMenuToast) -> Bool {
            lhs.id == rhs.id
        }
    }

    init(items: [MenuItemResult], @ViewBuilder header: @escaping () -> Header) {
        self.items = items
        self.header = header
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let descriptor = FetchDescriptor<FoodEntry>(
            predicate: #Predicate<FoodEntry> { $0.timestamp >= startOfDay },
            sortBy: [SortDescriptor(\.timestamp, order: .forward)]
        )
        _todayEntries = Query(descriptor)
    }

    private var todayBudget: CalorieBudget {
        let calendar = Calendar.current
        let consumed = todayEntries
            .filter { calendar.isDateInToday($0.timestamp) }
            .reduce(0) { $0 + $1.calories }
        return CalorieBudget(
            targetCalories: CalorieBudget.activeTarget(from: userProfiles),
            burnedCalories: healthKitManager.activeEnergyBurned,
            consumedCalories: consumed
        )
    }

    var body: some View {
        let budget = todayBudget
        let indexedItems = items.enumerated().map { IndexedMenuItem(offset: $0.offset, element: $0.element) }
        let fittingCount = indexedItems.filter { budget.fits($0.element.calories) }.count
        let visibleItems = showOnlyFitting
            ? indexedItems.filter { budget.fits($0.element.calories) }
            : indexedItems

        ScrollView {
            VStack(spacing: 16) {
                header()

                budgetHeader(budget: budget, fittingCount: fittingCount)

                if showOnlyFitting && visibleItems.isEmpty {
                    emptyFilterView(remaining: budget.remaining)
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(visibleItems) { pair in
                            MenuItemCard(
                                item: pair.element,
                                budget: budget,
                                loggedCount: loggedCounts[pair.offset, default: 0],
                                onQuickLog: {
                                    logItem(
                                        pair.element,
                                        at: pair.offset,
                                        mealType: MealType.from(date: Date()),
                                        portion: .standard
                                    )
                                },
                                onLogWithOptions: {
                                    optionsTarget = MenuLogOptionsTarget(index: pair.offset, item: pair.element)
                                }
                            )
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 24)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let toast = toastState {
                undoToast(toast)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: toastState)
        .sheet(item: $optionsTarget) { target in
            MenuItemLogOptionsSheet(item: target.item) { mealType, portion in
                logItem(target.item, at: target.index, mealType: mealType, portion: portion)
            }
        }
        .onDisappear {
            toastDismissTask?.cancel()
            toastDismissTask = nil
        }
    }

    // MARK: - Subviews

    private func budgetHeader(budget: CalorieBudget, fittingCount: Int) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: budget.isOver ? "exclamationmark.triangle.fill" : "flame.fill")
                    .font(.caption)
                    .foregroundStyle(budget.isOver ? Color.cwOverGoal : Color.cwPrimary)

                if budget.isOver {
                    Text("Over by \(Int(-budget.remaining)) kcal")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.cwOverGoal)
                } else {
                    Text("Remaining: \(Int(max(budget.remaining, 0))) kcal")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.cwPrimary)
                }
            }

            Spacer(minLength: 8)

            if (budget.remaining > 0 && fittingCount > 0) || showOnlyFitting {
                Button {
                    withAnimation(.snappy) {
                        showOnlyFitting.toggle()
                    }
                } label: {
                    Text("Fits budget (\(fittingCount))")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(showOnlyFitting ? Color.white : Color.cwPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(showOnlyFitting ? Color.cwPrimary : Color.cwSecondary)
                        )
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityAddTraits(showOnlyFitting ? [.isSelected] : [])
                .accessibilityIdentifier(AccessibilityID.MenuAnalysis.fitsBudgetFilter)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .cwSurface(role: .row)
        .padding(.horizontal)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.MenuAnalysis.budgetHeader)
    }

    private func emptyFilterView(remaining: Double) -> some View {
        VStack(spacing: 12) {
            Text("No dishes fit your remaining \(Int(max(remaining, 0))) kcal")
                .font(.subheadline)
                .foregroundStyle(Color.cwTextSecondary)
                .multilineTextAlignment(.center)

            Button("Show All Dishes") {
                withAnimation(.snappy) {
                    showOnlyFitting = false
                }
            }
            .font(.subheadline)
            .fontWeight(.semibold)
            .foregroundStyle(Color.cwPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color.cwSecondary))
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .cwSurface(role: .card)
        .padding(.horizontal)
        .padding(.bottom, 24)
    }

    private func undoToast(_ toast: LoggedMenuToast) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.cwPrimary)

            Text("Logged \(toast.itemName) to \(toast.mealType.rawValue)")
                .font(.caption)
                .fontWeight(.medium)
                .foregroundStyle(Color.cwTextPrimary)
                .lineLimit(2)

            Spacer(minLength: 8)

            Button("Undo") {
                undoLastLog()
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

    // MARK: - Actions

    private func logItem(_ item: MenuItemResult, at index: Int, mealType: MealType, portion: PortionPreset) {
        let multiplier = portion.rawValue
        // Keep mealName = nil and imageID = nil so Today displays the dish's own name
        // (FoodEntryGroupCard.displayedTitle prioritizes mealName over entry.name).
        let entry = FoodEntry(
            name: item.name,
            calories: PortionScaler.scaleCalories(item.calories, by: multiplier),
            quantity: PortionScaler.scaleQuantity("1 serving", by: multiplier),
            timestamp: Date(),
            protein: PortionScaler.scaleMacro(item.protein, by: multiplier),
            carbs: PortionScaler.scaleMacro(item.carbs, by: multiplier),
            fat: PortionScaler.scaleMacro(item.fat, by: multiplier),
            imageID: nil,
            mealName: nil,
            mealType: mealType
        )
        modelContext.insert(entry)
        try? modelContext.save()

        loggedCounts[index, default: 0] += 1

        let newToast = LoggedMenuToast(
            itemIndex: index,
            entry: entry,
            itemName: item.name,
            mealType: mealType
        )
        toastDismissTask?.cancel()
        toastState = newToast
        AccessibilityNotification.Announcement("Logged \(item.name) to \(mealType.rawValue)").post()

        toastDismissTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if toastState?.id == newToast.id {
                    toastState = nil
                }
            }
        }
    }

    private func undoLastLog() {
        toastDismissTask?.cancel()
        toastDismissTask = nil
        guard let toast = toastState else { return }

        modelContext.delete(toast.entry)
        try? modelContext.save()

        let currentCount = loggedCounts[toast.itemIndex, default: 0]
        if currentCount <= 1 {
            loggedCounts.removeValue(forKey: toast.itemIndex)
        } else {
            loggedCounts[toast.itemIndex] = currentCount - 1
        }

        toastState = nil
        AccessibilityNotification.Announcement("Undid logging \(toast.itemName)").post()
    }
}
