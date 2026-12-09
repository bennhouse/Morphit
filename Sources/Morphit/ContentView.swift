import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The list is split by kind of file (video, audio, images), and each group converts with its own
/// template: a working copy of a saved one. Changes made in a group's advanced settings apply to
/// that group until saved into the template.
@MainActor @Observable
final class AppModel {
    private(set) var drafts: [MediaKind: ConversionTemplate] = [:]
    private var edited = Set<MediaKind>()

    init() {
        for k in MediaKind.allCases { drafts[k] = Self.initial(k) }
    }

    /// Templates a group may use: video files can also become audio (the sound is extracted).
    static func kinds(for group: MediaKind) -> [MediaKind] {
        group == .video ? [.video, .audio] : [group]
    }

    private static func key(_ k: MediaKind) -> String { "selectedTemplate.\(k.rawValue)" }

    private static func initial(_ k: MediaKind) -> ConversionTemplate? {
        let store = TemplateStore.shared
        let allowed = kinds(for: k)
        if let id = UserDefaults.standard.string(forKey: key(k)).flatMap(UUID.init), let t = store.template(id),
           allowed.contains(t.format.kind) { return t }
        return store.templates.first { $0.format.kind == k }
    }

    func draft(_ k: MediaKind) -> ConversionTemplate? { drafts[k] }

    func binding(_ k: MediaKind) -> Binding<ConversionTemplate>? {
        guard let d = draft(k) else { return nil }
        return Binding(get: { self.drafts[k] ?? d }, set: { self.drafts[k] = $0; self.edited.insert(k) })
    }

    func saved(_ k: MediaKind) -> ConversionTemplate? { draft(k).flatMap { TemplateStore.shared.template($0.id) } }

    func isModified(_ k: MediaKind) -> Bool {
        guard edited.contains(k), let d = draft(k) else { return false }
        return !(saved(k).map { d.sameSettings(as: $0) } ?? false)
    }

    func select(_ t: ConversionTemplate, for k: MediaKind) {
        drafts[k] = t
        edited.remove(k)
        UserDefaults.standard.set(t.id.uuidString, forKey: Self.key(k))
    }

    func revert(_ k: MediaKind) { if let s = saved(k) { select(s, for: k) } }

    func saveToTemplate(_ k: MediaKind) {
        guard var s = saved(k), let d = draft(k) else { return }
        s.format = d.format; s.audio = d.audio; s.video = d.video; s.image = d.image
        TemplateStore.shared.update(s)
        select(s, for: k)
    }

    func saveAsNew(_ k: MediaKind, name: String) {
        guard var t = draft(k) else { return }
        t.name = name
        select(TemplateStore.shared.add(t), for: k)
    }

    /// Follows edits made in Settings to the selected templates (or their deletion).
    func templatesChanged() {
        for k in MediaKind.allCases {
            if let s = saved(k) {
                if !edited.contains(k) { drafts[k] = s } else { drafts[k]?.name = s.name }
            } else {
                drafts[k] = Self.initial(k)
                edited.remove(k)
            }
        }
    }

    func convertAll() {
        let converter = Converter.shared
        for k in [MediaKind.video, .audio, .image] {
            guard let t = draft(k) else { continue }
            converter.enqueue(converter.jobs.filter { $0.kind == k }, t)
        }
    }

    var canStart: Bool {
        Converter.shared.jobs.contains { j in j.kind.map { draft($0) != nil } == true && Converter.startable(j) }
    }
}

