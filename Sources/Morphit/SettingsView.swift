import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, templates
    var id: String { rawValue }
    var title: String { self == .general ? "General" : "Templates" }
    /// Set before opening Settings to show a given tab ("Edit Templates…").
    @MainActor static var requested: SettingsTab?
}

/// Settings window in the Studio Matte style (§3, §4, §6): a 40 pt top bar on `window` with a raised
/// segmented switcher, General on `page`, and Templates with a `window` sidebar + `page` sheet.
struct SettingsView: View {
    @State private var tab: SettingsTab = .general
    @State private var window: NSWindow?
    @State private var contentOpacity = 1.0
    @State private var resizeID = 0

    private func size(_ t: SettingsTab) -> CGSize {
        switch t {
        case .general: CGSize(width: 520, height: 274)
        case .templates: CGSize(width: 660, height: 470)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if tab == .general { Hairline() }
            Group {
                switch tab {
                case .general:
                    GeneralSettings()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .background(Color.page)
                case .templates:
                    TemplatesSettings()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .opacity(contentOpacity)
        }
        .ignoresSafeArea(.container, edges: .top)
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .background(Color.window)
        .tint(.white)
        .focusEffectDisabled()
        .frame(minWidth: 0, idealWidth: size(tab).width, maxWidth: .infinity,
               minHeight: 0, idealHeight: size(tab).height, maxHeight: .infinity)
        .background(WindowHook(onWindow: { w in
            WindowChrome.configure(w)
            guard window !== w else { return }
            window = w
            w.styleMask.remove(.resizable)
            resize(animated: false)
            SettingsPreload.hideIfPreloading(w)
        }))
        .onChange(of: tab) { resize(animated: true) }
        .onAppear {
            takeRequest()
            #if DEBUG
            let env = ProcessInfo.processInfo.environment
            if env["MORPHIT_SNAPSHOT"] != nil, env["MORPHIT_SNAPSHOT_CYCLE"] != nil {
                Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                    MainActor.assumeIsolated { tab = tab == .general ? .templates : .general }
                }
            }
            #endif
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if let w = note.object as? NSWindow, w === window {
                WindowChrome.configure(w)
            }
            takeRequest()
        }
    }

    private var topBar: some View {
        ZStack {
            DragArea()
            NeutralSegmentedControl(items: SettingsTab.allCases, selection: $tab, title: \.title, fontSize: TypeScale.body)
        }
        .frame(height: WindowChrome.barHeight)
    }

    /// Resizes the window smoothly between tabs while keeping the top edge and horizontal centre fixed.
    private func resize(animated: Bool) {
        guard let w = window else { return }
        let target = size(tab)
        let newSize = CGSize(width: target.width, height: target.height)
        var frame = NSRect(x: (w.frame.midX - newSize.width / 2).rounded(),
                           y: w.frame.maxY - newSize.height,
                           width: newSize.width,
                           height: newSize.height)
        if let screen = w.screen?.visibleFrame {
            frame.origin.x = min(max(frame.minX, screen.minX), screen.maxX - frame.width)
        }
        guard animated, w.isVisible, newSize != w.frame.size else {
            w.setFrame(frame, display: true)
            WindowChrome.placeLights(w)
            contentOpacity = 1
            return
        }
        resizeID += 1
        let id = resizeID
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { contentOpacity = 0 }
        DispatchQueue.main.async {
            guard id == resizeID else { return }
            w.setFrame(frame, display: true, animate: true)
            WindowChrome.placeLights(w)
            guard id == resizeID else { return }
            withAnimation(Motion.anim(.easeOut(duration: 0.18))) { contentOpacity = 1 }
        }
    }

    private func takeRequest() {
        if let r = SettingsTab.requested { tab = r; SettingsTab.requested = nil }
    }
}

/// The Settings window is built once, invisibly, right after launch so its first opening is instant.
@MainActor
enum SettingsPreload {
    private(set) static var active = false
    private static var done = false
    private weak static var main: NSWindow?
    private static var observer: NSObjectProtocol?

