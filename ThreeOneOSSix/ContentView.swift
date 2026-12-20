import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var selectedTab: TecaTab = .mods
    @AppStorage("teca.theme.v2") private var themeName = TecaTheme.ftm.rawValue
    @AppStorage("teca.interfaceOpacity") private var interfaceOpacity = 0.88
    @AppStorage("teca.enabledModules") private var enabledModulesRaw = ""
    @AppStorage("teca.favoriteModules") private var favoritesRaw = ""
    @State private var events: [TecaEvent] = []
    @State private var localError: String?
    @State private var toast: TecaToast?

    private var theme: TecaTheme {
        TecaTheme(rawValue: themeName) ?? .ftm
    }

    private var enabledModules: Set<String> {
        Set(enabledModulesRaw.split(separator: ",").map { String($0) })
    }

    private var favoriteModules: Set<String> {
        Set(favoritesRaw.split(separator: ",").map { String($0) })
    }

    var body: some View {
        ZStack {
            TecaBackground(theme: theme)

            TecaShell(
                theme: theme,
                opacity: interfaceOpacity,
                selectedTab: $selectedTab
            ) {
                switch selectedTab {
                case .home:
                    TecaHomeView(theme: theme, enabledCount: enabledModules.count)
                case .mods:
                    TecaModsView(
                        theme: theme,
                        opacity: interfaceOpacity,
                        enabledModules: enabledModules,
                        favoriteModules: favoriteModules,
                        onToggle: toggleModule,
                        onFavorite: toggleFavorite
                    )
                case .logs:
                    TecaLogsView(theme: theme, events: events)
                case .settings:
                    TecaSettingsView(
                        theme: theme,
                        themeName: $themeName,
                        opacity: $interfaceOpacity
                    )
                case .support:
                    TecaToolsView(
                        theme: theme,
                        onReset: resetDemo,
                        onOpenSettings: { selectedTab = .settings },
                        onOpenLogs: { selectedTab = .logs }
                    )
                }
            }
            .overlay(alignment: .bottom) {
                if let toast {
                    TecaToastView(message: toast.message, theme: theme)
                        .padding(.bottom, 76)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .id(toast.id)
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(theme.accent)
        .onAppear { syncLocalFiles(reset: false) }
        .alert("Archivos locales", isPresented: Binding(
            get: { localError != nil }, set: { if !$0 { localError = nil } }
        )) { Button("OK") { localError = nil } } message: {
            Text(localError ?? "")
        }
    }

    private func syncLocalFiles(reset: Bool) {
        if let catalog = LocalModCatalog.current, !catalog.isLocal {
            var selection = enabledModules
            let saved = UserDefaults.standard.string(forKey: catalog.selectionKey)
            for profile in PrivateProfile.allCases { selection.remove(profile.id) }
            if !reset, let saved, let profile = PrivateProfile.match(saved), catalog.contains(profile) {
                selection.insert(saved)
            } else {
                UserDefaults.standard.removeObject(forKey: catalog.selectionKey)
            }
            enabledModulesRaw = selection.sorted().joined(separator: ",")
            return
        }
        var active = enabledModules
        for profile in PrivateProfile.allCases { active.remove(profile.id) }
        do {
            if let current = try PrivateProfile.reconcile(reset: reset) {
                active.insert(current.id)
            }
        } catch {
            if reset { localError = error.localizedDescription; return }
        }
        enabledModulesRaw = active.sorted().joined(separator: ",")
    }

    private func toggleModule(_ module: TecaModule) {
        var updated = enabledModules
        let isEnabling = !updated.contains(module.id)
        let profile = PrivateProfile.match(module.id)
        if let profile {
            do {
                guard let catalog = LocalModCatalog.current, catalog.contains(profile) else {
                    throw PrivateProfile.Failure.invalid
                }
                if catalog.isLocal {
                    _ = try PrivateProfile.reconcile(select: isEnabling ? profile : nil, reset: !isEnabling)
                } else if isEnabling {
                    let profileToApply = profile
                    Task.detached(priority: .userInitiated) {
                        do {
                            try PrivateProfile.applyExport(profileToApply)
                            await MainActor.run {
                                self.finishModuleToggle(module, profile: profileToApply, isEnabling: true)
                            }
                        } catch let error as PatchPackageError {
                            await MainActor.run {
                                self.localError = module.title + ": " + error.localizedDescription
                            }
                        } catch {
                            await MainActor.run {
                                self.localError = module.title + ": " + error.localizedDescription
                            }
                        }
                    }
                    return
                } else {
                    let profileToRestore = profile
                    Task.detached(priority: .userInitiated) {
                        do {
                            try PrivateProfile.restoreExport(profileToRestore)
                            await MainActor.run {
                                self.finishModuleToggle(module, profile: profileToRestore, isEnabling: false)
                            }
                        } catch let error as PatchPackageError {
                            await MainActor.run {
                                self.localError = module.title + ": " + error.localizedDescription
                            }
                        } catch {
                            await MainActor.run {
                                self.localError = module.title + ": " + error.localizedDescription
                            }
                        }
                    }
                    return
                }
                for other in PrivateProfile.allCases { updated.remove(other.id) }
            }
            catch {
                localError = module.title + ": " + error.localizedDescription
                return
            }
        }
        finishModuleToggle(module, profile: profile, isEnabling: isEnabling)
    }

    private func finishModuleToggle(_ module: TecaModule, profile: PrivateProfile?, isEnabling: Bool) {
        var updated = enabledModules
        if isEnabling {
            updated.insert(module.id)
        } else {
            updated.remove(module.id)
        }
        if let profile {
            for other in PrivateProfile.allCases where other != profile {
                updated.remove(other.id)
            }
            if let catalog = LocalModCatalog.current {
                if isEnabling {
                    UserDefaults.standard.set(profile.id, forKey: catalog.selectionKey)
                } else {
                    UserDefaults.standard.removeObject(forKey: catalog.selectionKey)
                }
            }
        }
        enabledModulesRaw = updated.sorted().joined(separator: ",")

        let action = profile == nil ? (isEnabling ? "Demo ON" : "Demo OFF")
            : LocalModCatalog.current?.isLocal == true
                ? (isEnabling ? "Copia local actualizada" : "Original restaurado")
                : (isEnabling ? "Perfil seleccionado · Exporta en Tools" : "Restauración seleccionada · Exporta en Tools")
        events.insert(
            TecaEvent(
                id: UUID(),
                message: "\(action): \(module.title)",
                date: Date()
            ),
            at: 0
        )
        if events.count > 30 {
            events.removeLast()
        }

        let currentToast = TecaToast(
            id: UUID(),
            message: action + ": " + module.title
        )
        withAnimation(.easeInOut(duration: 0.2)) {
            toast = currentToast
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            guard toast?.id == currentToast.id else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                toast = nil
            }
        }
    }

    private func toggleFavorite(_ module: TecaModule) {
        var updated = favoriteModules
        if updated.contains(module.id) {
            updated.remove(module.id)
        } else {
            updated.insert(module.id)
        }
        favoritesRaw = updated.sorted().joined(separator: ",")
    }

    private func resetDemo() {
        syncLocalFiles(reset: true)
        guard localError == nil else { return }
        enabledModulesRaw = ""
        favoritesRaw = ""
        events.removeAll()
        selectedTab = .mods
    }
}

private enum TecaTab: String, CaseIterable, Identifiable {
    case home, mods, logs, settings, support

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"
        case .mods: "Mods"
        case .logs: "Logs"
        case .settings: "Settings"
        case .support: "Tools"
        }
    }

    var icon: String {
        switch self {
        case .home: "house.fill"
        case .mods: "gamecontroller.fill"
        case .logs: "terminal.fill"
        case .settings: "gearshape.fill"
        case .support: "wrench.and.screwdriver.fill"
        }
    }
}