/// Morphit's main window in the Studio Matte style: 40 pt top bar on `window`, 1 pt hairline,
/// flat `page` holding either the recessed drop well or collapsible sections with striped rows,
/// 30 pt status bar, and a dimmed modal popup panel for group settings.
struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var converter = Converter.shared
    @State private var store = TemplateStore.shared
    @State private var dropTargeted = false
    @State private var fullScreen = false
    @State private var collapsed: Set<String> = []
    @State private var rowHitLock = false
    @State private var lockTask: Task<Void, Never>?
    @State private var activePopup: MediaKind? = nil
    @State private var namingKind: MediaKind? = nil
    @State private var newName = ""
    @Environment(\.openSettings) private var openSettings

    private static let rowHeight: CGFloat = 46
    private static let statusBarHeight: CGFloat = 30

    var body: some View {
        let modalOpen = activePopup != nil || namingKind != nil
        ZStack {
            VStack(spacing: 0) {
                TopBar(fullScreen: fullScreen)
                Hairline()
                ZStack {
                    if converter.jobs.isEmpty {
                        DropZone(targeted: dropTargeted)
                    } else {
                        groupList
                    }
                    if dropTargeted && !converter.jobs.isEmpty {
                        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                        shape
                            .strokeBorder(Color.lineStrong, lineWidth: 1)
                            .background(shape.fill(Color.white.opacity(0.03)))
                            .padding(8)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.page)
                .dropDestination(for: URL.self) { urls, _ in
                    let files = urls.filter(\.isFileURL)
                    guard !files.isEmpty else { return false }
                    converter.add(files)
                    return true
                } isTargeted: { dropTargeted = $0 }
                Hairline()
                StatusBar(height: Self.statusBarHeight)
            }
            .disabled(modalOpen)

            if let kind = activePopup {
                GroupSettingsPopup(kind: kind,
                                   close: { withAnimation(Motion.anim(Motion.standard)) { activePopup = nil } },
                                   requestSaveAsNew: { suggested in
                                       newName = suggested
                                       withAnimation(Motion.anim(Motion.standard)) {
                                           activePopup = nil
                                           namingKind = kind
                                       }
                                   })
                    .transition(.opacity)
                    .zIndex(10)
            }

            if let kind = namingKind {
                NewTemplatePopup(name: $newName,
                                 save: {
                                     let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                                     if !trimmed.isEmpty { model.saveAsNew(kind, name: trimmed) }
                                     withAnimation(Motion.anim(Motion.standard)) { namingKind = nil }
                                 },
                                 close: { withAnimation(Motion.anim(Motion.standard)) { namingKind = nil } })
                    .transition(.opacity)
                    .zIndex(11)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(Color.window)
        .background(WindowHook(onWindow: { WindowChrome.configure($0) }, onFullScreen: { fs in
            withAnimation(Motion.anim(Motion.standard)) { fullScreen = fs }
        }))
        .tint(.white)
        .focusEffectDisabled()
        .preferredColorScheme(.dark)
        .frame(minWidth: 640, minHeight: 440)
        .onChange(of: store.templates) { model.templatesChanged() }
        .onAppear {
            #if DEBUG
            let env = ProcessInfo.processInfo.environment
            if env["MORPHIT_SNAPSHOT"] != nil, let tab = env["MORPHIT_SNAPSHOT_OPEN"].flatMap(SettingsTab.init(rawValue:)) {
                SettingsTab.requested = tab
                openSettings()
            } else if env["MORPHIT_SNAPSHOT"] == nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { SettingsPreload.start { openSettings() } }
            }
            if let adv = env["MORPHIT_SNAPSHOT_ADVANCED"].flatMap(MediaKind.init(rawValue:)) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    withAnimation(Motion.anim(Motion.standard)) { activePopup = adv }
                }
            }
            if env["MORPHIT_SNAPSHOT"] != nil, env["MORPHIT_SNAPSHOT_CONVERT"] != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { model.convertAll() }
                if let t = env["MORPHIT_SNAPSHOT_UNDO"].flatMap(Double.init) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                        withAnimation(Motion.anim(Motion.standard)) { converter.undoLast() }
                    }
                }
            }
            #else
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { SettingsPreload.start { openSettings() } }
            #endif
        }
        .onDisappear { lockTask?.cancel() }
    }

    private var groupList: some View {
        let allGroups = groups
        return GeometryReader { geo in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(allGroups.enumerated()), id: \.element.id) { idx, group in
                        let isOpen = !collapsed.contains(group.id)
                        if idx > 0 { Hairline() }
                        GroupHeaderRow(group: group,
                                       isOpen: isOpen,
                                       toggle: { toggleSection(group.id) },
                                       openSettings: {
                                           if let k = group.kind {
                                               withAnimation(Motion.anim(Motion.standard)) { activePopup = k }
                                           }
                                       })
                        Hairline()
                        if isOpen {
                            ForEach(Array(group.jobs.enumerated()), id: \.element.id) { rowIdx, job in
                                JobRow(job: job, isOdd: rowIdx % 2 == 1)
                                    .allowsHitTesting(!rowHitLock)
                            }
                        }
                    }
                    let visibleRows = allGroups.reduce(0) { acc, g in acc + (collapsed.contains(g.id) ? 0 : g.jobs.count) }
                    let estimatedContent = CGFloat(allGroups.count) * 44 + CGFloat(visibleRows) * Self.rowHeight
                    if estimatedContent < geo.size.height {
                        let startIdx = allGroups.last.map { collapsed.contains($0.id) ? 0 : $0.jobs.count } ?? 0
                        EmptyStripes(startIndex: startIdx, rowHeight: Self.rowHeight)
                            .frame(maxWidth: .infinity)
                            .frame(height: max(40, geo.size.height - estimatedContent))
                    } else {
                        Color.clear.frame(height: 40)
                    }
                }
                .overlayScroller()
            }
            .scrollIndicators(.automatic)
        }
    }

    /// Locks row hover/clicks briefly while a section animates height, unlocked by timer (§9).
    private func toggleSection(_ id: String) {
        rowHitLock = true
        lockTask?.cancel()
        withAnimation(Motion.anim(Motion.standard)) {
            if collapsed.contains(id) { collapsed.remove(id) } else { collapsed.insert(id) }
        }
        lockTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { rowHitLock = false }
        }
    }

    private var groups: [FileGroup] {
        var out = [MediaKind.video, .audio, .image].compactMap { k -> FileGroup? in
            let list = converter.jobs.filter { $0.kind == k }
            return list.isEmpty ? nil : FileGroup(kind: k, jobs: list)
        }
        let other = converter.jobs.filter { $0.kind == nil }
        if !other.isEmpty { out.append(FileGroup(kind: nil, jobs: other)) }
        return out
    }
}

