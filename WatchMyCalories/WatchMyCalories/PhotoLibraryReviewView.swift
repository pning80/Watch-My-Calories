import SwiftUI
import PhotosUI

struct PhotoLibraryReviewView: View {
    var onImagesCaptured: ([UIImage], MealType, Date) -> Void
    var onCancel: () -> Void
    var appColorScheme: ColorScheme = .light

    private enum PhotoLibrarySheet: String, Identifiable {
        case disclaimer
        case datePicker
        var id: String { rawValue }
    }

    @State private var selectedItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var selectedDate: Date = Date()
    @State private var selectedMealType: MealType = MealType.from(date: Date())
    @State private var hasManuallySelectedMealType = false
    @State private var showPicker = true
    @State private var activeSheet: PhotoLibrarySheet?
    @ObservedObject private var store = SettingsStore.shared

    private var mealTypeBinding: Binding<MealType> {
        Binding(
            get: { selectedMealType },
            set: { newValue in
                selectedMealType = newValue
                hasManuallySelectedMealType = true
            }
        )
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let image = selectedImage {
                GeometryReader { geometry in
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                }
                .ignoresSafeArea()

                VStack {
                    Spacer()

                    // Relative EXIF / selected date pill
                    Button {
                        activeSheet = .datePicker
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "calendar")
                                .font(.caption.weight(.semibold))
                            Text(formattedDatePill(for: selectedDate))
                                .font(.caption)
                                .fontWeight(.semibold)
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .opacity(0.8)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .overlay(
                            Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 10)
                    .accessibilityLabel("Meal date, \(formattedDatePill(for: selectedDate))")
                    .accessibilityHint("Double tap to change date and time")
                    .accessibilityIdentifier(AccessibilityID.PhotoLibrary.datePicker)

                    MealTypePicker(selection: mealTypeBinding)
                        .padding(.bottom, 16)

                    HStack(spacing: 40) {
                        Button(action: {
                            withAnimation {
                                selectedImage = nil
                                selectedItem = nil
                                let now = Date()
                                selectedDate = now
                                selectedMealType = MealType.from(date: now)
                                hasManuallySelectedMealType = false
                                showPicker = true
                            }
                        }) {
                            Label("Reselect", systemImage: "arrow.counterclockwise")
                                .font(.body)
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 14)
                                .background(Capsule().fill(Color.white.opacity(0.25)))
                        }
                        .accessibilityIdentifier(AccessibilityID.PhotoLibrary.chooseAgainButton)

                        Button(action: {
                            onImagesCaptured([image], selectedMealType, selectedDate)
                        }) {
                            Label("Use", systemImage: "checkmark")
                                .font(.body)
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 14)
                                .background(Capsule().fill(Color.cwAccent))
                                .shadow(radius: 4)
                        }
                        .accessibilityIdentifier(AccessibilityID.PhotoLibrary.usePhotoButton)
                    }
                    .padding(.bottom, 50)
                }
            }
        }
        .photosPicker(isPresented: $showPicker, selection: $selectedItem, matching: .images)
        .onChange(of: selectedItem) { _, newItem in
            guard let newItem else { return }
            newItem.loadTransferable(type: Data.self) { result in
                DispatchQueue.main.async {
                    if case .success(let data) = result, let data, let uiImage = UIImage(data: data) {
                        selectedImage = uiImage
                        let photoDate = ExifDateParser.extractCreationDate(from: data) ?? Date()
                        selectedDate = photoDate
                        selectedMealType = MealType.from(date: photoDate)
                        hasManuallySelectedMealType = false
                        if !store.hasSeenEstimateDisclaimer {
                            activeSheet = .disclaimer
                        }
                    } else {
                        selectedItem = nil
                        showPicker = true
                    }
                }
            }
        }
        .onChange(of: selectedDate) { _, newDate in
            if !hasManuallySelectedMealType {
                selectedMealType = MealType.from(date: newDate)
            }
        }
        .onChange(of: showPicker) { _, isShowing in
            if !isShowing && selectedItem == nil {
                onCancel()
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .disclaimer:
                CalorieDisclaimerSheet { dontShowAgain in
                    if dontShowAgain {
                        store.dismissEstimateDisclaimer()
                    }
                    activeSheet = nil
                }
                .preferredColorScheme(appColorScheme)

            case .datePicker:
                NavigationStack {
                    ScrollView {
                        VStack(spacing: 16) {
                            DatePicker(
                                "Meal Date & Time",
                                selection: $selectedDate,
                                in: ...max(Date(), selectedDate),
                                displayedComponents: [.date, .hourAndMinute]
                            )
                            .datePickerStyle(.graphical)
                            .tint(Color.cwPrimary)
                            .padding(.horizontal)

                            Button {
                                selectedDate = Date()
                                activeSheet = nil
                            } label: {
                                Text("Set to Today")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(Color.cwPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(Color.cwSecondary)
                                    .clipShape(RoundedRectangle(cornerRadius: CWRadius.tile, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal)
                            .padding(.bottom)
                        }
                    }
                    .background(Color.cwBackground)
                    .navigationTitle("Meal Date & Time")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { activeSheet = nil }
                                .fontWeight(.semibold)
                        }
                    }
                }
                .presentationDetents([.medium, .large])
                .preferredColorScheme(appColorScheme)
            }
        }
    }

    private func formattedDatePill(for date: Date) -> String {
        let timeStr = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) {
            return "Today, \(timeStr)"
        } else if Calendar.current.isDateInYesterday(date) {
            return "Yesterday, \(timeStr)"
        } else {
            let dayStr = date.formatted(.dateTime.month(.abbreviated).day())
            return "\(dayStr), \(timeStr)"
        }
    }
}