private enum TecaTheme: String, CaseIterable, Identifiable {
    case ftm, cyan, purple, red

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ftm: "FTM Black"
        case .cyan: "Cyan Cyber"
        case .purple: "Neon Purple"
        case .red: "Red Stealth"
        }
    }

    var accent: Color {
        switch self {
        case .ftm: Color(red: 0.984, green: 0.294, blue: 0.608)
        case .cyan: Color(red: 0, green: 0.80, blue: 1)
        case .purple: Color(red: 0.72, green: 0.39, blue: 1)
        case .red: Color(red: 1, green: 0.24, blue: 0.32)
        }
    }

    var secondaryAccent: Color {
        switch self {
        case .ftm: Color(red: 0.647, green: 0.239, blue: 0.443)
        case .cyan: Color(red: 0.16, green: 0.38, blue: 1)
        case .purple: Color(red: 0.35, green: 0.22, blue: 1)
        case .red: Color(red: 0.78, green: 0.10, blue: 0.22)
        }
    }

    var background: Color {
        switch self {
        case .ftm: Color(white: 0.067)
        case .cyan: Color(red: 0.035, green: 0.045, blue: 0.075)
        case .purple: Color(red: 0.055, green: 0.035, blue: 0.085)
        case .red: Color(red: 0.075, green: 0.035, blue: 0.045)
        }
    }
}

private enum TecaCategory: String, CaseIterable, Identifiable {
    case aim = "AIM"
    case antenna = "AIM ANTENA"
    case holo = "HOLO ARMA"
    case texture = "TEXTURA"

    var id: String { rawValue }
}

private enum TecaFilter: String, CaseIterable, Identifiable {
    case all = "ALL"
    case unlocked = "UNLOCKED"
    case favorites = "FAVORITES"
    case locked = "LOCKED"

    var id: String { rawValue }
}

// The three profiles share one file in this app’s Documents directory.
private enum PrivateProfile: String, CaseIterable {
    case body = "Body", head = "Head", magic = "Magic"

    var id: String { "aim-" + rawValue.lowercased() }
    static func match(_ id: String) -> Self? { allCases.first { $0.id == id } }