struct FileGroup {
    let kind: MediaKind?
    let jobs: [Job]
    var id: String { kind?.rawValue ?? "other" }
    var title: String {
        switch kind {
        case .video: "Video"
        case .audio: "Audio"
        case .image: "Images"
        case nil: "Other"
        }
    }
}

@MainActor
enum MainActions {
    static func openPanel() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        p.canChooseFiles = true
        p.allowedContentTypes = [.audiovisualContent, .audio, .movie, .image, .folder, .data]
        p.message = "Choose files or folders to convert"
        p.prompt = "Add"
        if p.runModal() == .OK { Converter.shared.add(p.urls) }
    }
}

// MARK: - Top bar (§4, §7)

/// 40 pt bar in place of the title bar: "+" on the left after the traffic lights,
/// Clear Finished and Play/Stop on the right, empty middle drags the window.
struct TopBar: View {
    @Environment(AppModel.self) private var model
    @State private var converter = Converter.shared
    let fullScreen: Bool

    var body: some View {
        HStack(spacing: 4) {
            IconButton(symbol: "plus", size: 32, symbolSize: 15, weight: .medium, label: "Add Files (⌘O)") {
                MainActions.openPanel()
            }
            DragArea().frame(maxWidth: .infinity, maxHeight: .infinity)
            IconButton(symbol: "eraser", size: 32, symbolSize: 15, weight: .medium, label: "Clear Finished") {
                converter.clearFinished()
            }
            .disabled(!converter.jobs.contains(where: \.isFinished))
            RunStopButton(running: converter.isRunning, canStart: model.canStart, start: { model.convertAll() }, stop: { converter.stop() })
        }
        .padding(.leading, fullScreen ? WindowChrome.fullScreenInset : WindowChrome.lightsWidth)
        .padding(.trailing, 10)
        .frame(height: WindowChrome.barHeight)
        .background(DragArea())
    }
}

