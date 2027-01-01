import SwiftUI

struct MenuItemCard: View {
    let item: MenuItemResult
    let budget: CalorieBudget?
    let loggedCount: Int
    let onQuickLog: () -> Void
    let onLogWithOptions: () -> Void

    private var fitsBudget: Bool {
        budget?.fits(item.calories) ?? false
    }

    private var hasMacros: Bool {
        item.protein != nil || item.carbs != nil || item.fat != nil
    }

    private var logButtonText: String {
        switch loggedCount {
        case 0: return "Log"
        case 1: return "Logged"
        default: return "Logged ×\(loggedCount)"
        }
    }

    private var logButtonIcon: String {
        loggedCount == 0 ? "plus" : "checkmark"
    }

    private var logAccessibilityLabel: String {
        if loggedCount == 0 {
            return "Log \(item.name)"
        }
        return "Log \(item.name) again, logged \(loggedCount) times"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Top row: dish name wraps cleanly; calorie value stays crisp on the trailing edge
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.name)
                    .font(.headline)
                    .foregroundStyle(Color.cwTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 8)

                Text("~\(Int(item.calories)) cal")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.cwPrimary)
                    .fixedSize()
            }

            if let desc = item.description, !desc.isEmpty {
                Text(desc)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Bottom row: macros & budget fit badge on leading; plain 1-tap Log capsule on trailing
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    if hasMacros {
                        HStack(spacing: 14) {
                            if let p = item.protein { macroLabel("Protein", value: p) }
                            if let c = item.carbs { macroLabel("Carbs", value: c) }
                            if let f = item.fat { macroLabel("Fat", value: f) }
                        }
                    }

                    if fitsBudget {
                        Text("Fits budget")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.cwPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.cwSecondary)
                            .clipShape(Capsule())
                    }
                }

                Spacer(minLength: 8)

                Button(action: onQuickLog) {
                    HStack(spacing: 4) {
                        Image(systemName: logButtonIcon)
                            .font(.caption.weight(.bold))
                        Text(logButtonText)
                            .font(.caption)
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(loggedCount > 0 ? Color.white : Color.cwPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        Capsule().fill(loggedCount > 0 ? Color.cwPrimary : Color.cwSecondary)
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .sensoryFeedback(.success, trigger: loggedCount)
                .accessibilityLabel(logAccessibilityLabel)
                .accessibilityIdentifier(AccessibilityID.MenuAnalysis.logItemButton)
            }
            .padding(.top, 2)
        }
        .padding()
        .cwSurface(role: .card)
        .contextMenu {
            Button {
                onLogWithOptions()
            } label: {
                Label("Log with Options…", systemImage: "slider.horizontal.3")
            }
        }
        .accessibilityAction(named: "Log with Options") {
            onLogWithOptions()
        }
    }

    private func macroLabel(_ label: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(Int(value))g")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(Color.cwTextPrimary)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

struct MenuItemLogOptionsSheet: View {
    let item: MenuItemResult
    let onConfirm: (MealType, PortionPreset) -> Void

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = SettingsStore.shared

    @State private var mealType: MealType = MealType.from(date: Date())
    @State private var portionPreset: PortionPreset = .standard

    private var scaledCalories: Double {
        PortionScaler.scaleCalories(item.calories, by: portionPreset.rawValue)
    }

    private var scaledProtein: Double? {
        PortionScaler.scaleMacro(item.protein, by: portionPreset.rawValue)
    }

    private var scaledCarbs: Double? {
        PortionScaler.scaleMacro(item.carbs, by: portionPreset.rawValue)
    }

    private var scaledFat: Double? {
        PortionScaler.scaleMacro(item.fat, by: portionPreset.rawValue)
    }

    private var scaledQuantity: String {
        PortionScaler.scaleQuantity("1 serving", by: portionPreset.rawValue)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                // Live scaled preview
                VStack(spacing: 6) {
                    Text("\(Int(scaledCalories)) kcal")
                        .cwNumeral(.hero)
                        .foregroundStyle(Color.cwPrimary)
                        .contentTransition(.numericText())

                    Text(scaledQuantity)
                        .font(.subheadline)
                        .foregroundStyle(Color.cwTextSecondary)

                    InlineMacroRow(protein: scaledProtein, carbs: scaledCarbs, fat: scaledFat)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.cwSecondary.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: CWRadius.card, style: .continuous))

                // Meal picker
                VStack(alignment: .leading, spacing: 8) {
                    Text("Meal")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.cwTextPrimary)

                    Picker("Meal", selection: $mealType) {
                        ForEach(MealType.allCases, id: \.self) { type in
                            Text(type.rawValue).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                // Portion selector
                VStack(alignment: .leading, spacing: 8) {
                    Text("Portion")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.cwTextPrimary)

                    HStack(spacing: 8) {
                        ForEach(PortionPreset.allCases) { preset in
                            Button {
                                withAnimation(.snappy) {
                                    portionPreset = preset
                                }
                            } label: {
                                Text(preset.label)
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(portionPreset == preset ? Color.white : Color.cwTextPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(
                                        Capsule().fill(portionPreset == preset ? Color.cwPrimary : Color.cwSurface)
                                    )
                                    .overlay(
                                        Capsule().stroke(Color.cwPrimary.opacity(portionPreset == preset ? 0 : 0.2), lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(preset.accessibilityLabel)
                            .accessibilityAddTraits(portionPreset == preset ? [.isSelected] : [])
                        }
                    }
                }

                Spacer(minLength: 0)

                Button {
                    onConfirm(mealType, portionPreset)
                    dismiss()
                } label: {
                    Text("Log Dish")
                }
                .buttonStyle(CWPrimaryButtonStyle())
            }
            .padding()
            .background(Color.cwBackground.ignoresSafeArea())
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
        .preferredColorScheme(store.appTheme.colorScheme)
    }
}