    enum Failure: LocalizedError {
        case identity, invalid, missing, unknown, verification
        var errorDescription: String? {
            switch self {
            case .identity: return "El catálogo es para exportación. No se modificaron archivos."
            case .invalid: return "Ruta o catálogo local no válido."
            case .missing: return "Falta el archivo original en Documentos o un recurso incluido."
            case .unknown: return "Archivo desconocido. No se sobrescribió."
            case .verification: return "No se pudo verificar la escritura."
            }
        }
    }

    private static func localURL(seed: Data?) throws -> URL {
        guard LocalModCatalog.current?.isLocal == true else { throw Failure.identity }
        guard let catalog = LocalModCatalog.current else { throw Failure.invalid }
        let entries = catalog.patches.filter { entry in
            allCases.contains { $0.rawValue.lowercased() == entry.key.lowercased() }
        }
        guard entries.count == allCases.count, let first = entries.first,
              entries.allSatisfy({ $0.bundleID == catalog.destination && $0.relativePath == first.relativePath })
        else { throw Failure.invalid }
        let parts = first.relativePath.components(separatedBy: "/")
        guard parts.count >= 2, parts.first == "Documents",
              parts.dropFirst().allSatisfy({ part in
                  !part.isEmpty && !part.hasPrefix(".") && part.allSatisfy {
                      $0.isASCII && ($0.isLetter || $0.isNumber || "._-~".contains($0))
                  }
              }) else { throw Failure.invalid }
        let fm = FileManager.default
        let docs = try fm.url(for: .documentDirectory, in: .userDomainMask,
                              appropriateFor: nil, create: false).resolvingSymlinksInPath()
        guard docs.path == URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath()
            .appendingPathComponent("Documents").path else { throw Failure.invalid }
        var url = docs
        for (index, part) in parts.enumerated().dropFirst() {
            url.appendPathComponent(part)
            if let seed, !fm.fileExists(atPath: url.path) {
                if index == parts.count - 1 {
                    try seed.write(to: url, options: .withoutOverwriting)
                } else {
                    try fm.createDirectory(at: url, withIntermediateDirectories: false)
                }
            }
            guard let attrs = try? fm.attributesOfItem(atPath: url.path),
                  let type = attrs[.type] as? FileAttributeType else { throw Failure.missing }
            let expected: FileAttributeType = index == parts.count - 1 ? .typeRegular : .typeDirectory
            guard type == expected else { throw Failure.invalid }
        }
        guard url.resolvingSymlinksInPath().path.hasPrefix(docs.path + "/") else { throw Failure.invalid }
        return url
    }

    static func reconcile(select: PrivateProfile? = nil, reset: Bool = false) throws -> PrivateProfile? {
        guard let catalog = LocalModCatalog.current else { throw Failure.invalid }
        let fm = FileManager.default
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("PatchesSystem") else {
            throw Failure.missing
        }
        func resource(replacement source: Bool, _ profile: PrivateProfile) throws -> Data {
            guard let entry = catalog.patches.first(where: { $0.key.lowercased() == profile.rawValue.lowercased() })
            else { throw Failure.invalid }
            let folder = source ? entry.folder : entry.originalFolder
            let name = source ? entry.replacementFile : entry.originalFile
            for component in [folder, name] {
                guard !component.isEmpty, !component.hasPrefix("."),
                      component.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || " ._-~".contains($0)) })
                else { throw Failure.invalid }
            }
            let base = root.appendingPathComponent(source ? "Patches" : "inject original")
            let file = base.appendingPathComponent(folder).appendingPathComponent(name).resolvingSymlinksInPath()
            guard file.path.hasPrefix(base.resolvingSymlinksInPath().path + "/"),
                  fm.fileExists(atPath: file.path) else { throw Failure.missing }
            let bytes = try Data(contentsOf: file)
            guard !bytes.isEmpty else { throw Failure.missing }
            return bytes
        }
        let original = try resource(replacement: false, .body)
        var variants: [(PrivateProfile, Data)] = []
        var expected = original
        for profile in allCases {
            guard try resource(replacement: false, profile) == original else { throw Failure.invalid }
            let variant = try resource(replacement: true, profile)
            guard variant != original else { throw Failure.invalid }
            guard !variants.contains(where: { $0.1 == variant }) else { throw Failure.invalid }
            variants.append((profile, variant))
            if select == profile { expected = variant }
        }
        let target = try localURL(seed: (select != nil || reset) ? original : nil)
        let current = try Data(contentsOf: target)
        let active = variants.first(where: { $0.1 == current })?.0
        guard current == original || active != nil else { throw Failure.unknown }
        if !reset && select == nil { return active }
        if current != expected {
            try expected.write(to: target, options: .atomic)
            guard try Data(contentsOf: target) == expected else { throw Failure.verification }
        }
        return select
    }

    private static func projectID(for profile: PrivateProfile) -> UUID {
        switch profile {
        case .body: UUID(uuidString: "EC000000-0000-4000-8000-000000000101")!
        case .head: UUID(uuidString: "EC000000-0000-4000-8000-000000000102")!
        case .magic: UUID(uuidString: "EC000000-0000-4000-8000-000000000103")!
        }
    }

    private static func exportProject(for profile: PrivateProfile) throws -> PatchProject {
        guard let catalog = LocalModCatalog.current,
              let entry = catalog.patches.first(where: {
                  $0.key.lowercased() == profile.rawValue.lowercased()
              }),
              let root = Bundle.main.resourceURL?.appendingPathComponent("PatchesSystem")
        else { throw Failure.missing }
        let patchesRoot = root.appendingPathComponent("Patches").resolvingSymlinksInPath()
        let replacementURL = patchesRoot
            .appendingPathComponent(entry.folder)
            .appendingPathComponent(entry.replacementFile)
            .resolvingSymlinksInPath()
        guard replacementURL.path.hasPrefix(patchesRoot.path + "/"),
              FileManager.default.fileExists(atPath: replacementURL.path)
        else { throw Failure.missing }

        let replacementData = try Data(contentsOf: replacementURL)
        guard !replacementData.isEmpty else { throw Failure.missing }
        return PatchProject(
            id: projectID(for: profile),
            name: entry.name,
            author: "3106 Mods",
            bundleIdentifiers: [entry.bundleID],
            rules: [PatchRule(
                bundleID: entry.bundleID,
                relativePath: entry.relativePath,
                replacementFilename: entry.replacementFile,
                replacementData: replacementData
            )]
        )
    }

    static func applyExport(_ profile: PrivateProfile) throws {
        for other in allCases where other != profile {
            if let receipt = DevicePatchService.latestReceipt(projectID: projectID(for: other)) {
                try DevicePatchService.restore(receipt: receipt)
            }
        }
        if DevicePatchService.latestReceipt(projectID: projectID(for: profile)) != nil {
            return
        }
        let project = try exportProject(for: profile)
        _ = try DevicePatchService.apply(project: project)
    }

    static func restoreExport(_ profile: PrivateProfile) throws {
        guard let receipt = DevicePatchService.latestReceipt(projectID: projectID(for: profile)) else {
            return
        }
        try DevicePatchService.restore(receipt: receipt)
    }
}