/// Start button that turns into a spinner while work runs, and reveals stop on hover (§7).
private struct RunStopButton: View {
    let running: Bool
    let canStart: Bool
    let start: () -> Void
    let stop: () -> Void
    @State private var hover = false

    var body: some View {
        if running {
            Button(action: stop) {
                ZStack {
                    if hover {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.strong)
                    } else {
                        Spinner(size: 13)
                    }
                }
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.white.opacity(hover ? 0.10 : 0)))
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Stop converting (⌘.)")
            .accessibilityLabel("Stop converting")
            .keyboardShortcut(".", modifiers: .command)
            .onHover { h in withAnimation(Motion.hover) { hover = h } }
        } else {
            IconButton(symbol: "play.fill", size: 32, symbolSize: 15, weight: .medium, label: "Convert All (⌘↩)", action: start)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canStart)
        }
    }
}

// MARK: - Empty state (§13)

/// Soft recessed drop well ("incavo vuoto", §13): 3.5% primary fill, 5% border, radius 10,
/// no dashed border, left-aligned copy and neutral raised action button.
struct DropZone: View {
    var targeted: Bool
    @AppStorage("outputFolder") private var outputFolder: String = ""

    var body: some View {
        let well = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(targeted ? Color.strong : Color.quiet)
            VStack(alignment: .leading, spacing: 5) {
                Text("Drop files to convert")
                    .font(.system(size: TypeScale.title, weight: .semibold))
                    .foregroundStyle(Color.strong)
                Text(targeted
                     ? "Release to add files to the list."
                     : "Audio, video and images, or whole folders. Each kind gets its own group and template.")
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                RaisedButton(title: "Add Files…") { MainActions.openPanel() }
            }
            .padding(.top, 2)
            Text(outputFolder.isEmpty
                 ? "Saved next to originals"
                 : "Saved to \((outputFolder as NSString).abbreviatingWithTildeInPath)")
                .font(.system(size: TypeScale.small))
                .foregroundStyle(Color.quiet)
                .lineLimit(1)
                .truncationMode(.middle)
            if !Tools.missing.isEmpty {
                HStack(spacing: 8) {
                    StatusPill(text: "Missing tools", tone: .danger)
                    Text("\(Tools.missing.joined(separator: ", ")). Rebuild with scripts/build-app.sh.")
                        .font(.system(size: TypeScale.small))
                        .foregroundStyle(Color.soft)
                }
                .padding(.top, 2)
            }
        }
        .padding(24)
        .frame(maxWidth: 440, alignment: .leading)
        .background(well.fill(Color.white.opacity(targeted ? 0.05 : 0.03)))
        .overlay(well.strokeBorder(targeted ? Color.lineStrong : Color.line, lineWidth: 1))
        .padding(.horizontal, 28)
        .animation(Motion.hover, value: targeted)
    }
}

// MARK: - Collapsible group header (§9)

