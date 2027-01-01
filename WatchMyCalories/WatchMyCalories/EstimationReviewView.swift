import SwiftUI
import SwiftData

struct EstimationReviewView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let images: [Data]
    let captureDate: Date
    let mealType: MealType
    var onDone: (MealType?, Date) -> Void = { _, _ in }

    @ObservedObject private var store = SettingsStore.shared

    @State private var result: EstimationResult? = nil
    @State private var isLoading: Bool = true
    @State private var showDetails: Bool = false
    @State private var showConsentSheet: Bool = false

    // Auto-save & live interactive editing state
    @State private var isSaved: Bool = false
    @State private var savedEntries: [FoodEntry] = []
    @State private var savedImageID: UUID? = nil
    @State private var baseItems: [UUID: EstimationItem] = [:]
    @State private var portionPreset: PortionPreset = .standard
    @State private var entryToEdit: FoodEntry? = nil
    @State private var lastRemovedItem: RemovedScanItem? = nil

    private struct RemovedScanItem: Equatable {
        let id = UUID()
        let baseItem: EstimationItem
        let originalIndex: Int
        let name: String
        let mealName: String?
        let mealType: MealType
        let timestamp: Date

        static func == (lhs: RemovedScanItem, rhs: RemovedScanItem) -> Bool {
            lhs.id == rhs.id
        }
    }

    // Ad + deferred results state
    @StateObject private var adLoader = NativeAdLoader()
    @State private var estimationComplete: Bool = false
    @State private var pendingResult: EstimationResult? = nil
    @State private var pendingError: String? = nil
    @State private var estimationTask: Task<Void, Never>? = nil

    // Dynamic Type scaling for decorative status glyphs
    @ScaledMetric(relativeTo: .largeTitle) private var glyph64: CGFloat = 64
    @ScaledMetric(relativeTo: .largeTitle) private var glyph40: CGFloat = 40
    @ScaledMetric(relativeTo: .largeTitle) private var glyph24: CGFloat = 24

    private var isRateLimited: Bool {
        pendingError?.starts(with: "Too many requests") ?? false
    }

    private var liveTotalCalories: Double {
        savedEntries.reduce(0) { $0 + $1.calories }
    }

    private var liveTotalProtein: Double {
        savedEntries.compactMap(\.protein).reduce(0, +)
    }

    private var liveTotalCarbs: Double {
        savedEntries.compactMap(\.carbs).reduce(0, +)
    }

    private var liveTotalFat: Double {
        savedEntries.compactMap(\.fat).reduce(0, +)
    }

    var body: some View {
        Group {
            if isLoading {
                VStack(spacing: 0) {
                    // Top: App heading
                    HStack(spacing: 12) {
                        Image("MiniAppIcon")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 32, height: 32)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                        Text("Watch My Calories")
                            .font(.system(.title3, design: .serif, weight: .bold))
                            .foregroundStyle(Color.cwPrimary)
                    }
                    .padding(.top, 24)
                    .padding(.bottom, 20)

                    // Middle: Native ad area
                    if let nativeAd = adLoader.nativeAd {
                        NativeAdContentView(nativeAd: nativeAd)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 250)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 4)
                            .padding(.horizontal)
                            .accessibilityIdentifier(AccessibilityID.Ads.native)
                    } else if !AdManager.isUITestingMode && AdManager.shared.canRequestAds {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.cwSurface)
                            .frame(maxWidth: .infinity)
                            .frame(height: 250)
                            .overlay(
                                ProgressView()
                                    .tint(Color.gray.opacity(0.5))
                            )
                            .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 4)
                            .padding(.horizontal)
                    }

                    Spacer()

                    // Bottom: Progress / View Results / Inline Error
                    VStack(spacing: 10) {
                        if !estimationComplete {
                            ProgressView()
                                .controlSize(.large)
                                .tint(Color.cwPrimary)
                            Text("Analyzing food...")
                                .font(.headline)
                                .foregroundStyle(Color.cwTextSecondary)
                        } else if pendingError != nil {
                            // Inline error UI
                            HStack(spacing: 8) {
                                Image(systemName: isRateLimited ? "clock.fill" : "exclamationmark.triangle.fill")
                                    .font(.system(size: glyph24))
                                    .foregroundStyle(isRateLimited ? Color.cwPrimary : Color.cwWarning)
                                    .accessibilityHidden(true)

                                Text(isRateLimited ? "Too Many Requests" : "Analysis Failed")
                                    .font(.headline)
                                    .foregroundStyle(Color.cwTextPrimary)
                            }

                            Text(isRateLimited ? (pendingError ?? "") : "We couldn't analyze the image. Please try again.")
                                .font(.subheadline)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(Color.cwTextSecondary)

                            if showDetails, let errorText = pendingError {
                                ScrollView {
                                    Text(errorText)
                                        .font(.caption)
                                        .fontDesign(.monospaced)
                                        .foregroundStyle(Color.cwOverGoal)
                                        .padding()
                                        .background(Color.red.opacity(0.1))
                                        .cornerRadius(8)
                                }
                                .frame(maxHeight: 120)
                                .padding(.horizontal)
                            }

                            Button(showDetails ? "Hide Details" : "Show Details") {
                                withAnimation { showDetails.toggle() }
                            }
                            .font(.footnote)
                            .foregroundStyle(Color.cwLink)

                            HStack(spacing: 16) {
                                Button("Try Again") {
                                        estimationTask?.cancel()
                                        estimationTask = Task { await estimate() }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(Color.cwPrimary)
                                    .accessibilityIdentifier(AccessibilityID.EstimationReview.tryAgainButton)

                                Button("Cancel") { dismiss() }
                                    .foregroundStyle(Color.cwTextSecondary)
                                    .accessibilityIdentifier(AccessibilityID.EstimationReview.cancelButton)
                            }
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: glyph40))
                                .foregroundStyle(Color.cwPrimary)
                                .accessibilityHidden(true)
                            Text("Analysis complete!")
                                .font(.headline)
                                .foregroundStyle(Color.cwTextPrimary)

                            Button {
                                result = pendingResult
                                isLoading = false
                            } label: {
                                Text("View Results")
                            }
                            .buttonStyle(CWPrimaryButtonStyle())
                            .padding(.horizontal, 40)
                            .accessibilityIdentifier(AccessibilityID.Ads.viewResultsButton)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }
                    }
                    .frame(minHeight: 140)
                    .padding(.bottom, 40)
                    .animation(.easeInOut(duration: 0.3), value: estimationComplete)
                }
                // The state containers below use `.accessibilityElement(children: .contain)`:
                // without it a container's identifier is inherited by every descendant and
                // overwrites the buttons' own identifiers (e.g. "View Results" was exposed as
                // "review_loading"). The identifier switches with the rendered state:
                //   - "review_error" when the error UI is showing
                //   - "review_loading" otherwise (initial spinner, success-loading branch)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(
                    estimationComplete && pendingError != nil
                        ? AccessibilityID.EstimationReview.errorView
                        : AccessibilityID.EstimationReview.loadingView
                )
            } else if let result {
                if result.items.isEmpty {
                    // No food detected
                    VStack(spacing: 16) {
                        Image(systemName: "fork.knife.circle")
                            .font(.system(size: glyph64))
                            .foregroundStyle(Color.cwTextSecondary)
                            .accessibilityHidden(true)

                        Text("No Food Detected")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundStyle(Color.cwTextPrimary)

                        Text("We couldn't identify any food items in this photo. Try taking a clearer photo.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Color.cwTextSecondary)

                        VStack(spacing: 12) {
                            Button("Retake Photo") { dismiss() }
                                .buttonStyle(.borderedProminent)
                                .tint(Color.cwPrimary)
                                .accessibilityIdentifier(AccessibilityID.EstimationReview.tryAgainButton)

                            Button("Cancel") {
                                onDone(nil, captureDate)
                                dismiss()
                            }
                                .foregroundStyle(Color.cwTextSecondary)
                                .accessibilityIdentifier(AccessibilityID.EstimationReview.cancelButton)
                        }
                        .padding(.top, 8)
                    }
                    .padding()
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier(AccessibilityID.EstimationReview.noFoodView)
                } else {
                    VStack(spacing: 0) {
                        ScrollView {
                            VStack(spacing: 20) {
                                Image(systemName: savedEntries.isEmpty ? "trash.circle.fill" : "checkmark.circle.fill")
                                    .font(.system(size: glyph64))
                                    .foregroundStyle(savedEntries.isEmpty ? Color.cwTextSecondary : Color.cwPrimary)
                                    .transition(.scale.combined(with: .opacity))
                                    .accessibilityHidden(true)

                                Text(savedEntries.isEmpty ? "All Items Removed" : "Logged Successfully!")
                                    .font(.title2)
                                    .fontWeight(.bold)
                                    .foregroundStyle(Color.cwTextPrimary)

                                if savedEntries.isEmpty {
                                    Text("Tap Undo below to restore the last item, or Done to finish.")
                                        .font(.subheadline)
                                        .foregroundStyle(Color.cwTextSecondary)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal)
                                } else {
                                    // Portion multiplier bar
                                    portionBar
                                        .padding(.horizontal)

                                    VStack(spacing: 12) {
                                        ForEach(savedEntries) { entry in
                                            interactiveItemCard(entry)
                                        }

                                        // Live total summary card
                                        VStack(spacing: 10) {
                                            Text("Total Added")
                                                .font(.headline)
                                                .foregroundStyle(Color.cwTextPrimary)

                                            Text("\(Int(liveTotalCalories)) kcal")
                                                .font(.title2)
                                                .fontWeight(.bold)
                                                .foregroundStyle(Color.cwAccent)
                                                .contentTransition(.numericText())

                                            if liveTotalProtein > 0 || liveTotalCarbs > 0 || liveTotalFat > 0 {
                                                let proteinCals = liveTotalProtein * 4
                                                let carbsCals = liveTotalCarbs * 4
                                                let fatCals = liveTotalFat * 9
                                                let totalMacroCals = proteinCals + carbsCals + fatCals

                                                Divider()

                                                HStack(spacing: 0) {
                                                    macroLabel("Protein", grams: liveTotalProtein, cals: proteinCals, totalCals: totalMacroCals, color: .cwMacroProtein)
                                                    Spacer()
                                                    macroLabel("Carbs", grams: liveTotalCarbs, cals: carbsCals, totalCals: totalMacroCals, color: .cwMacroCarbs)
                                                    Spacer()
                                                    macroLabel("Fat", grams: liveTotalFat, cals: fatCals, totalCals: totalMacroCals, color: .cwMacroFat)
                                                }

                                                MacroProportionalBar(
                                                    proteinCals: proteinCals,
                                                    carbsCals: carbsCals,
                                                    fatCals: fatCals,
                                                    height: 10
                                                )
                                                .padding(.top, 4)
                                            }
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding()
                                        .background(Color.cwSecondary)
                                        .clipShape(RoundedRectangle(cornerRadius: 16))
                                    }
                                    .padding(.horizontal)
                                }
                            }
                            .padding()
                        }

                        if let removed = lastRemovedItem {
                            HStack(spacing: 12) {
                                Image(systemName: "arrow.uturn.backward.circle.fill")
                                    .foregroundStyle(Color.cwPrimary)

                                Text("Removed \(removed.name)")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                    .foregroundStyle(Color.cwTextPrimary)
                                    .lineLimit(1)

                                Spacer(minLength: 8)

                                Button("Undo") {
                                    withAnimation(.snappy) {
                                        undoRemove()
                                    }
                                }
                                .font(.caption)
                                .fontWeight(.bold)
                                .foregroundStyle(Color.cwPrimary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color.cwSurface)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }

                        Divider()

                        Button("Done") {
                            cleanupImageIfEmpty()
                            try? modelContext.save()
                            if savedEntries.isEmpty {
                                onDone(nil, captureDate)
                            } else {
                                let finalMeal = savedEntries.first?.mealType ?? mealType
                                let finalDate = savedEntries.first?.timestamp ?? captureDate
                                onDone(finalMeal, finalDate)
                            }
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.cwPrimary)
                        .padding()
                        .accessibilityIdentifier(AccessibilityID.EstimationReview.doneButton)
                    }
                    .animation(.snappy, value: lastRemovedItem)
                    .transition(.opacity)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier(AccessibilityID.EstimationReview.successView)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .onDisappear {
            estimationTask?.cancel()
            estimationTask = nil
            cleanupImageIfEmpty()
        }
        .task {
            if AdManager.shared.canRequestAds {
                adLoader.loadAd()
            }

            switch store.aiConsent {
            case .accepted:
                estimationTask = Task { await estimate() }
            case .notAsked:
                showConsentSheet = true
            case .declined:
                showConsentSheet = true
            }
        }
        .sheet(isPresented: $showConsentSheet) {
            AIConsentSheet(
                onAccept: {
                    store.saveAIConsent(.accepted)
                    showConsentSheet = false
                    isLoading = true
                    estimationTask?.cancel()
                    estimationTask = Task { await estimate() }
                },
                onDecline: {
                    store.saveAIConsent(.declined)
                    showConsentSheet = false
                    dismiss()
                }
            )
        }
        .sheet(item: $entryToEdit) { entry in
            EditFoodEntryView(entry: entry, onSave: {
                syncAfterManualEdit(entry)
            })
        }
    }

    // MARK: - Interactive Result Subviews

    private var portionBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Portion Size")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(Color.cwTextSecondary)

            HStack(spacing: 6) {
                ForEach(PortionPreset.allCases) { preset in
                    Button {
                        withAnimation(.snappy) {
                            applyPortion(preset)
                        }
                    } label: {
                        Text(preset.label)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(portionPreset == preset ? Color.white : Color.cwTextPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.EstimationReview.portionPicker)
    }

    private func interactiveItemCard(_ entry: FoodEntry) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Button {
                entryToEdit = entry
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(entry.name)
                                    .font(.headline)
                                    .foregroundStyle(Color.cwTextPrimary)
                                    .multilineTextAlignment(.leading)

                                Image(systemName: "pencil")
                                    .font(.caption2)
                                    .foregroundStyle(Color.cwTextTertiary)
                            }

                            Text(store.unitSystem.convertQuantity(entry.quantity))
                                .font(.caption)
                                .foregroundStyle(Color.cwTextSecondary)
                        }

                        Spacer(minLength: 8)

                        Text("\(Int(entry.calories)) kcal")
                            .fontWeight(.bold)
                            .foregroundStyle(Color.cwPrimary)
                            .fixedSize()
                            .contentTransition(.numericText())
                    }

                    CompactMacroRow(
                        protein: entry.protein,
                        carbs: entry.carbs,
                        fat: entry.fat
                    )
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Double tap to edit item")

            Button {
                withAnimation(.snappy) {
                    removeEntry(entry)
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Color.cwTextTertiary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(entry.name)")
            .accessibilityIdentifier(AccessibilityID.EstimationReview.removeItemButton)
        }
        .padding(.leading)
        .padding(.trailing, 4)
        .padding(.vertical, 12)
        .cwSurface(role: .row)
    }

    // MARK: - Estimation & Live Editing Logic

    private func estimate() async {
        isLoading = true
        pendingError = nil
        estimationComplete = false
        showDetails = false
        isSaved = false
        savedEntries = []
        savedImageID = nil
        baseItems = [:]
        portionPreset = .standard
        entryToEdit = nil
        lastRemovedItem = nil

        do {
            let estimation = try await env.estimationService.estimateCalories(images: images)
            guard !Task.isCancelled else { return }

            self.pendingResult = estimation
            if !estimation.items.isEmpty {
                saveToHistory(estimation)
                self.isSaved = true
            }
            self.estimationComplete = true
        } catch {
            guard !Task.isCancelled else { return }
            self.pendingError = error.localizedDescription
            self.estimationComplete = true
        }
    }

    private func applyPortion(_ preset: PortionPreset) {
        portionPreset = preset
        let multiplier = preset.rawValue
        for entry in savedEntries {
            guard let base = baseItems[entry.id] else { continue }
            entry.calories = PortionScaler.scaleCalories(base.calories, by: multiplier)
            entry.quantity = PortionScaler.scaleQuantity(base.quantity, by: multiplier)
            entry.protein = PortionScaler.scaleMacro(base.protein, by: multiplier)
            entry.carbs = PortionScaler.scaleMacro(base.carbs, by: multiplier)
            entry.fat = PortionScaler.scaleMacro(base.fat, by: multiplier)
        }
        try? modelContext.save()
    }

    private func syncAfterManualEdit(_ editedEntry: FoodEntry) {
        let multiplier = portionPreset.rawValue
        let oldBase = baseItems[editedEntry.id] ?? EstimationItem(
            name: editedEntry.name,
            quantity: PortionScaler.normalizeQuantity(editedEntry.quantity, fromMultiplier: multiplier),
            calories: max(0, editedEntry.calories / multiplier),
            confidence: 1.0,
            protein: editedEntry.protein.map { max(0, $0 / multiplier) },
            carbs: editedEntry.carbs.map { max(0, $0 / multiplier) },
            fat: editedEntry.fat.map { max(0, $0 / multiplier) }
        )

        // Zero-drift base sync: preserve original unrounded base values for any field the user did not alter.
        let expectedCalories = PortionScaler.scaleCalories(oldBase.calories, by: multiplier)
        let newBaseCalories = abs(editedEntry.calories - expectedCalories) < 0.001
            ? oldBase.calories
            : max(0, editedEntry.calories / multiplier)

        let expectedProtein = PortionScaler.scaleMacro(oldBase.protein, by: multiplier)
        let newBaseProtein: Double? = (editedEntry.protein == expectedProtein)
            ? oldBase.protein
            : editedEntry.protein.map { max(0, $0 / multiplier) }

        let expectedCarbs = PortionScaler.scaleMacro(oldBase.carbs, by: multiplier)
        let newBaseCarbs: Double? = (editedEntry.carbs == expectedCarbs)
            ? oldBase.carbs
            : editedEntry.carbs.map { max(0, $0 / multiplier) }

        let expectedFat = PortionScaler.scaleMacro(oldBase.fat, by: multiplier)
        let newBaseFat: Double? = (editedEntry.fat == expectedFat)
            ? oldBase.fat
            : editedEntry.fat.map { max(0, $0 / multiplier) }

        let expectedQuantity = PortionScaler.scaleQuantity(oldBase.quantity, by: multiplier)
        let newBaseQuantity = (editedEntry.quantity == expectedQuantity)
            ? oldBase.quantity
            : PortionScaler.normalizeQuantity(editedEntry.quantity, fromMultiplier: multiplier)

        baseItems[editedEntry.id] = EstimationItem(
            id: oldBase.id,
            name: editedEntry.name,
            quantity: newBaseQuantity,
            calories: newBaseCalories,
            confidence: oldBase.confidence,
            protein: newBaseProtein,
            carbs: newBaseCarbs,
            fat: newBaseFat
        )

        // Keep sibling items in the scanned meal cohesive if meal type or timestamp changed.
        for (idx, sibling) in savedEntries.enumerated() where sibling.id != editedEntry.id {
            sibling.mealType = editedEntry.mealType
            if abs(sibling.timestamp.timeIntervalSince(editedEntry.timestamp)) > 0.5 {
                sibling.timestamp = editedEntry.timestamp.addingTimeInterval(Double(idx) * 0.001)
            }
        }
        try? modelContext.save()
    }

    private func removeEntry(_ entry: FoodEntry) {
        let originalIndex = savedEntries.firstIndex(where: { $0.id == entry.id }) ?? 0
        let multiplier = portionPreset.rawValue
        let baseItem = baseItems[entry.id] ?? EstimationItem(
            name: entry.name,
            quantity: PortionScaler.normalizeQuantity(entry.quantity, fromMultiplier: multiplier),
            calories: max(0, entry.calories / multiplier),
            confidence: 1.0,
            protein: entry.protein.map { max(0, $0 / multiplier) },
            carbs: entry.carbs.map { max(0, $0 / multiplier) },
            fat: entry.fat.map { max(0, $0 / multiplier) }
        )

        lastRemovedItem = RemovedScanItem(
            baseItem: baseItem,
            originalIndex: originalIndex,
            name: entry.name,
            mealName: entry.mealName,
            mealType: entry.mealType,
            timestamp: entry.timestamp
        )

        savedEntries.removeAll { $0.id == entry.id }
        baseItems.removeValue(forKey: entry.id)
        modelContext.delete(entry)
        try? modelContext.save()

        AccessibilityNotification.Announcement("Removed \(entry.name)").post()
    }

    private func undoRemove() {
        guard let snapshot = lastRemovedItem else { return }
        let multiplier = portionPreset.rawValue

        // Inherit any meal metadata edits made on surviving siblings while this item was removed.
        let currentMealName = savedEntries.first?.mealName ?? snapshot.mealName
        let currentMealType = savedEntries.first?.mealType ?? snapshot.mealType
        let currentTimestamp = savedEntries.first?.timestamp ?? snapshot.timestamp

        let restored = FoodEntry(
            name: snapshot.baseItem.name,
            calories: PortionScaler.scaleCalories(snapshot.baseItem.calories, by: multiplier),
            quantity: PortionScaler.scaleQuantity(snapshot.baseItem.quantity, by: multiplier),
            timestamp: currentTimestamp,
            protein: PortionScaler.scaleMacro(snapshot.baseItem.protein, by: multiplier),
            carbs: PortionScaler.scaleMacro(snapshot.baseItem.carbs, by: multiplier),
            fat: PortionScaler.scaleMacro(snapshot.baseItem.fat, by: multiplier),
            imageID: savedImageID,
            mealName: currentMealName,
            mealType: currentMealType
        )
        modelContext.insert(restored)
        try? modelContext.save()

        baseItems[restored.id] = snapshot.baseItem
        let insertIndex = min(snapshot.originalIndex, savedEntries.count)
        savedEntries.insert(restored, at: insertIndex)
        lastRemovedItem = nil

        AccessibilityNotification.Announcement("Restored \(snapshot.name)").post()
    }

    private func cleanupImageIfEmpty() {
        guard isSaved, savedEntries.isEmpty, let imageID = savedImageID else { return }
        ImageStorage.shared.deleteIfUnreferenced(
            imageID: imageID,
            excluding: [],
            in: modelContext
        )
        savedImageID = nil
    }

    private func macroLabel(_ label: String, grams: Double, cals: Double, totalCals: Double, color: Color) -> some View {
        let pct = totalCals > 0 ? Int((cals / totalCals * 100).rounded()) : 0
        return VStack(spacing: 2) {
            HStack(spacing: 4) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text("\(Int(grams))g")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundStyle(Color.cwTextPrimary)
            Text("\(pct)%")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func saveToHistory(_ result: EstimationResult) {
        var imageID: UUID? = nil
        if let firstImageData = images.first {
            let id = UUID()
            if ImageStorage.shared.save(firstImageData, id: id) {
                imageID = id
            }
        }
        self.savedImageID = imageID

        var createdEntries: [FoodEntry] = []
        var newBaseItems: [UUID: EstimationItem] = [:]

        for (idx, item) in result.items.enumerated() {
            let entry = FoodEntry(
                name: item.name,
                calories: item.calories,
                quantity: item.quantity,
                timestamp: captureDate.addingTimeInterval(Double(idx) * 0.001),
                protein: item.protein,
                carbs: item.carbs,
                fat: item.fat,
                imageID: imageID,
                mealName: result.mealName,
                mealType: mealType
            )
            modelContext.insert(entry)
            createdEntries.append(entry)
            newBaseItems[entry.id] = item
        }

        self.savedEntries = createdEntries
        self.baseItems = newBaseItems
        try? modelContext.save()
    }
}