private struct TecaModule: Identifiable {
    let id: String
    let title: String
    let icon: String
    let category: TecaCategory

    var detail: String { PrivateProfile.match(id) == nil ? "Local demo" : (LocalModCatalog.current?.isLocal == true ? "Archivo local" : "Aplicable al juego") }
}

private struct LocalModCatalog: Decodable {
    struct Entry: Decodable {
        let bundleID: String
        let relativePath: String
        let folder: String
        let replacementFile: String
        let originalFolder: String
        let originalFile: String
        let key: String
        let name: String
    }
    let version: Int
    let patches: [Entry]

    static let current: LocalModCatalog? = {
        guard let url = Bundle.main.url(forResource: "manifest", withExtension: "json", subdirectory: "PatchesSystem/Patches"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(LocalModCatalog.self, from: data),
              catalog.version == 1, !catalog.patches.isEmpty else { return nil }
        let id = catalog.destination
        let labels = id.components(separatedBy: ".")
        guard labels.count >= 2, id.utf8.count <= 255,
              labels.allSatisfy({ !$0.isEmpty }),
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".-".contains($0)) }),
              catalog.patches.allSatisfy({ $0.bundleID == id }) else { return nil }
        var seen = Set<String>()
        for entry in catalog.patches {
            guard !entry.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !entry.key.isEmpty, entry.key.count <= 64,
                  entry.key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }),
                  seen.insert(entry.key.lowercased()).inserted else { return nil }
        }
        return catalog
    }()

    var destination: String { patches.first?.bundleID ?? "" }
    var selectionKey: String { "ftm.selection." + destination }
    var isLocal: Bool {
        destination == "com.qingtang.3106" && Bundle.main.bundleIdentifier == destination
    }
    func contains(_ profile: PrivateProfile) -> Bool {
        patches.contains { $0.key.lowercased() == profile.rawValue.lowercased() }
    }

    static var summary: String {
        guard let catalog = current else { return "Manifiesto ausente, inválido o con destinos diferentes." }
        return "Destino: " + catalog.destination + (catalog.isLocal ? " · Local" : " · Exportación")
    }

    func merging(into defaults: [TecaModule]) -> [TecaModule] {
        var result = defaults
        for entry in patches {
            let id = "aim-" + entry.key.lowercased()
            let index = result.firstIndex { $0.id == id }
            let icon = index.map { result[$0].icon } ?? "square.grid.2x2"
            let module = TecaModule(id: id, title: entry.name.uppercased(), icon: icon, category: .aim)
            if let index { result[index] = module } else { result.append(module) }
        }
        return result
    }
}

private struct TecaEvent: Identifiable {
    let id: UUID
    let message: String
    let date: Date
}

private struct TecaToast: Identifiable {
    let id: UUID
    let message: String
}

private struct TecaShell<Content: View>: View {
    let theme: TecaTheme
    let opacity: Double
    @Binding var selectedTab: TecaTab
    let content: Content

