import AppKit
import Foundation
import Observation
import os

/// One file in the list.
@MainActor @Observable
final class Job: Identifiable {
    enum Status: Equatable {
        case ready
        case waiting
        case running(Double?)          // fraction done, nil when unknown
        case done(URL)
        case failed(String)
        case skipped(String)
        case cancelled
    }

    let id = UUID()
    let url: URL
    /// From the file type; for types macOS doesn't know, from ffprobe once the file has been read.
    var kind: MediaKind?
    var status: Status = .ready
    var detail = ""                    // "1920×1080 · 2:31" once read
    var note: String?                  // an adaptation worth knowing ("Mixed down to stereo…")
    var trashed = false
    /// Where the original went in the Trash, so Undo can put it back.
    var trashedTo: URL?

    init(url: URL) {
        self.url = url
        kind = mediaKind(of: url)
    }

    var isFinished: Bool {
        switch status {
        case .done, .failed, .skipped, .cancelled: true
        default: false
        }
    }
    var isActive: Bool {
        switch status {
        case .waiting, .running: true
        default: false
        }
    }
}

/// Names the output after the original, next to it or in the chosen folder. An existing file is
/// never overwritten: the new one gets " 2", " 3"…
func outputURL(for input: URL, format: OutputFormat, folder: URL?, reserved: Set<String>) -> URL {
    let dir = folder ?? input.deletingLastPathComponent()
    let base = input.deletingPathExtension().lastPathComponent
    let ext = format.fileExtension
    var candidate = dir.appendingPathComponent(base).appendingPathExtension(ext)
    var n = 2
    while FileManager.default.fileExists(atPath: candidate.path) || reserved.contains(candidate.path) {
        candidate = dir.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext)
        n += 1
    }
    return candidate
}

/// Converts a list of files with one template, several at a time according to the CPU level.
@MainActor @Observable
final class Converter {
    static let shared = Converter()

    var jobs: [Job] = []
    private(set) var isRunning = false
    private var runTask: Task<Void, Never>?
    /// Output names taken by conversions in progress (not on disk yet).
    private var reserved = Set<String>()

    var finishedCount: Int { jobs.filter(\.isFinished).count }
    var failedCount: Int { jobs.filter { if case .failed = $0.status { true } else { false } }.count }
    var doneCount: Int { jobs.filter { if case .done = $0.status { true } else { false } }.count }

    /// Overall progress of the current batch (0…1).
    var overallProgress: Double {
        let batch = jobs.filter { $0.status != .ready }
        guard !batch.isEmpty else { return 0 }
        let sum = batch.reduce(0.0) { acc, j in
            switch j.status {
            case .running(let f): acc + (f ?? 0)
            case .done, .failed, .skipped, .cancelled: acc + 1
            default: acc
            }
        }
        return sum / Double(batch.count)
    }

    // MARK: Adding files

    func add(_ urls: [URL]) {
        Task { await addAsync(urls) }
    }

    func addAsync(_ urls: [URL]) async {
        let expanded = await Task.detached(priority: .userInitiated) { Self.expand(urls) }.value
        var existing = Set(jobs.map { $0.url.standardizedFileURL.path })
        var added: [Job] = []
        for url in expanded where existing.insert(url.standardizedFileURL.path).inserted {
            let j = Job(url: url)
            jobs.append(j)
            added.append(j)
        }
        describeLater(added)
    }

    /// Reads size, codec and duration of new files in the background, one after the other.
    private func describeLater(_ list: [Job]) {
        guard !list.isEmpty else { return }
        Task {
            for j in list where j.detail.isEmpty && jobs.contains(where: { $0.id == j.id }) {
                let url = j.url
                if j.kind == .image, url.pathExtension.lowercased() != "gif" {
                    if let i = await Task.detached(priority: .utility, operation: { ImageConvert.info(url) }).value {
                        j.detail = "\(i.width)×\(i.height)"
                    }
                } else if j.kind == nil,
                          let i = await Task.detached(priority: .utility, operation: { ImageConvert.info(url) }).value {
                    j.kind = .image
                    j.detail = "\(i.width)×\(i.height)"
                } else if let info = try? await Probe.run(url), info.video != nil || !info.audio.isEmpty {
                    if j.kind == nil { j.kind = info.video != nil ? .video : .audio }
                    if j.detail.isEmpty { j.detail = describe(info) }
                } else if j.kind == nil {
                    j.detail = "Not an audio, video or image file"
                }
            }
        }
    }