struct GroupHeaderRow: View {
    let group: FileGroup
    let isOpen: Bool
    let toggle: () -> Void
    let openSettings: () -> Void
    @Environment(AppModel.self) private var model
    @State private var converter = Converter.shared
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: toggle) {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.quiet)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .animation(Motion.anim(Motion.standard), value: isOpen)
                        .frame(width: 12)
                    Text(group.title)
                        .font(.system(size: TypeScale.large, weight: .semibold))
                        .foregroundStyle(hover ? Color.strong : Color.soft)
                        .fixedSize()
                    Text(status)
                        .font(.system(size: TypeScale.body))
                        .monospacedDigit()
                        .foregroundStyle(Color.quiet)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { h in withAnimation(Motion.hover) { hover = h } }

            if let k = group.kind {
                Spacer(minLength: 8)
                if model.isModified(k) {
                    StatusPill(text: "Modified", tone: .caution)
                }
                TemplateMenu(group: k)
                IconButton(symbol: "slider.horizontal.3", size: 26, symbolSize: 12, weight: .semibold,
                           label: model.draft(k).map { "Settings: \($0.summary)" } ?? "Group settings",
                           action: openSettings)
                    .disabled(model.draft(k) == nil)
                IconButton(symbol: "xmark", size: 26, symbolSize: 11, weight: .semibold,
                           label: "Remove group from list") {
                    converter.clear(group.jobs)
                }
                if let d = model.draft(k) {
                    IconButton(symbol: "play.fill", size: 26, symbolSize: 11, weight: .semibold,
                               label: "Convert to \(d.name)") {
                        converter.enqueue(group.jobs, d)
                    }
                    .disabled(!group.jobs.contains(where: Converter.startable))
                }
            } else {
                Spacer(minLength: 8)
                Text("Not audio, video or images")
                    .font(.system(size: TypeScale.small))
                    .foregroundStyle(Color.quiet)
                IconButton(symbol: "xmark", size: 26, symbolSize: 11, weight: .semibold,
                           label: "Remove files from list") {
                    converter.clear(group.jobs)
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 42)
        .background(Color.page)
    }

    private var status: String {
        let n = group.jobs.count
        let done = group.jobs.filter { if case .done = $0.status { true } else { false } }.count
        let failed = group.jobs.filter { if case .failed = $0.status { true } else { false } }.count
        return ["\(n) \(n == 1 ? "file" : "files")",
                done > 0 ? "\(done) converted" : nil,
                failed > 0 ? "\(failed) failed" : nil]
            .compactMap { $0 }.joined(separator: " - ")
    }
}

/// The group's template menu: only templates its files can become.
struct TemplateMenu: View {
    let group: MediaKind
    @Environment(AppModel.self) private var model
    @State private var store = TemplateStore.shared
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        RaisedMenu(title: model.draft(group)?.name ?? "No template", maxWidth: 180, compact: true) {
            ForEach(AppModel.kinds(for: group)) { kind in
                let list = store.templates.filter { $0.format.kind == kind }
                if !list.isEmpty {
                    Section(group == .video && kind == .audio ? "Audio (extract the sound)" : kind.title) {
                        ForEach(list) { t in
                            Button { model.select(t, for: group) } label: {
                                if t.id == model.draft(group)?.id { Label(t.name, systemImage: "checkmark") } else { Text(t.name) }
                            }
                        }
                    }
                }
            }
            Divider()
            Button("Edit Templates…") { SettingsTab.requested = .templates; openSettings() }
        }
        .help("Conversion template for these files")
    }
}

// MARK: - File row (§9, §12)