    init(
        theme: TecaTheme,
        opacity: Double,
        selectedTab: Binding<TecaTab>,
        @ViewBuilder content: () -> Content
    ) {
        self.theme = theme
        self.opacity = opacity
        self._selectedTab = selectedTab
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 2) {
                ForEach(TecaTab.allCases) { tab in
                    Button {
                        selectedTab = tab
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 17, weight: .semibold))
                            Text(tab.title)
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .minimumScaleFactor(0.7)
                                .frame(height: 22)
                        }
                        .foregroundStyle(selectedTab == tab ? (theme == .ftm ? Color.white : theme.accent) : .white.opacity(0.46))
                        .frame(maxWidth: .infinity)
                        .frame(height: 58)
                        .background {
                            if selectedTab == tab {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill((theme == .ftm ? Color.white : theme.accent).opacity(0.11))
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selectedTab == tab ? .isSelected : [])
                }
            }
            .padding(7)
            .background(Color(white: 0.148).opacity(0.95), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.09), lineWidth: 1)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 5)
        }
        .opacity(theme == .ftm ? min(1, opacity / 0.88) : opacity)
        .preferredColorScheme(.dark)
    }
}

private struct TecaBackground: View {
    let theme: TecaTheme

    var body: some View {
        if theme == .ftm {
            LinearGradient(colors: [Color(white: 0.097), Color(white: 0.065)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(RadialGradient(colors: [Color.white.opacity(0.065), Color.clear],
                                        center: UnitPoint(x: 0.45, y: 0.65),
                                        startRadius: 0, endRadius: 320))
                .ignoresSafeArea()
        } else {
            classicBody
        }
    }

    @ViewBuilder private var classicBody: some View {
        GeometryReader { proxy in
            ZStack {
                theme.background
                Circle()
                    .fill(theme.accent.opacity(0.08))
                    .frame(width: 260, height: 260)
                    .blur(radius: 80)
                    .offset(x: proxy.size.width * 0.42, y: -proxy.size.height * 0.34)
                Circle()
                    .fill(theme.secondaryAccent.opacity(0.06))
                    .frame(width: 280, height: 280)
                    .blur(radius: 90)
                    .offset(x: -proxy.size.width * 0.45, y: proxy.size.height * 0.2)
                Canvas { context, size in
                    var grid = Path()
                    stride(from: CGFloat.zero, through: size.width, by: 28).forEach { x in
                        grid.move(to: CGPoint(x: x, y: 0))
                        grid.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    stride(from: CGFloat.zero, through: size.height, by: 28).forEach { y in
                        grid.move(to: CGPoint(x: 0, y: y))
                        grid.addLine(to: CGPoint(x: size.width, y: y))
                    }
                    context.stroke(grid, with: .color(theme.accent.opacity(0.035)), lineWidth: 0.5)
                }
            }
            .ignoresSafeArea()
        }
    }
}

private struct TecaHeader: View {
    let theme: TecaTheme

    var body: some View {
        if theme == .ftm {
            HStack {
                VStack(alignment: .leading, spacing: 7) {
                    Text("CRYY EXTERNAL").font(.system(size: 23, weight: .black))
                        .lineLimit(1).minimumScaleFactor(0.65)
                    Text("CRYY PREMIUM · LOCAL UI")
                        .font(.system(size: 9, weight: .heavy)).tracking(0.6)
                        .foregroundStyle(Color(white: 0.51))
                }
                Spacer(minLength: 4)
                Text("LOCAL").font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(Color(white: 0.61))
                    .padding(.horizontal, 13).padding(.vertical, 9)
                    .background(Color(white: 0.16), in: Capsule())
            }
            .padding(.horizontal, 21).padding(.top, 22).padding(.bottom, 14)
        } else {
            classicBody
        }
    }

    @ViewBuilder private var classicBody: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("CRYY EXTERNAL")
                        .font(.system(size: 24, weight: .black, design: .rounded))
                        .tracking(1.3)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [theme.accent, theme.secondaryAccent],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .shadow(color: theme.accent.opacity(0.35), radius: 12)
                    Text("CRYY PREMIUM • ADVANCED INJECTION ENGINE")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .tracking(0.45)
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(red: 0.22, green: 0.95, blue: 0.58))
                        .frame(width: 6, height: 6)
                        .shadow(color: .green.opacity(0.75), radius: 5)
                    Text("DEMO")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.3)
                        .foregroundStyle(.white.opacity(0.75))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.07), in: Capsule())
            }
            Text("LOCAL UI · No game changes are made")
                .font(.system(size: 8, weight: .medium, design: .rounded))
                .tracking(0.25)
                .foregroundStyle(.white.opacity(0.34))
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 16)
    }
}

private struct TecaModsView: View {
    let theme: TecaTheme
    let opacity: Double
    let enabledModules: Set<String>
    let favoriteModules: Set<String>
    let onToggle: (TecaModule) -> Void
    let onFavorite: (TecaModule) -> Void

    @State private var selectedCategory: TecaCategory = .aim
    @State private var selectedFilter: TecaFilter = .all
    @State private var search = ""

    private var modules: [TecaModule] {
        LocalModCatalog.current?.merging(into: defaultModules) ?? defaultModules
    }

