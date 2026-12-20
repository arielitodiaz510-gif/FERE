import Foundation
import SwiftUI

/// The Mods catalog is backed by the same transactional patch engine used by
/// the Patch tab. Each switch applies or restores one replacement file.
struct ModsView: View {
    fileprivate enum ModCategory: String, CaseIterable, Identifiable {
        case all = "ALL"
        case unlocked = "UNLOCKED"
        case locked = "LOCKED"

        var id: String { rawValue }
    }

    fileprivate struct ModItem: Identifiable {
        let id: String
        let projectID: UUID
        let title: String
        let icon: String
        let description: String
        let version: String
        let category: ModCategory
        let folder: String
        let replacementFilename: String
    }

    @Environment(\.appLanguage) private var language
    @State private var selectedMode = "AIM"
    @State private var selectedCategory: ModCategory = .all
    @State private var searchText = ""
    @State private var enabledMods: Set<String> = []
    @State private var busyMods: Set<String> = []
    @State private var operationAlert: PatchStoreAlert?

    private static let targetBundleID = "com.dts.freefireth"
    private static let targetPath = "Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer.dPZCmLmuumo4oaLW5H6oNbHz1EI~3D"
    private static let replacementFilename = "assetindexer.dPZCmLmuumo4oaLW5H6oNbHz1EI~3D"

    private static let modDefinitions: [ModItem] = [
        ModItem(
            id: "aim-neck",
            projectID: UUID(uuidString: "EC000000-0000-4000-8000-000000000001")!,
            title: "AIM NECK",
            icon: "scope",
            description: "Replace the Body asset.",
            version: "v1.0",
            category: .unlocked,
            folder: "Patches Body",
            replacementFilename: replacementFilename
        ),
        ModItem(
            id: "aim-drag",
            projectID: UUID(uuidString: "EC000000-0000-4000-8000-000000000002")!,
            title: "AIM DRAG",
            icon: "circle",
            description: "Replace the Head asset.",
            version: "v1.0",
            category: .unlocked,
            folder: "Patches Head",
            replacementFilename: replacementFilename
        ),
        ModItem(
            id: "aim-body",
            projectID: UUID(uuidString: "EC000000-0000-4000-8000-000000000003")!,
            title: "AIM BODY",
            icon: "bolt.fill",
            description: "Replace the Magic asset.",
            version: "v1.0",
            category: .locked,
            folder: "Patches Magic",
            replacementFilename: replacementFilename
        )
    ]

    private let modes = ["AIM", "AIM ANTENNA"]

    private var mods: [ModItem] { Self.modDefinitions }

    private var filteredMods: [ModItem] {
        mods.filter { item in
            let matchesCategory = selectedCategory == .all || item.category == selectedCategory
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchesSearch = query.isEmpty
                || item.title.lowercased().contains(query)
                || item.description.lowercased().contains(query)
            return matchesCategory && matchesSearch
        }
    }

