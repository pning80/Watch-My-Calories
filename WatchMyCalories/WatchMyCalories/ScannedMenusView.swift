import SwiftUI
import SwiftData

struct ScannedMenusView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \MenuScan.timestamp, order: .reverse) private var scans: [MenuScan]

    @State private var editMode: EditMode = .inactive
    @ScaledMetric(relativeTo: .largeTitle) private var glyph64: CGFloat = 64

    var body: some View {
        Group {
            if scans.isEmpty {
                emptyState
            } else {
                scanList
            }
        }
        .navigationTitle("Scanned Menus")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !scans.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
            }
        }
        .environment(\.editMode, $editMode)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "menucard")
                .font(.system(size: glyph64))
                .foregroundStyle(Color.cwPrimary.opacity(0.4))
                .accessibilityHidden(true)
            Text("No scanned menus yet")
                .font(.headline)
            Text("Use the Scan Menu tab to photograph a restaurant menu and see calorie estimates.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Spacer()
        }
        .accessibilityIdentifier(AccessibilityID.ScannedMenus.emptyState)
    }

    private var scanList: some View {
        List {
            Section {
                BannerAdView()
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                ForEach(scans) { scan in
                    NavigationLink {
                        MenuScanDetailView(scan: scan)
                    } label: {
                        scanRow(scan)
                    }
                }
                .onDelete(perform: deleteScans)
            }
        }
        .listStyle(.plain)
    }

    private func scanRow(_ scan: MenuScan) -> some View {
        HStack(spacing: 12) {
            if let imageID = scan.imageID, let image = ImageStorage.shared.load(id: imageID) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.cwSurface)
                    .frame(width: 56, height: 56)
                    .overlay(
                        Image(systemName: "menucard")
                            .foregroundStyle(.secondary)
                    )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(scan.restaurantName ?? "Unknown Restaurant")
                    .font(.headline)
                    .lineLimit(1)

                Text(scan.timestamp, format: .dateTime.month().day().year().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("\(scan.items.count) items")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func deleteScans(at offsets: IndexSet) {
        for index in offsets {
            let scan = scans[index]
            if let imageID = scan.imageID {
                _ = ImageStorage.shared.delete(id: imageID)
            }
            modelContext.delete(scan)
        }
    }
}

// MARK: - Detail View

struct MenuScanDetailView: View {
    let scan: MenuScan
    private let decodedItems: [MenuItemResult]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirmation = false
    @State private var showFullScreenImage = false
    @State private var menuImage: UIImage?

    init(scan: MenuScan) {
        self.scan = scan
        self.decodedItems = scan.items
    }

    var body: some View {
        MenuLoggableScrollView(items: decodedItems) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "fork.knife")
                    .font(.title2)
                    .foregroundStyle(Color.cwPrimary)
                Text("Menu Analysis")
                    .font(.system(.title2, design: .serif, weight: .bold))
                    .foregroundStyle(Color.cwPrimary)
            }
            .padding(.top, 20)

            if let name = scan.restaurantName {
                Text(name)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Text(scan.timestamp, format: .dateTime.month().day().year().hour().minute())
                .font(.caption)
                .foregroundStyle(.tertiary)

            // Photo (cached once on appear to avoid main-thread disk I/O during live logging updates)
            if let image = menuImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal)
                    .onTapGesture { showFullScreenImage = true }
                    .fullScreenCover(isPresented: $showFullScreenImage) {
                        FullScreenImageView(image: image)
                    }
            }
        }
        .background(Color.cwBackground)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if menuImage == nil, let imageID = scan.imageID {
                menuImage = ImageStorage.shared.load(id: imageID)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel("Delete scanned menu")
            }
        }
        .confirmationDialog("Delete this scanned menu?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let imageID = scan.imageID {
                    _ = ImageStorage.shared.delete(id: imageID)
                }
                modelContext.delete(scan)
                dismiss()
            }
        }
    }
}