    private let defaultModules: [TecaModule] = [
        TecaModule(id: "aim-neck", title: "AIM NECK", icon: "scope", category: .aim),
        TecaModule(id: "aim-drag", title: "AIM DRAG", icon: "arrow.up.right", category: .aim),
        TecaModule(id: "aim-body", title: "AIM BODY", icon: "figure.arms.open", category: .aim),
        TecaModule(id: "aim-chest", title: "AIM CHEST", icon: "viewfinder", category: .aim),
        TecaModule(id: "aim-magic", title: "MAGIC", icon: "sparkles", category: .aim),
        TecaModule(id: "antenna-neck", title: "AIM NECK ANTENA", icon: "scope", category: .antenna),
        TecaModule(id: "antenna-drag", title: "AIM DRAG ANTENA", icon: "arrow.up.right", category: .antenna),
        TecaModule(id: "antenna-body", title: "AIM BODY ANTENA", icon: "figure.arms.open", category: .antenna),
        TecaModule(id: "antenna-chest", title: "AIM CHEST ANTENA", icon: "viewfinder", category: .antenna),
        TecaModule(id: "antenna-magic", title: "MAGIC ANTENA", icon: "sparkles", category: .antenna),
        TecaModule(id: "holo-v1", title: "HOLO ARMA V1", icon: "scope", category: .holo),
        TecaModule(id: "holo-v2", title: "HOLO ARMA V2", icon: "viewfinder", category: .holo),
        TecaModule(id: "holo-silencer", title: "HOLO SILENCIADOR", icon: "circle.dotted", category: .holo),
        TecaModule(id: "texture-hd", title: "TEXTURA HD", icon: "sparkles", category: .texture),
        TecaModule(id: "texture-optimized", title: "TEXTURA OPTIMIZADA", icon: "slider.horizontal.3", category: .texture),
        TecaModule(id: "texture-ultra", title: "TEXTURA ULTRA", icon: "square.3.layers.3d", category: .texture)
    ]