    var body: some View {
        ZStack {
            ModsBackground()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    modePicker
                    searchField
                    categoryPicker

                    LazyVStack(spacing: 12) {
                        ForEach(filteredMods) { item in
                            ModCard(
                                item: item,
                                isEnabled: enabledMods.contains(item.id),
                                isBusy: busyMods.contains(item.id),
                                onToggle: { toggle(item) }
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
            }
        }
        .preferredColorScheme(.dark)
        .navigationBarHidden(true)
        .onAppear(perform: refreshAppliedMods)
        .alert(item: $operationAlert) { alert in
            Alert(
                title: Text(language.text(alert.titleKey)),
                message: Text(alert.message(language: language)),
                dismissButton: .default(Text(language.text("common.ok")))
            )
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Mods")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("XENONZA PREMIUM · TRANSACTIONAL PATCH ENGINE")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.45)
                    .foregroundStyle(Color.white.opacity(0.42))
            }

            Spacer(minLength: 12)

            Text("LIVE API")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(0.35)
                .foregroundStyle(Color.white.opacity(0.62))
                .padding(.horizontal, 15)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.09), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.06), lineWidth: 1))
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 14)
    }

    private var modePicker: some View {
        HStack(spacing: 8) {
            ForEach(modes, id: \.self) { mode in
                Button {
                    selectedMode = mode
                } label: {
                    Text(mode)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(selectedMode == mode ? Color.black : Color.white.opacity(0.62))
                        .padding(.horizontal, 18)
                        .frame(height: 36)
                        .background(
                            selectedMode == mode ? Color.white : Color.white.opacity(0.09),
                            in: Capsule()
                        )
                        .overlay(Capsule().stroke(Color.white.opacity(selectedMode == mode ? 0.9 : 0.08), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 34)
        .padding(.bottom, 12)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.38))
            TextField("Search mods", text: $searchText)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(.white)
                .tint(.white)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.white.opacity(0.45))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 15)
        .frame(height: 46)
        .background(Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.1), lineWidth: 1))
        .padding(.horizontal, 34)
        .padding(.bottom, 12)
    }

    private var categoryPicker: some View {
        HStack(spacing: 6) {
            ForEach(ModCategory.allCases) { category in
                Button {
                    selectedCategory = category
                } label: {
                    Text(category.rawValue)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .tracking(0.3)
                        .foregroundStyle(selectedCategory == category ? Color.black : Color.white.opacity(0.58))
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(selectedCategory == category ? Color.white : Color.white.opacity(0.08), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(selectedCategory == category ? 0.9 : 0.07), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 34)
        .padding(.bottom, 10)
    }

    private func refreshAppliedMods() {
        enabledMods = Set(mods.compactMap { item in
            DevicePatchService.latestReceipt(projectID: item.projectID) == nil ? nil : item.id
        })
    }

    private func toggle(_ item: ModItem) {
        guard busyMods.isEmpty else { return }
        let turningOff = enabledMods.contains(item.id)
        busyMods.insert(item.id)
        let projectID = item.projectID
        let modID = item.id
        let folder = item.folder
        let replacementFilename = item.replacementFilename
        let targetBundleID = Self.targetBundleID
        let targetPath = Self.targetPath

        Task.detached(priority: .userInitiated) {
            do {
                if turningOff {
                    guard let receipt = DevicePatchService.latestReceipt(projectID: projectID) else {
                        throw PatchPackageError.restoreFailed
                    }
                    try DevicePatchService.restore(receipt: receipt)
                } else {
                    let activeOtherMod = Self.modDefinitions.first { definition in
                        definition.projectID != projectID
                            && DevicePatchService.latestReceipt(projectID: definition.projectID) != nil
                    }
                    if activeOtherMod != nil {
                        throw PatchPackageError.targetOccupied(Self.targetBundleID + "/" + Self.targetPath)
                    }
                    let project = try Self.makeProject(
                        projectID: projectID,
                        name: modID,
                        bundleID: targetBundleID,
                        relativePath: targetPath,
                        folder: folder,
                        replacementFilename: replacementFilename
                    )
                    _ = try DevicePatchService.apply(project: project)
                }

                await MainActor.run {
                    busyMods.remove(item.id)
                    refreshAppliedMods()
                    operationAlert = PatchStoreAlert(
                        titleKey: "common.done",
                        messageKey: turningOff ? "patch.restored_message" : "patch.applied_message"
                    )
                }
            } catch let error as PatchPackageError {
                await MainActor.run {
                    busyMods.remove(item.id)
                    refreshAppliedMods()
                    operationAlert = PatchStoreAlert(
                        titleKey: "common.failed",
                        messageKey: error.localizationKey,
                        messageArgument: error.localizationArgument
                    )
                }
            } catch {
                await MainActor.run {
                    busyMods.remove(item.id)
                    refreshAppliedMods()
                    operationAlert = PatchStoreAlert(
                        titleKey: "common.failed",
                        messageKey: "patch.error.apply"
                    )
                }
            }
        }
    }

    private static func makeProject(
        projectID: UUID,
        name: String,
        bundleID: String,
        relativePath: String,
        folder: String,
        replacementFilename: String
    ) throws -> PatchProject {
        guard let folderURL = bundledPatchFolderURL(folder),
              let replacementData = try? Data(contentsOf: folderURL.appendingPathComponent(replacementFilename)) else {
            throw PatchPackageError.invalidProject
        }
        return PatchProject(
            id: projectID,
            name: name,
            author: "3106 Mods",
            bundleIdentifiers: [bundleID],
            rules: [PatchRule(
                bundleID: bundleID,
                relativePath: relativePath,
                replacementFilename: replacementFilename,
                replacementData: replacementData
            )]
        )
    }

    private static func bundledPatchFolderURL(_ folder: String) -> URL? {
        if let packaged = Bundle.main.url(forResource: "PatchesSystem", withExtension: nil) {
            let url = packaged.appendingPathComponent("Patches").appendingPathComponent(folder)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        let subdirectory = "PatchesSystem/Patches/\(folder)"
        return Bundle.main.url(forResource: replacementFilename, withExtension: nil, subdirectory: subdirectory)?.deletingLastPathComponent()
    }
}

private struct ModCard: View {
    let item: ModsView.ModItem
    let isEnabled: Bool
    let isBusy: Bool
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                Image(systemName: item.icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.86))
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("\(item.description) · \(item.version)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.43))
                    .lineLimit(1)
                Text(isBusy ? "WORKING" : (isEnabled ? "ON" : "OFF"))
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(isBusy ? Color.yellow.opacity(0.9) : (isEnabled ? Color.green.opacity(0.9) : Color.white.opacity(0.36)))
            }

            Spacer(minLength: 4)

            Button(action: onToggle) {
                ZStack(alignment: isEnabled ? .trailing : .leading) {
                    Capsule()
                        .fill(isEnabled ? Color.white.opacity(0.82) : Color.black.opacity(0.22))
                        .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1))
                    if isBusy {
                        ProgressView()
                            .tint(.white)
                            .frame(width: 28, height: 28)
                            .padding(3)
                    } else {
                        Circle()
                            .fill(isEnabled ? Color.black.opacity(0.8) : Color.white)
                            .frame(width: 28, height: 28)
                            .padding(3)
                    }
                }
                .frame(width: 52, height: 34)
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
            .accessibilityLabel("Toggle \(item.title)")
            .accessibilityValue(isEnabled ? "On" : "Off")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.1), lineWidth: 1))
    }
}

private struct ModsBackground: View {
    var body: some View {
        ZStack {
            Color(red: 0.055, green: 0.055, blue: 0.06)
            Circle()
                .fill(Color.white.opacity(0.025))
                .frame(width: 300, height: 300)
                .blur(radius: 2)
                .offset(x: 130, y: -250)
            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.2)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}
