import SwiftUI
import SwiftData

struct SheetHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct LogFoodSheet: View {
    var onScanFood: () -> Void
    var onChooseFromLibrary: () -> Void
    var onLogManually: () -> Void
    var onQuickLogged: (MealType) -> Void
    var onSeeAllRecent: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query private var recentEntries: [FoodEntry]

    @State private var sheetHeight: CGFloat = 300

    init(
        onScanFood: @escaping () -> Void,
        onChooseFromLibrary: @escaping () -> Void,
        onLogManually: @escaping () -> Void,
        onQuickLogged: @escaping (MealType) -> Void = { _ in },
        onSeeAllRecent: @escaping () -> Void = {}
    ) {
        self.onScanFood = onScanFood
        self.onChooseFromLibrary = onChooseFromLibrary
        self.onLogManually = onLogManually
        self.onQuickLogged = onQuickLogged
        self.onSeeAllRecent = onSeeAllRecent
        var descriptor = FetchDescriptor<FoodEntry>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = 200
        _recentEntries = Query(descriptor)
    }

    private var recentMeals: [RecentMealTemplate] {
        RecentMealsBuilder.build(from: recentEntries, limit: 6)
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollView {
                sheetContent
            }
            .presentationDetents([.medium, .large])
        } else {
            sheetContent
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { newHeight in
                    if newHeight > 0 {
                        sheetHeight = newHeight
                    }
                }
                .presentationDetents([.height(max(sheetHeight, 300))])
        }
    }

    private var sheetContent: some View {
        let recents = recentMeals

        return VStack(spacing: 0) {
            // Handle bar
            Capsule()
                .fill(Color.secondary.opacity(0.3))
                .frame(width: 36, height: 5)
                .padding(.top, 8)
                .padding(.bottom, 20)

            Text("Log Food")
                .font(.system(.title3, design: .serif, weight: .bold))
                .foregroundStyle(Color.cwPrimary)
                .padding(.bottom, 20)

            VStack(spacing: 12) {
                logOptionButton(
                    title: "Scan Food",
                    subtitle: "Take a photo of your meal",
                    icon: "camera.fill",
                    action: onScanFood
                )

                logOptionButton(
                    title: "Choose from Library",
                    subtitle: "Select a photo from your library",
                    icon: "photo.on.rectangle",
                    action: onChooseFromLibrary
                )

                logOptionButton(
                    title: "Log Manually",
                    subtitle: "Enter food details by hand",
                    icon: "square.and.pencil",
                    action: onLogManually
                )
            }
            .padding(.horizontal)
            .padding(.bottom, 16)

            if !recents.isEmpty {
                recentSection(recents)
                    .padding(.bottom, 16)
            }

            BannerAdView()
                .frame(minHeight: 50)
                .padding(.bottom, 24)
        }
    }

    private func recentSection(_ templates: [RecentMealTemplate]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recent")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.cwTextSecondary)

                Spacer()

                Button("See All") {
                    onSeeAllRecent()
                }
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(Color.cwPrimary)
                .accessibilityIdentifier(AccessibilityID.LogFoodSheet.seeAllRecent)
            }
            .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(templates) { template in
                        Button {
                            let targetMeal = MealType.from(date: Date())
                            RecentMealsBuilder.duplicate(
                                template: template,
                                into: modelContext,
                                mealType: targetMeal,
                                date: Date()
                            )
                            try? modelContext.save()
                            onQuickLogged(targetMeal)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 4) {
                                    Text(template.title)
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(Color.cwTextPrimary)
                                        .lineLimit(1)

                                    if template.frequencyCount > 1 {
                                        Text("\(template.frequencyCount)×")
                                            .font(.caption2)
                                            .fontWeight(.bold)
                                            .foregroundStyle(Color.cwPrimary)
                                    }
                                }

                                Text("\(Int(template.totalCalories)) kcal")
                                    .font(.caption2)
                                    .fontWeight(.bold)
                                    .foregroundStyle(Color.cwPrimary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .frame(maxWidth: 160, alignment: .leading)
                            .cwSurface(role: .row)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(template.title), \(Int(template.totalCalories)) kilocalories")
                        .accessibilityIdentifier(AccessibilityID.LogFoodSheet.recentPill)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 2)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.LogFoodSheet.recentSection)
    }

    private func logOptionButton(title: String, subtitle: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(Color.cwPrimary)
                    .frame(width: 44, height: 44)
                    .background(Color.cwPrimary.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.cwTextPrimary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding()
            .cwSurface(role: .card)
        }
        .buttonStyle(.plain)
    }
}
