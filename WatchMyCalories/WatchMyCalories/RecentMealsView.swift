import SwiftUI
import SwiftData

/// Searchable modal list of deduplicated recent and frequent meals for 1-tap offline re-logging.
struct RecentMealsView: View {
    var onLogged: (MealType) -> Void = { _ in }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = SettingsStore.shared

    @Query private var recentEntries: [FoodEntry]

    @State private var selectedMealType: MealType = MealType.from(date: Date())
    @State private var searchText: String = ""

    init(onLogged: @escaping (MealType) -> Void = { _ in }) {
        self.onLogged = onLogged
        var descriptor = FetchDescriptor<FoodEntry>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = 500
        _recentEntries = Query(descriptor)
    }

    private var allTemplates: [RecentMealTemplate] {
        RecentMealsBuilder.build(from: recentEntries)
    }

    private var filteredTemplates: [RecentMealTemplate] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return allTemplates }
        return allTemplates.filter { template in
            template.title.localizedCaseInsensitiveContains(trimmed)
                || template.items.contains { $0.name.localizedCaseInsensitiveContains(trimmed) }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if allTemplates.isEmpty {
                    CWEmptyState(
                        symbol: "clock.arrow.circlepath",
                        title: "No Recent Meals",
                        message: "Meals you log will appear here for quick 1-tap re-logging."
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.cwBackground)
                } else {
                    VStack(spacing: 0) {
                        Picker("Meal", selection: $selectedMealType) {
                            ForEach(MealType.allCases, id: \.self) { type in
                                Text(type.rawValue).tag(type)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)
                        .padding(.vertical, 10)
                        .background(Color.cwBackground)

                        if filteredTemplates.isEmpty {
                            ContentUnavailableView.search(text: searchText)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(Color.cwBackground)
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 10) {
                                    ForEach(filteredTemplates) { template in
                                        recentMealRow(template)
                                    }
                                }
                                .padding(.horizontal)
                                .padding(.vertical, 12)
                            }
                            .background(Color.cwBackground)
                        }
                    }
                }
            }
            .navigationTitle("Recent Meals")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Search past meals")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .preferredColorScheme(store.appTheme.colorScheme)
    }

    private func recentMealRow(_ template: RecentMealTemplate) -> some View {
        Button {
            RecentMealsBuilder.duplicate(
                template: template,
                into: modelContext,
                mealType: selectedMealType,
                date: Date()
            )
            try? modelContext.save()
            onLogged(selectedMealType)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(template.title)
                        .font(.headline)
                        .foregroundStyle(Color.cwTextPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if template.frequencyCount > 1 {
                        Text("\(template.frequencyCount)×")
                            .font(.caption2)
                            .fontWeight(.bold)
                            .foregroundStyle(Color.cwPrimary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.cwSecondary))
                            .fixedSize()
                    }

                    Spacer(minLength: 8)

                    Text("\(Int(template.totalCalories)) kcal")
                        .font(.subheadline)
                        .fontWeight(.bold)
                        .foregroundStyle(Color.cwPrimary)
                        .fixedSize()
                }

                let subtitle = template.subtitle(unitSystem: store.unitSystem)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Color.cwTextSecondary)
                        .lineLimit(1)
                }

                if template.hasMacroData {
                    HStack(spacing: 10) {
                        MacroProportionalBar(
                            proteinCals: template.totalProtein * 4,
                            carbsCals: template.totalCarbs * 4,
                            fatCals: template.totalFat * 9,
                            height: 5
                        )
                        InlineMacroRow(
                            protein: template.totalProtein > 0 ? template.totalProtein : nil,
                            carbs: template.totalCarbs > 0 ? template.totalCarbs : nil,
                            fat: template.totalFat > 0 ? template.totalFat : nil
                        )
                        .fixedSize()
                    }
                    .padding(.top, 2)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .cwSurface(role: .card)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AccessibilityID.RecentMeals.row)
    }
}