    private var visibleModules: [TecaModule] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return modules.filter { module in
            let matchesCategory = module.category == selectedCategory
            let matchesSearch = query.isEmpty
                || module.title.localizedCaseInsensitiveContains(query)
                || module.detail.localizedCaseInsensitiveContains(query)
            let isEnabled = enabledModules.contains(module.id)
            let matchesFilter: Bool
            switch selectedFilter {
            case .all: matchesFilter = true
            case .unlocked: matchesFilter = isEnabled
            case .favorites: matchesFilter = favoriteModules.contains(module.id)
            case .locked: matchesFilter = !isEnabled
            }
            return matchesCategory && matchesSearch && matchesFilter
        }
    }

    var body: some View {
        if theme == .ftm {
            VStack(spacing: 0) {
                TecaHeader(theme: theme)
                HStack(spacing: 8) {
                    ForEach([TecaCategory.aim, .antenna], id: \.self) { mode in
                        let active = selectedCategory == mode
                        Button { selectedCategory = mode } label: {
                            Text(mode == .aim ? "AIM" : "AIM ANTENNA")
                                .font(.system(size: 11, weight: .heavy))
                                .padding(.horizontal, 17).frame(height: 39)
                                .foregroundStyle(Color(white: active ? 0.085 : 0.72))
                                .background(Color(white: active ? 0.96 : 0.15), in: Capsule())
                                .overlay(Capsule().stroke(active ? theme.accent : Color.white.opacity(0.14)))
                                .shadow(color: active ? theme.accent.opacity(0.33) : Color.clear, radius: 7)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                    Spacer()
                }
                .padding(.horizontal, 17).padding(.bottom, 13)
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(modules.filter { $0.category == selectedCategory }) { module in
                            ftmRow(module)
                        }
                    }
                    .padding(.horizontal, 17).padding(.vertical, 1)
                }
                Text("BODY / HEAD / MAGIC · OTROS CONTROLES DE DEMOSTRACIÓN")
                    .font(.system(size: 8, weight: .medium)).tracking(0.3)
                    .foregroundStyle(Color(white: 0.52)).padding(.top, 6)
            }
        } else {
            classicBody
        }
    }

    @ViewBuilder private var classicBody: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                TecaHeader(theme: theme)
                categorySelector
                searchField
                filterSelector

                LazyVStack(spacing: 11) {
                    ForEach(visibleModules) { module in
                        TecaModuleCard(
                            module: module,
                            theme: theme,
                            opacity: opacity,
                            isEnabled: enabledModules.contains(module.id),
                            isFavorite: favoriteModules.contains(module.id),
                            onToggle: { onToggle(module) },
                            onFavorite: { onFavorite(module) }
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 18)

                if visibleModules.isEmpty {
                    Text("No modules found")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.45))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                }
            }
        }
    }

    private func ftmRow(_ module: TecaModule) -> some View {
        let enabled = enabledModules.contains(module.id)
        let title = module.title.replacingOccurrences(of: "ANTENA", with: "ANTENNA")
        return HStack(spacing: 12) {
            Image(systemName: module.icon)
                .font(.system(size: 21)).frame(width: 44, height: 44)
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.white.opacity(0.14)))
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 15, weight: .heavy))
                    .lineLimit(1).minimumScaleFactor(0.67)
                Text(module.detail)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(white: 0.61))
                Text(enabled ? "ON" : "OFF")
                    .font(.system(size: 9, weight: .heavy)).tracking(0.7)
                    .frame(minWidth: 49).padding(.vertical, 3)
                    .foregroundStyle(enabled ? Color(red: 1, green: 0.51, blue: 0.72) : Color(white: 0.67))
                    .background(enabled ? theme.accent.opacity(0.15) : Color.white.opacity(0.07), in: Capsule())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(title, isOn: Binding(get: { enabled }, set: { _ in onToggle(module) }))
                .labelsHidden().tint(theme.secondaryAccent).fixedSize()
        }
        .padding(13).frame(minHeight: 92)
        .background(Color(white: 0.155), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.14)))
    }

    private var categorySelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(TecaCategory.allCases) { category in
                    Button {
                        selectedCategory = category
                    } label: {
                        Text(category.rawValue)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .tracking(0.35)
                            .foregroundStyle(selectedCategory == category ? .white : .white.opacity(0.52))
                            .padding(.horizontal, 15)
                            .frame(height: 34)
                            .background(
                                selectedCategory == category ? theme.accent.opacity(0.13) : Color.white.opacity(0.055),
                                in: Capsule()
                            )
                            .overlay {
                                Capsule()
                                    .stroke(
                                        selectedCategory == category
                                            ? LinearGradient(
                                                colors: [theme.accent, theme.secondaryAccent],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                            : LinearGradient(colors: [.white.opacity(0.08), .white.opacity(0.08)], startPoint: .leading, endPoint: .trailing),
                                        lineWidth: selectedCategory == category ? 1.2 : 0.8
                                    )
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 11)
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.4))
            TextField("Search mods...", text: $search)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.white)
                .tint(theme.accent)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !search.isEmpty {
                Button {
                    search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.white.opacity(0.45))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 13)
        .frame(height: 43)
        .background(Color.white.opacity(opacity * 0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private var filterSelector: some View {
        HStack(spacing: 5) {
            ForEach(TecaFilter.allCases) { filter in
                Button {
                    selectedFilter = filter
                } label: {
                    Text(filter.rawValue)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.2)
                        .foregroundStyle(selectedFilter == filter ? theme.accent : .white.opacity(0.48))
                        .frame(maxWidth: .infinity)
                        .frame(height: 31)
                        .background(
                            selectedFilter == filter ? theme.accent.opacity(0.12) : Color.white.opacity(0.035),
                            in: Capsule()
                        )
                        .overlay {
                            Capsule().stroke(
                                selectedFilter == filter ? theme.accent.opacity(0.45) : Color.clear,
                                lineWidth: 1
                            )
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 7)
    }
}

private struct TecaModuleCard: View {
    let module: TecaModule
    let theme: TecaTheme
    let opacity: Double
    let isEnabled: Bool
    let isFavorite: Bool
    let onToggle: () -> Void
    let onFavorite: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.accent.opacity(0.1))
                Image(systemName: module.icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            .frame(width: 43, height: 43)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(module.title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(module.detail)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.43))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(isEnabled ? (PrivateProfile.match(module.id) == nil ? "DEMO ON" : (LocalModCatalog.current?.isLocal == true ? "LOCAL ON" : "SELECTED")) : "OFF")
                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                    .tracking(0.7)
                    .foregroundStyle(isEnabled ? Color.green : .white.opacity(0.38))
            }

            Spacer(minLength: 1)

            Button(action: onFavorite) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isFavorite ? Color.yellow : .white.opacity(0.34))
                    .frame(width: 26, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFavorite ? "Remove \(module.title) from favorites" : "Add \(module.title) to favorites")

            Toggle("Enable \(module.title)", isOn: Binding(
                get: { isEnabled },
                set: { _ in onToggle() }
            ))
            .labelsHidden()
            .tint(theme.accent)
            .scaleEffect(0.82, anchor: .trailing)
            .frame(width: 43)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(Color.white.opacity(opacity * 0.1), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(isEnabled ? theme.accent.opacity(0.32) : Color.white.opacity(0.08), lineWidth: 1)
        }
        .shadow(color: isEnabled ? theme.accent.opacity(0.06) : .clear, radius: 12)
        .animation(.easeInOut(duration: 0.2), value: isEnabled)
    }
}

private struct TecaHomeView: View {
    let theme: TecaTheme
    let enabledCount: Int

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                TecaHeader(theme: theme)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Welcome to CRYY")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(LocalModCatalog.summary)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                    Label("\(enabledCount) profiles enabled", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.accent)
                        .padding(.top, 6)
                }
                .padding(17)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 16)
            }
        }
    }
}