    static func start(_ open: () -> Void) {
        guard !done, !active else { return }
        done = true
        active = true
        main = NSApp.keyWindow ?? NSApp.mainWindow
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: nil) { note in
            MainActor.assumeIsolated {
                guard active, let m = main, (note.object as? NSWindow) !== m else { return }
                m.makeKeyAndOrderFront(nil)
            }
        }
        open()
    }

    static func hideIfPreloading(_ w: NSWindow) {
        guard active else { return }
        w.alphaValue = 0
        w.ignoresMouseEvents = true
        if w.isKeyWindow { main?.makeKeyAndOrderFront(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if let o = observer { NotificationCenter.default.removeObserver(o) }
            observer = nil
            w.orderOut(nil)
            w.alphaValue = 1
            w.ignoresMouseEvents = false
            active = false
            if NSApp.keyWindow == nil { main?.makeKeyAndOrderFront(nil) }
        }
    }
}

// MARK: - General

struct GeneralSettings: View {
    @AppStorage("cpuLevel") private var cpu: CPULevel = .balanced
    @AppStorage("outputFolder") private var outputFolder: String = ""
    @AppStorage("trashOriginals") private var trashOriginals = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ParamRow(label: "Save to", detail: "Existing files are never overwritten.") {
                HStack(spacing: 6) {
                    Text(outputFolder.isEmpty ? "Next to originals" : (outputFolder as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: TypeScale.body))
                        .foregroundStyle(Color.quiet)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 165, alignment: .trailing)
                    if !outputFolder.isEmpty {
                        IconButton(symbol: "xmark", size: 22, symbolSize: 10, weight: .semibold, label: "Reset to next to originals") {
                            outputFolder = ""
                        }
                    }
                    RaisedButton(title: "Choose…", size: TypeScale.body) { chooseFolder() }
                }
            }
            .help("An existing file is never replaced: the new one gets a number, like \"Song 2.mp3\".")

            ParamRow(label: "CPU usage", detail: details) {
                NeutralSegmentedControl(items: CPULevel.allCases, selection: $cpu, title: \.title, fontSize: TypeScale.small)
            }
            .help(cpu.help + " " + details)

            ParamRow(label: "Move originals to Trash", detail: "Only after a file converts and saves cleanly.") {
                Toggle("Move originals to Trash", isOn: $trashOriginals)
                    .labelsHidden()
                    .toggleStyle(NeutralSwitchStyle())
            }
            .help("Only after the file has been converted and saved. Never when a conversion fails or is stopped, and never deleted outright.")

            ParamRow(label: "Settings and templates", last: true) {
                HStack(spacing: 6) {
                    QuietButton(title: "Import…") { SettingsTransfer.importFile() }
                    RaisedButton(title: "Export…") { SettingsTransfer.export() }
                }
            }
            .help("One file with these settings and every template: keep a copy, or move them to another Mac.")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var details: String {
        let jobs = cpu.parallelJobs
        let threads = cpu.threadsPerJob == 0 ? "all cores" : "\(cpu.threadsPerJob) threads"
        return "\(jobs) \(jobs == 1 ? "file" : "files") at a time, \(threads) each"
    }

    private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.prompt = "Choose"
        if p.runModal() == .OK, let u = p.url { outputFolder = u.path }
    }
}

// MARK: - Templates

struct TemplatesSettings: View {
    @State private var store = TemplateStore.shared
    @State private var selection: UUID?
    @Environment(\.undoManager) private var undoManager