    /// Files as they are; folders searched recursively for audio, video and images.
    nonisolated private static func expand(_ urls: [URL]) -> [URL] {
        var out: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue && !url.pathExtension.lowercased().hasSuffix("bundle") {
                let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .contentTypeKey],
                                                       options: [.skipsHiddenFiles, .skipsPackageDescendants])
                var found: [URL] = []
                while let f = e?.nextObject() as? URL {
                    if (try? f.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true, mediaKind(of: f) != nil { found.append(f) }
                }
                out += found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            } else {
                out.append(url)
            }
        }
        return out
    }

    func remove(_ job: Job) {
        guard !job.isActive else { return }
        jobs.removeAll { $0.id == job.id }
    }

    func clearFinished() { jobs.removeAll { $0.isFinished } }
    func clearAll() { if !isRunning { jobs.removeAll() } }

    // MARK: Running

    /// Files waiting for a free slot, each with the template of its group.
    private var queue: [(Job, ConversionTemplate)] = []
    private var batch: [Job] = []

    static func startable(_ j: Job) -> Bool {
        switch j.status {
        case .ready, .failed, .cancelled, .skipped: true
        default: false
        }
    }

    /// Converts these files with `template` (failed and stopped ones are tried again). While a
    /// conversion is running, they join the queue.
    func enqueue(_ list: [Job], _ template: ConversionTemplate) {
        let todo = list.filter(Self.startable)
        guard !todo.isEmpty else { return }
        for j in todo { j.status = .waiting; j.note = nil; queue.append((j, template)) }
        batch += todo
        if !isRunning { run() }
    }

    private func run() {
        isRunning = true
        lastBatch = []
        let cpu = Prefs.cpu
        let folder = Prefs.outputFolder
        let trash = Prefs.trashOriginals
        Notifier.prepare()
        runTask = Task {
            await withTaskGroup(of: Void.self) { group in
                func launch() async {
                    guard let (job, t) = await self.takeNext() else { return }
                    group.addTask { await self.convert(job, t, cpu: cpu, folder: folder, trash: trash) }
                }
                for _ in 0..<cpu.parallelJobs { await launch() }
                while await group.next() != nil {
                    if Task.isCancelled { continue }
                    await launch()
                }
            }
            for (j, _) in queue where j.status == .waiting { j.status = .cancelled }
            queue.removeAll()
            let finished = batch
            batch = []
            lastBatch = finished.filter { if case .done = $0.status { true } else { false } }
            isRunning = false
            let ok = finished.filter { if case .done = $0.status { true } else { false } }.count
            let bad = finished.filter { if case .failed = $0.status { true } else { false } }.count
            if !Task.isCancelled {
                Notifier.notify(bad == 0 ? "Conversion finished" : "Conversion finished with errors",
                                bad == 0 ? "\(ok) \(ok == 1 ? "file" : "files") converted." : "\(ok) converted, \(bad) failed.")
            }
        }
    }

    private func takeNext() -> (Job, ConversionTemplate)? {
        queue.isEmpty ? nil : queue.removeFirst()
    }

    func stop() {
        runTask?.cancel()
    }

    // MARK: Undo

    /// The files the last conversion made, until the next one starts.
    private var lastBatch: [Job] = []

    /// Files of the last conversion that can still be undone: still in the list, still converted.
    var undoable: [Job] {
        guard !isRunning else { return [] }
        let ids = Set(jobs.map(\.id))
        return lastBatch.filter { j in
            guard ids.contains(j.id), case .done = j.status else { return false }
            return true
        }
    }

    /// Undoes the last conversion: the new files are deleted and the originals that went to the
    /// Trash come back where they were. File I/O runs off the main thread.
    func undoLast() {
        let items: [(job: Job, out: URL, trashed: Bool, trashedTo: URL?, orig: URL)] = undoable.compactMap { j in
            guard case .done(let out) = j.status else { return nil }
            return (j, out, j.trashed, j.trashedTo, j.url)
        }
        guard !items.isEmpty else { return }
        lastBatch = []
        Task {
            for item in items {
                let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
                    if item.trashed {
                        guard let t = item.trashedTo, !FileManager.default.fileExists(atPath: item.orig.path),
                              (try? FileManager.default.moveItem(at: t, to: item.orig)) != nil else {
                            return false
                        }
                    }
                    if item.out.standardizedFileURL.path != item.orig.standardizedFileURL.path {
                        try? FileManager.default.removeItem(at: item.out)
                    }
                    return true
                }.value
                if ok {
                    item.job.trashed = false
                    item.job.trashedTo = nil
                    item.job.status = .ready
                    item.job.note = nil
                } else {
                    item.job.note = "Not undone: the original couldn’t be put back from the Trash."
                }
            }
        }
    }

    /// Removes the group's files that aren't converting.
    func clear(_ list: [Job]) {
        let ids = Set(list.filter { !$0.isActive }.map(\.id))
        jobs.removeAll { ids.contains($0.id) }
    }

    private func convert(_ job: Job, _ t: ConversionTemplate, cpu: CPULevel, folder: URL?, trash: Bool) async {
        guard !Task.isCancelled else { return }
        job.status = .running(nil)
        let input = job.url
        guard FileManager.default.fileExists(atPath: input.path) else { job.status = .failed("The file is no longer there."); return }

        // Does this file fit the template? Video → audio extracts the sound; GIF → video works.
        let target = t.format.kind
        let srcKind = job.kind
        let isGIF = input.pathExtension.lowercased() == "gif"
        switch (srcKind, target) {
        case (.image, .image), (.audio, .audio), (.video, .audio), (.video, .video): break
        case (.image, .video) where isGIF: break
        case (.image?, _): job.status = .skipped("An image can’t become \(t.format.title)."); return
        case (.audio?, .video): job.status = .skipped("Audio can’t become a video."); return
        case (.audio?, .image), (.video?, .image): job.status = .skipped("Choose an audio or video template for this file."); return
        case (nil, .image): job.status = .skipped("Not an image."); return
        case (nil, .audio), (nil, .video): break   // unknown type: let ffprobe decide
        }

        if let folder {
            var isDir: ObjCBool = false
            if !FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir) {
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                } catch {
                    job.status = .failed("Output folder “\(folder.lastPathComponent)” is unavailable.")
                    return
                }
            } else if !isDir.boolValue {
                job.status = .failed("Output destination “\(folder.lastPathComponent)” isn’t a folder.")
                return
            }
        }

        let out = outputURL(for: input, format: t.format, folder: folder, reserved: reserved)
        reserved.insert(out.path)
        defer { reserved.remove(out.path) }
        // Written under a hidden temporary name, renamed when complete: a half-written file never
        // carries the final name.
        let part = out.deletingLastPathComponent()
            .appendingPathComponent(".\(out.deletingPathExtension().lastPathComponent).morphit-part.\(out.pathExtension)")
        try? FileManager.default.removeItem(at: part)

        do {
            if target == .image {
                if let i = await Task.detached(priority: .utility, operation: { ImageConvert.info(input) }).value {
                    let (w, h) = ImageConvert.outputSize(width: i.width, height: i.height, t.image)
                    job.detail = (w, h) == (i.width, i.height) ? "\(i.width)×\(i.height)" : "\(i.width)×\(i.height) → \(w)×\(h)"
                }
                try await ImageConvert.convert(input, to: part, t, threads: max(1, cpu.threadsPerJob), qos: cpu.qos)
            } else {
                var info = try await Probe.run(input)
                await Probe.fillMissingBitrates(&info, input)
                if info.video == nil && info.audio.isEmpty { throw ToolError(message: "No audio or video in this file.") }
                job.detail = describe(info)
                let plan = target == .audio
                    ? try MediaPlan.audio(info, t, input: input, output: part, threads: cpu.threadsPerJob)
                    : try MediaPlan.video(info, t, input: input, output: part, threads: cpu.threadsPerJob)
                job.note = plan.notes.first
                let duration = plan.duration
                let throttle = OSAllocatedUnfairLock(initialState: (lastTime: ContinuousClock.Instant.now - .seconds(1), lastValue: -1.0))
                try await runFFmpeg(plan.args, qos: cpu.qos) { seconds in
                    guard duration > 0 else { return }
                    let f = min(1, seconds / duration)
                    let shouldSend = throttle.withLock { state -> Bool in
                        let now = ContinuousClock.Instant.now
                        if f >= 1 || abs(f - state.lastValue) >= 0.01 || now - state.lastTime >= .milliseconds(80) {
                            state.lastTime = now
                            state.lastValue = f
                            return true
                        }
                        return false
                    }
                    guard shouldSend else { return }
                    Task { @MainActor in if case .running = job.status { job.status = .running(f) } }
                }
            }
            try Task.checkCancellation()
            let size = (try? FileManager.default.attributesOfItem(atPath: part.path)[.size] as? Int) ?? 0
            guard size > 0 else { throw ToolError(message: "The converted file came out empty.") }
            // The name may have been taken meanwhile (another app): pick again.
            let final = FileManager.default.fileExists(atPath: out.path)
                ? outputURL(for: input, format: t.format, folder: folder, reserved: reserved) : out
            try FileManager.default.moveItem(at: part, to: final)
            job.status = .done(final)

            // The original goes to the Trash only now: converted, written, renamed, and never the
            // same file as the result. Never deleted outright.
            if trash, final.standardizedFileURL.path != input.standardizedFileURL.path {
                do {
                    var inTrash: NSURL?
                    try FileManager.default.trashItem(at: input, resultingItemURL: &inTrash)
                    job.trashed = true
                    job.trashedTo = inTrash as URL?
                } catch {
                    job.note = "Converted, but the original couldn’t be moved to the Trash."
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: part)
            if Task.isCancelled || error is CancellationError {
                job.status = .cancelled
            } else {
                job.status = .failed(error.localizedDescription)
            }
        }
    }

    private func describe(_ i: MediaInfo) -> String {
        var parts: [String] = []
        if let v = i.video {
            let (w, h) = v.displaySize
            parts.append("\(w)×\(h)")
            parts.append(v.codec.uppercased())
        } else if let a = i.audio.first {
            parts.append(a.codec.replacingOccurrences(of: "pcm_", with: "PCM ").uppercased())
            if let b = i.audioBitrate(a), !MediaInfo.isLossless(a.codec) { parts.append("\(b / 1000) kbps") }
            if a.sampleRate > 0 { parts.append(String(format: "%g kHz", Double(a.sampleRate) / 1000)) }
            parts.append(a.channels == 1 ? "mono" : a.channels == 2 ? "stereo" : "\(a.channels) ch")
        }
        if i.duration > 0 { parts.append(timeString(i.duration)) }
        return parts.joined(separator: " · ")
    }
}

func timeString(_ t: Double) -> String {
    let s = Int(t.rounded())
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}