struct JobRow: View {
    let job: Job
    let isOdd: Bool
    @State private var converter = Converter.shared
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            FormatPill(ext: job.url.pathExtension.uppercased(), kind: job.kind)
                .frame(width: 54, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                Text(job.url.lastPathComponent)
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.strong)
                    .lineLimit(1)
                    .truncationMode(.middle)
                subtitle
                    .font(.system(size: TypeScale.small))
                    .monospacedDigit()
                    .lineLimit(2)
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 46)
        .background(isOdd ? Color.stripe : Color.clear)
        .background(hover ? Color.white.opacity(0.04) : Color.clear)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([job.url]) }.disabled(job.trashed)
            if case .done(let out) = job.status {
                Button("Show Converted File") { NSWorkspace.shared.activateFileViewerSelecting([out]) }
            }
            Divider()
            Button("Remove from List") { converter.remove(job) }.disabled(job.isActive)
        }
    }

    @ViewBuilder private var subtitle: some View {
        switch job.status {
        case .failed(let msg):
            Text(msg).foregroundStyle(Color.soft)
        case .skipped(let msg):
            Text(msg).foregroundStyle(Color.quiet)
        case .done(let out):
            let parts = [out.lastPathComponent]
                + (job.trashed ? ["original moved to Trash"] : [])
                + (job.note.map { [$0] } ?? [])
            Text(parts.joined(separator: " - "))
                .foregroundStyle(Color.quiet)
        default:
            HStack(spacing: 5) {
                if let note = job.note {
                    StatusDot(symbol: "exclamationmark", tone: .caution, size: 13)
                    Text(note).foregroundStyle(Color.soft)
                } else {
                    Text(job.detail.isEmpty ? (job.kind?.title ?? "Reading…") : job.detail)
                        .foregroundStyle(Color.quiet)
                }
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        switch job.status {
        case .ready:
            removeButton
        case .waiting:
            Text("Waiting")
                .font(.system(size: TypeScale.small))
                .foregroundStyle(Color.quiet)
        case .running(let f):
            if let f {
                HStack(spacing: 8) {
                    NeutralProgressBar(value: f).frame(width: 100)
                    Text("\(Int((f * 100).rounded()))%")
                        .font(.system(size: TypeScale.small))
                        .monospacedDigit()
                        .foregroundStyle(Color.quiet)
                        .frame(width: 32, alignment: .trailing)
                }
            } else {
                Spinner(size: 12)
            }
        case .done(let out):
            HStack(spacing: 6) {
                StatusDot(symbol: "checkmark", tone: .positive, size: 17)
                IconButton(symbol: "arrow.up.right", size: 24, symbolSize: 10, weight: .semibold,
                           label: "Show Converted File in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([out])
                }
                removeButton
            }
        case .failed:
            HStack(spacing: 6) {
                StatusPill(text: "Failed", tone: .danger)
                removeButton
            }
        case .skipped:
            HStack(spacing: 6) {
                StatusPill(text: "Skipped", tone: .caution)
                removeButton
            }
        case .cancelled:
            HStack(spacing: 6) {
                Text("Stopped")
                    .font(.system(size: TypeScale.small))
                    .foregroundStyle(Color.quiet)
                removeButton
            }
        }
    }

    private var removeButton: some View {
        IconButton(symbol: "xmark", size: 24, symbolSize: 10, weight: .semibold, label: "Remove from list") {
            converter.remove(job)
        }
    }
}

/// File extension badge: neutral matte pill, no colour (the kind is already the group title).
private struct FormatPill: View {
    let ext: String
    let kind: MediaKind?

    var body: some View {
        StatusPill(text: ext.isEmpty ? "?" : ext)
    }
}

// MARK: - Status bar (§2, §5, §7)

struct StatusBar: View {
    @State private var converter = Converter.shared
    @AppStorage("outputFolder") private var outputFolder: String = ""
    let height: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            status
            if !converter.undoable.isEmpty {
                QuietButton(title: "Undo", symbol: "arrow.uturn.backward", size: TypeScale.small) {
                    withAnimation(Motion.anim(Motion.standard)) { converter.undoLast() }
                }
                .help("Undo the last conversion: remove new files and restore originals from Trash")
                .transition(.opacity)
            }
            Spacer(minLength: 8)
            HStack(spacing: 5) {
                Image(systemName: "folder")
                    .font(.system(size: 10, weight: .medium))
                Text(outputFolder.isEmpty ? "Next to originals" : URL(fileURLWithPath: outputFolder).lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .font(.system(size: TypeScale.small))
            .foregroundStyle(Color.quiet)
            .help("Converted files go \(outputFolder.isEmpty ? "next to the originals" : "to " + outputFolder)")
        }
        .padding(.horizontal, 16)
        .frame(height: height)
        .background(Color.window)
        .animation(Motion.anim(Motion.standard), value: converter.undoable.isEmpty)
    }

    @ViewBuilder private var status: some View {
        let total = converter.jobs.count
        if converter.isRunning {
            HStack(spacing: 10) {
                NeutralProgressBar(value: converter.overallProgress).frame(width: 110)
                Text("\(converter.finishedCount) of \(converter.jobs.filter { $0.status != .ready }.count) converted")
                    .font(.system(size: TypeScale.small))
                    .monospacedDigit()
                    .foregroundStyle(Color.quiet)
            }
        } else if total == 0 {
            Text("No files")
                .font(.system(size: TypeScale.small))
                .foregroundStyle(Color.quiet)
        } else {
            let done = converter.doneCount, failed = converter.failedCount
            Text([
                "\(total) \(total == 1 ? "file" : "files")",
                done > 0 ? "\(done) converted" : nil,
                failed > 0 ? "\(failed) failed" : nil,
            ].compactMap { $0 }.joined(separator: " - "))
                .font(.system(size: TypeScale.small))
                .monospacedDigit()
                .foregroundStyle(Color.quiet)
        }
    }
}

// MARK: - Modal Popups (§3, §14)

/// Group settings panel over the dimmed window: 14 pt corners, `edge` border, heavy shadow,
/// top-left close button, Esc and click-outside dismissal, scroll-blocked backdrop (§14).
struct GroupSettingsPopup: View {
    let kind: MediaKind
    let close: () -> Void
    let requestSaveAsNew: (String) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            modalBackdrop
                .background(ScrollBlocker())
                .ignoresSafeArea()
                .onTapGesture(perform: close)

            if let binding = model.binding(kind) {
                let t = binding.wrappedValue
                let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        IconButton(symbol: "xmark", size: 26, symbolSize: 11, weight: .bold, label: "Close", action: close)
                            .keyboardShortcut(.cancelAction)
                        Text(t.name == t.format.title ? t.name : "\(t.name) - \(t.format.title)")
                            .font(.system(size: TypeScale.popup, weight: .semibold))
                            .foregroundStyle(Color.strong)
                            .lineLimit(1)
                        Spacer()
                        RaisedMenu(title: "Save", compact: true) {
                            Button("Save to \"\(model.saved(kind)?.name ?? t.name)\"") { model.saveToTemplate(kind) }
                            Button("Save as New Template…") {
                                requestSaveAsNew(TemplateStore.shared.uniqueName(t.name))
                            }
                            Divider()
                            Button("Revert to Template") { model.revert(kind) }
                        }
                        .disabled(!model.isModified(kind))
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 16)
                    .padding(.bottom, 12)

                    Hairline()

                    ViewThatFits(in: .vertical) {
                        ParameterForm(t: binding, collapsible: true)
                            .padding(.horizontal, 22)
                            .padding(.top, 8)
                            .padding(.bottom, 16)
                            .fixedSize(horizontal: false, vertical: true)
                        ScrollView {
                            ParameterForm(t: binding, collapsible: true)
                                .padding(.horizontal, 22)
                                .padding(.top, 8)
                                .padding(.bottom, 16)
                                .overlayScroller()
                        }
                        .frame(height: 360)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 520)
                .background(shape.fill(Color.page))
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.lineStrong, lineWidth: 1))
                .shadow(color: .black.opacity(0.55), radius: 24, y: 10)
                .padding(.horizontal, 48)
                .padding(.vertical, 32)
            }
        }
    }
}

/// Small modal panel for naming a new template (§14).
struct NewTemplatePopup: View {
    @Binding var name: String
    let save: () -> Void
    let close: () -> Void

    var body: some View {
        ZStack {
            modalBackdrop
                .background(ScrollBlocker())
                .ignoresSafeArea()
                .onTapGesture(perform: close)

            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    IconButton(symbol: "xmark", size: 26, symbolSize: 11, weight: .bold, label: "Close", action: close)
                        .keyboardShortcut(.cancelAction)
                    Text("New template")
                        .font(.system(size: TypeScale.popup, weight: .semibold))
                        .foregroundStyle(Color.strong)
                    Spacer()
                }
                Text("Saves these settings as a template you can pick again later.")
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.soft)
                RaisedTextField(placeholder: "Template name", text: $name, autoFocus: true, onSubmit: save, onCancel: close)
                HStack {
                    Spacer()
                    QuietButton(title: "Cancel", action: close)
                    RaisedButton(title: "Save", primary: true, action: save)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 16)
            .frame(maxWidth: 380)
            .background(shape.fill(Color.page))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.lineStrong, lineWidth: 1))
            .shadow(color: .black.opacity(0.55), radius: 24, y: 10)
            .padding(.horizontal, 48)
        }
    }
}