private struct TecaLogsView: View {
    let theme: TecaTheme
    let events: [TecaEvent]

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                TecaHeader(theme: theme)
                Text("Activity logs")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 17)
                if events.isEmpty {
                    Text("No local demo activity yet.")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.45))
                        .padding(.horizontal, 17)
                } else {
                    ForEach(events) { event in
                        HStack(spacing: 11) {
                            Image(systemName: "terminal.fill")
                                .foregroundStyle(theme.accent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(event.message)
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
                                Text(event.date, style: .time)
                                    .font(.system(size: 10, weight: .medium, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.42))
                            }
                            Spacer()
                        }
                        .padding(13)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(.horizontal, 16)
                    }
                }
            }
        }
    }
}

private struct TecaSettingsView: View {
    let theme: TecaTheme
    @Binding var themeName: String
    @Binding var opacity: Double

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 17) {
                TecaHeader(theme: theme)
                Text("Interface & Theme")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("SETTINGS: INTERFAZ Y TEMA")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(theme.accent)

                VStack(spacing: 4) {
                    ForEach(TecaTheme.allCases) { option in
                        Button {
                            themeName = option.rawValue
                        } label: {
                            HStack(spacing: 11) {
                                Circle()
                                    .fill(option.accent)
                                    .frame(width: 15, height: 15)
                                    .shadow(color: option.accent.opacity(0.55), radius: 6)
                                Text(option.name)
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
                                Spacer()
                                if option.rawValue == themeName {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(option.accent)
                                }
                            }
                            .padding(13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Interface opacity")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Spacer()
                        Text("\(Int(opacity * 100))%")
                            .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(theme.accent)
                    }
                    Slider(value: $opacity, in: 0.4...1, step: 0.05)
                        .tint(theme.accent)
                        .accessibilityLabel("Interface opacity")
                }
                .padding(14)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
    }
}

private struct ProfileRequest: Codable, FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let version: Int
    let bundleID: String
    let action: String
    let profile: String?

    init(destination: String, selected: String?) {
        version = 1
        bundleID = destination
        action = selected == nil ? "restore" : "select"
        profile = selected
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self = try JSONDecoder().decode(Self.self, from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return FileWrapper(regularFileWithContents: try encoder.encode(self))
    }
}

private struct ProfileExportView: View {
    let catalog: LocalModCatalog
    @AppStorage("teca.enabledModules") private var enabled = ""
    @State private var exporting = false
    @State private var status = ""

    var body: some View {
        let ids = Set(enabled.split(separator: ",").map(String.init))
        let selected = PrivateProfile.allCases.first { ids.contains($0.id) && catalog.contains($0) }
        let request = ProfileRequest(destination: catalog.destination, selected: selected?.rawValue.lowercased())
        VStack(alignment: .leading, spacing: 10) {
            Text(selected?.rawValue ?? "Restaurar original").font(.headline)
            Text("Guarda la solicitud e impórtala en un juego compatible. Exportar no modifica el juego.")
                .font(.caption).foregroundStyle(.secondary)
            Button { status = ""; exporting = true } label: {
                Label("Exportar selección JSON", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
            .fileExporter(isPresented: $exporting, document: request, contentType: .json,
                          defaultFilename: "FTM-profile") { result in
                switch result {
                case .success: status = "Solicitud guardada. Falta importarla en el juego."
                case .failure(let error): status = error.localizedDescription
                }
            }
            if !status.isEmpty { Text(status).font(.caption) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct TecaToolsView: View {
    @Environment(\.appLanguage) private var language
    let theme: TecaTheme
    let onReset: () -> Void
    let onOpenSettings: () -> Void
    let onOpenLogs: () -> Void
    @State private var showPatchLibrary = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 15) {
                TecaHeader(theme: theme)
                Text("TECA FANTASMA GUEVO")
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .tracking(0.4)
                    .foregroundStyle(.white)
                Text(LocalModCatalog.summary)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.48))

                if let catalog = LocalModCatalog.current, !catalog.isLocal {
                    ProfileExportView(catalog: catalog)
                }

                Button {
                    showPatchLibrary = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "shippingbox.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(theme.accent)
                            .frame(width: 42, height: 42)
                            .background(theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(language.text("patch.title"))
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                            Text(language.text("patch.add"))
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.52))
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white.opacity(0.42))
                    }
                    .padding(13)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.1), lineWidth: 1)
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)

                Button(action: onReset) {
                    Label("Restablecer selección, demos y favoritos", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(15)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)

                Text("Body, Head y Magic aplican o restauran el patch usando el motor transaccional.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.top, 3)
            }
            .padding(.horizontal, 16)
        }
        .sheet(isPresented: $showPatchLibrary) {
            PatchProjectsView(
                onOpenSettings: {
                    showPatchLibrary = false
                    onOpenSettings()
                },
                onOpenLogs: {
                    showPatchLibrary = false
                    onOpenLogs()
                }
            )
        }
    }
}

private struct TecaToastView: View {
    let message: String
    let theme: TecaTheme

    var body: some View {
        Label(message, systemImage: "checkmark.circle.fill")
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 15)
            .padding(.vertical, 11)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay {
                Capsule().stroke(theme.accent.opacity(0.45), lineWidth: 1)
            }
            .shadow(color: theme.accent.opacity(0.15), radius: 12)
            .padding(.horizontal, 22)
    }
}