    private let sheet = UnevenRoundedRectangle(topLeadingRadius: 10, style: .continuous)

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 176)
            Group {
                if let binding = selectedBinding {
                    TemplateEditor(t: binding).id(selection)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No template selected")
                            .font(.system(size: TypeScale.large, weight: .semibold))
                            .foregroundStyle(Color.strong)
                        Text("Choose a template on the left, or add one with +.")
                            .font(.system(size: TypeScale.body))
                            .foregroundStyle(Color.quiet)
                    }
                    .padding(20)
                    .frame(maxWidth: 320, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.03)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Color.page)
            .clipShape(sheet)
            .overlay(sheet.strokeBorder(Color.edge, lineWidth: 1))
            .background(sheet.fill(Color.page).shadow(color: Color.shadow, radius: 6, x: -1, y: 1))
        }
        .onAppear { if selection == nil { selection = store.selectedID ?? store.templates.first?.id } }
        .onChange(of: selection) { store.selectedID = selection }
        .onChange(of: store.templates) {
            if let sel = selection, store.template(sel) == nil {
                selection = store.templates.first?.id
            } else if selection == nil {
                selection = store.templates.first?.id
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .templateRestored)) { note in
            if let id = note.object as? UUID { selection = id }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(MediaKind.allCases.enumerated()), id: \.element.id) { idx, kind in
                        let list = store.templates.filter { $0.format.kind == kind }
                        if !list.isEmpty {
                            Text(kind.title)
                                .font(.system(size: TypeScale.small, weight: .semibold))
                                .foregroundStyle(Color.quiet)
                                .padding(.horizontal, 14)
                                .padding(.top, idx == 0 ? 6 : 14)
                                .padding(.bottom, 4)
                            ForEach(list) { t in
                                TemplateSidebarRow(template: t, selected: selection == t.id) {
                                    selection = t.id
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 12)
                .overlayScroller()
            }
            Hairline().padding(.horizontal, 14)
            HStack(spacing: 4) {
                IconMenu(symbol: "plus", size: 26, symbolSize: 12, weight: .semibold, label: "New template") {
                    ForEach(MediaKind.allCases) { kind in
                        Section(kind.title) {
                            ForEach(OutputFormat.formats(kind)) { f in
                                Button(f.title) { selection = store.add(ConversionTemplate(name: f.title, format: f)).id }
                            }
                        }
                    }
                }
                IconButton(symbol: "plus.square.on.square", size: 26, symbolSize: 11, weight: .semibold, label: "Duplicate template") {
                    if let t = selected { selection = store.duplicate(t).id }
                }
                .disabled(selected == nil)
                IconButton(symbol: "minus", size: 26, symbolSize: 12, weight: .semibold, label: "Delete template (⌘Z undoes)") {
                    deleteSelected()
                }
                .disabled(selected == nil)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
    }

    private func deleteSelected() {
        guard let t = selected else { return }
        let i = store.templates.firstIndex(of: t) ?? 0
        store.delete(t, undoManager: undoManager)
        selection = store.templates.isEmpty ? nil : store.templates[min(i, store.templates.count - 1)].id
    }

    private var selected: ConversionTemplate? { store.template(selection) }

    private var selectedBinding: Binding<ConversionTemplate>? {
        guard let t = selected else { return nil }
        return Binding(get: { store.template(t.id) ?? t }, set: { store.update($0) })
    }
}

private struct TemplateSidebarRow: View {
    let template: ConversionTemplate
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(template.name)
                    .font(.system(size: TypeScale.body, weight: selected ? .medium : .regular))
                    .foregroundStyle(Color.strong)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(template.format.title)
                    .font(.system(size: TypeScale.small))
                    .foregroundStyle(Color.quiet)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(height: 26)
            .background(selected ? Color.selection : (hover ? Color.white.opacity(0.04) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(template.summary)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

struct TemplateEditor: View {
    @Binding var t: ConversionTemplate

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 0) {
                    ParamRow(label: "Name") {
                        RaisedTextField(placeholder: "Template name", text: $t.name, onBlur: {
                            let trimmed = t.name.trimmingCharacters(in: .whitespacesAndNewlines)
                            t.name = trimmed.isEmpty ? t.format.title : trimmed
                        })
                        .frame(width: 220)
                    }
                    ParamRow(label: "Format", last: true) {
                        RaisedMenu(title: t.format.title, compact: true) {
                            ForEach(MediaKind.allCases) { kind in
                                Section(kind.title) {
                                    ForEach(OutputFormat.formats(kind)) { f in
                                        Button {
                                            t.format = f
                                        } label: {
                                            if t.format == f { Label(f.title, systemImage: "checkmark") } else { Text(f.title) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .help(t.format.detail)
                }
                ParameterForm(t: $t, collapsible: true)
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 28)
            .overlayScroller()
        }
    }
}
