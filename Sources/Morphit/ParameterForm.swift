import SwiftUI

/// Flat Studio Matte parameter rows: label on the left, neutral control on the right, 1 pt
/// hairlines between rows and 14 pt air between groups (never `.formStyle(.grouped)` or blue controls).
struct ParamRow<Control: View>: View {
    let label: String
    var detail: String? = nil
    var last: Bool = false
    @ViewBuilder let control: () -> Control

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.system(size: TypeScale.body, weight: .regular))
                        .foregroundStyle(Color.strong)
                    if let detail {
                        Text(detail)
                            .font(.system(size: TypeScale.small))
                            .foregroundStyle(Color.quiet)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 10)
                control()
            }
            .padding(.vertical, 9)
            if !last { Hairline() }
        }
    }
}

/// The parameters of a template, for its format: the everyday ones first, the technical ones in
/// "Advanced settings". Used in the template editor and in the group settings popup.
struct ParameterForm: View {
    @Binding var t: ConversionTemplate
    var collapsible = true
    @State private var advancedOpen = false
    @State private var hoverHeader = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 0) {
                switch t.format.kind {
                case .audio: AudioBase(t: $t)
                case .video: VideoBase(t: $t)
                case .image: ImageBase(t: $t)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                if collapsible {
                    Button {
                        withAnimation(Motion.anim(Motion.standard)) { advancedOpen.toggle() }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Color.quiet)
                                .rotationEffect(.degrees(advancedOpen ? 90 : 0))
                                .frame(width: 10)
                            Text("Advanced settings")
                                .font(.system(size: TypeScale.large, weight: .semibold))
                                .foregroundStyle(hoverHeader ? Color.strong : Color.soft)
                            Spacer()
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { h in withAnimation(Motion.hover) { hoverHeader = h } }

                    if advancedOpen {
                        Hairline()
                        VStack(spacing: 0) { advanced }
                            .transition(.opacity)
                    }
                } else {
                    Text("Advanced")
                        .font(.system(size: TypeScale.large, weight: .semibold))
                        .foregroundStyle(Color.soft)
                        .padding(.bottom, 4)
                    Hairline()
                    VStack(spacing: 0) { advanced }
                }
            }
        }
    }

    @ViewBuilder private var advanced: some View {
        switch t.format.kind {
        case .audio: AudioAdvanced(t: $t)
        case .video: VideoAdvanced(t: $t)
        case .image: ImageAdvanced(t: $t)
        }
    }
}

private let sameAsSource = "Same as source"

private func menuItem(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        if selected { Label(title, systemImage: "checkmark") } else { Text(title) }
    }
}

// MARK: - Audio

private struct AudioBase: View {
    @Binding var t: ConversionTemplate

    var body: some View {
        let lossy = t.format.isLossyAudio && !(t.format == .m4a && t.audio.m4aCodec == .alac)
        if lossy {
            ParamRow(label: "Bitrate") {
                RaisedMenu(title: t.audio.bitrate.map { "\($0) kbps" } ?? sameAsSource, compact: true) {
                    menuItem(sameAsSource, selected: t.audio.bitrate == nil) { t.audio.bitrate = nil }
                    Divider()
                    ForEach(t.format == .opus ? AudioSettings.opusBitrates : AudioSettings.bitrates, id: \.self) { b in
                        menuItem("\(b) kbps", selected: t.audio.bitrate == b) { t.audio.bitrate = b }
                    }
                }
            }
            .help("Same as source: the bitrate of the original (320 kbps for lossless sources), within what the format allows.")
        }
        ParamRow(label: "Sample rate") {
            RaisedMenu(title: t.audio.sampleRate.map { String(format: "%g kHz", Double($0) / 1000) } ?? sameAsSource, compact: true) {
                menuItem(sameAsSource, selected: t.audio.sampleRate == nil) { t.audio.sampleRate = nil }
                Divider()
                ForEach(rates, id: \.self) { r in
                    menuItem(String(format: "%g kHz", Double(r) / 1000), selected: t.audio.sampleRate == r) { t.audio.sampleRate = r }
                }
            }
        }
        ParamRow(label: "Channels", last: true) {
            RaisedMenu(title: t.audio.channels.title, compact: true) {
                ForEach(ChannelMode.allCases) { m in
                    menuItem(m.title, selected: t.audio.channels == m) { t.audio.channels = m }
                }
            }
        }
    }

    private var rates: [Int] {
        switch t.format {
        case .mp3, .aac: AudioSettings.sampleRates.filter { $0 <= 48000 }
        case .m4a where t.audio.m4aCodec == .aac: AudioSettings.sampleRates.filter { $0 <= 48000 }
        case .opus: [24000, 48000]
        default: AudioSettings.sampleRates
        }
    }
}

private struct AudioAdvanced: View {
    @Binding var t: ConversionTemplate

    var body: some View {
        let f = t.format
        let hasCover = [.mp3, .m4a, .flac].contains(f)
        if f == .m4a {
            ParamRow(label: "Codec") {
                RaisedMenu(title: t.audio.m4aCodec.title, compact: true) {
                    ForEach(M4ACodec.allCases) { c in
                        menuItem(c.title, selected: t.audio.m4aCodec == c) { t.audio.m4aCodec = c }
                    }
                }
            }
        }
        if [.mp3, .aac, .opus].contains(f) || (f == .m4a && t.audio.m4aCodec == .aac) {
            ParamRow(label: "Bitrate mode") {
                RaisedMenu(title: t.audio.bitrateMode.title, compact: true) {
                    ForEach(BitrateMode.allCases) { m in
                        menuItem(m.title, selected: t.audio.bitrateMode == m) { t.audio.bitrateMode = m }
                    }
                }
            }
        }
        if f == .wav || f == .flac || (f == .m4a && t.audio.m4aCodec == .alac) {
            ParamRow(label: "Bit depth") {
                RaisedMenu(title: bitDepthLabel(t.audio.bitDepth), compact: true) {
                    menuItem(sameAsSource, selected: t.audio.bitDepth == nil) { t.audio.bitDepth = nil }
                    Divider()
                    menuItem("16-bit", selected: t.audio.bitDepth == 16) { t.audio.bitDepth = 16 }
                    menuItem("24-bit", selected: t.audio.bitDepth == 24) { t.audio.bitDepth = 24 }
                    if f == .wav {
                        menuItem("32-bit float", selected: t.audio.bitDepth == 32) { t.audio.bitDepth = 32 }
                    }
                }
            }
        }
        if f == .flac {
            ParamRow(label: "Compression level") {
                NeutralStepper(value: $t.audio.flacLevel, range: 0...12,
                               labelText: "\(t.audio.flacLevel)\(t.audio.flacLevel == 5 ? " (standard)" : "")")
            }
            .help("Higher levels make slightly smaller files and take longer. The sound is identical.")
        }
        ParamRow(label: "Loudness normalisation (EBU R128, -16 LUFS)") {
            Toggle("Loudness normalisation", isOn: $t.audio.normalize)
                .labelsHidden()
                .toggleStyle(NeutralSwitchStyle())
        }
        ParamRow(label: "Keep tags (title, artist, album…)", last: !hasCover) {
            Toggle("Keep tags", isOn: $t.audio.keepMetadata)
                .labelsHidden()
                .toggleStyle(NeutralSwitchStyle())
        }
        if hasCover {
            ParamRow(label: "Keep cover art", last: true) {
                Toggle("Keep cover art", isOn: $t.audio.keepCover)
                    .labelsHidden()
                    .toggleStyle(NeutralSwitchStyle())
            }
        }
    }

    private func bitDepthLabel(_ d: Int?) -> String {
        switch d {
        case nil: sameAsSource
        case 32: "32-bit float"
        case let v?: "\(v)-bit"
        }
    }
}

// MARK: - Video

private struct VideoBase: View {
    @Binding var t: ConversionTemplate

    var body: some View {
        let f = t.format
        if f.videoCodecs.count > 1 {
            ParamRow(label: "Codec") {
                RaisedMenu(title: t.video.codec?.title ?? sameAsSource, compact: true) {
                    menuItem(sameAsSource, selected: t.video.codec == nil) { t.video.codec = nil }
                    Divider()
                    ForEach(f.videoCodecs) { c in
                        menuItem(c.title, selected: t.video.codec == c) { t.video.codec = c }
                    }
                }
            }
            .help("Same as source: the original codec is kept when \(f.title) can hold it (no re-encoding, no loss); otherwise \(f.videoCodecs[0].title).")
        }
        if f != .gif && t.video.codec != .prores {
            ParamRow(label: "Quality") {
                RaisedMenu(title: t.video.quality.title, compact: true) {
                    ForEach(VideoQuality.allCases) { q in
                        if q == .custom { Divider() }
                        menuItem(q.title, selected: t.video.quality == q) {
                            t.video.quality = q
                            if q == .custom, t.video.bitrate == nil { t.video.bitrate = range.medium }
                        }
                    }
                }
            }
            .help("Same as source: the original's bitrate (the stream is copied when nothing else changes). High, Medium and Small file use constant quality. Custom bitrate: choose the kbps within a range that suits the resolution, frame rate and codec.")
            if t.video.quality == .custom {
                BitrateSlider(kbps: Binding(get: { t.video.bitrate ?? range.medium }, set: { t.video.bitrate = $0 }), range: range)
            }
        }
        ParamRow(label: "Resolution") {
            RaisedMenu(title: t.video.resolution.map(label) ?? sameAsSource, compact: true) {
                menuItem(sameAsSource, selected: t.video.resolution == nil) { t.video.resolution = nil }
                Divider()
                ForEach(VideoSettings.resolutions, id: \.self) { r in
                    menuItem(label(r), selected: t.video.resolution == r) { t.video.resolution = r }
                }
            }
        }
        .help("Fits the short side; vertical videos stay vertical. Never enlarged.")
        ParamRow(label: "Frame rate", last: f == .gif) {
            RaisedMenu(title: t.video.frameRate.map { "\(formatNumber($0)) fps" } ?? sameAsSource, compact: true) {
                menuItem(sameAsSource, selected: t.video.frameRate == nil) { t.video.frameRate = nil }
                Divider()
                ForEach(VideoSettings.frameRates, id: \.self) { r in
                    menuItem("\(formatNumber(r)) fps", selected: t.video.frameRate == r) { t.video.frameRate = r }
                }
            }
        }
        if f != .gif {
            ParamRow(label: "Audio track", last: t.video.audio != .reencode) {
                RaisedMenu(title: t.video.audio.title, compact: true) {
                    ForEach(AudioTrackMode.allCases) { m in
                        menuItem(m.title, selected: t.video.audio == m) { t.video.audio = m }
                    }
                }
            }
            .help("Same as source: copied when \(f.title) takes it, otherwise converted to \(f == .webm ? "Opus" : "AAC") at the original bitrate.")
            if t.video.audio == .reencode {
                ParamRow(label: "Audio bitrate", last: true) {
                    RaisedMenu(title: t.video.audioBitrate.map { "\($0) kbps" } ?? sameAsSource, compact: true) {
                        menuItem(sameAsSource, selected: t.video.audioBitrate == nil) { t.video.audioBitrate = nil }
                        Divider()
                        ForEach(AudioSettings.bitrates, id: \.self) { b in
                            menuItem("\(b) kbps", selected: t.video.audioBitrate == b) { t.video.audioBitrate = b }
                        }
                    }
                }
            }
        }
    }

    private var range: BitrateRange {
        BitrateRange(codec: t.video.codec, format: t.format, resolution: t.video.resolution, frameRate: t.video.frameRate)
    }

    private func label(_ r: Int) -> String {
        switch r {
        case 2160: "2160p (4K)"
        case 1440: "1440p"
        default: "\(r)p"
        }
    }
}

/// Video bitrate in kbps, within the range that makes sense for the other settings. The scale is
/// logarithmic (each step of the slider is the same proportion).
private struct BitrateSlider: View {
    @Binding var kbps: Int
    let range: BitrateRange

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Text("Bitrate")
                        .font(.system(size: TypeScale.body))
                        .foregroundStyle(Color.strong)
                    NeutralSlider(value: Binding(get: { position(kbps) }, set: { kbps = value($0) }), range: 0...1)
                        .frame(minWidth: 130)
                    Text(verbatim: formatKbps(kbps))
                        .font(.system(size: TypeScale.body))
                        .monospacedDigit()
                        .foregroundStyle(Color.soft)
                        .frame(width: 72, alignment: .trailing)
                }
                HStack {
                    Text(verbatim: range.label(kbps))
                    Spacer()
                    Text(verbatim: "\(formatKbps(range.min)) - \(formatKbps(range.max)) for \(String(range.shortSide))p - \(formatNumber(range.fps)) fps - \(range.codec.title)\(range.assumed ? " source" : "")")
                        .monospacedDigit()
                }
                .font(.system(size: TypeScale.small))
                .foregroundStyle(Color.quiet)
            }
            .padding(.vertical, 9)
            Hairline()
        }
        .onChange(of: range.max) { kbps = min(max(kbps, range.min), range.max) }
        .onChange(of: range.min) { kbps = min(max(kbps, range.min), range.max) }
        .help(range.assumed ? "With resolution or frame rate \"Same as source\", the range is shown for a 1080p, 30 fps source; the bitrate is scaled to the real picture size." : "Bits per second of video. Higher: better quality and larger files.")
    }

    private func position(_ k: Int) -> Double {
        let lo = log(Double(range.min)), hi = log(Double(range.max))
        guard hi > lo else { return 0 }
        return min(max((log(Double(max(k, 1))) - lo) / (hi - lo), 0), 1)
    }

    private func value(_ p: Double) -> Int {
        let lo = log(Double(range.min)), hi = log(Double(range.max))
        return min(max(BitrateRange.nice(exp(lo + p * (hi - lo))), range.min), range.max)
    }
}

private struct VideoAdvanced: View {
    @Binding var t: ConversionTemplate

    var body: some View {
        let f = t.format
        if f == .gif {
            ParamRow(label: "Loop forever", last: true) {
                Toggle("Loop forever", isOn: $t.video.gifLoop)
                    .labelsHidden()
                    .toggleStyle(NeutralSwitchStyle())
            }
        } else {
            if f != .webm && t.video.codec != .prores {
                ParamRow(label: "Encoder") {
                    RaisedMenu(title: t.video.encoder.title, compact: true) {
                        ForEach(EncoderChoice.allCases) { e in
                            menuItem(e.title, selected: t.video.encoder == e) { t.video.encoder = e }
                        }
                    }
                }
                .help("Automatic: the Mac's hardware encoder for H.264 and HEVC (fast), software for AV1 and VP9.")
            }
            ParamRow(label: "Encoding speed") {
                RaisedMenu(title: t.video.speed.title, compact: true) {
                    ForEach(EncoderSpeed.allCases) { s in
                        menuItem(s.title, selected: t.video.speed == s) { t.video.speed = s }
                    }
                }
            }
            .help("Software encoders only. Slower makes smaller files at the same quality.")
            ParamRow(label: "Custom CRF") {
                Toggle("Custom CRF", isOn: Binding(get: { t.video.crf != nil }, set: { t.video.crf = $0 ? 23 : nil }))
                    .labelsHidden()
                    .toggleStyle(NeutralSwitchStyle())
            }
            .help("Constant Rate Factor for the software encoders: lower is better quality and larger files. Overrides Quality.")
            if let crf = t.video.crf {
                ParamRow(label: "CRF") {
                    NeutralStepper(value: Binding(get: { crf }, set: { t.video.crf = $0 }), range: 0...63, labelText: "\(crf)")
                }
            }
            ParamRow(label: "Keep all audio tracks") {
                Toggle("Keep all audio tracks", isOn: $t.video.allAudioTracks)
                    .labelsHidden()
                    .toggleStyle(NeutralSwitchStyle())
            }
            if f != .webm {
                ParamRow(label: "Keep subtitles") {
                    Toggle("Keep subtitles", isOn: $t.video.keepSubtitles)
                        .labelsHidden()
                        .toggleStyle(NeutralSwitchStyle())
                }
                .help(f == .mkv ? "All subtitle tracks are copied." : "Text subtitles are kept; picture subtitles (Blu-ray, DVD) need MKV.")
            }
            ParamRow(label: "Keep metadata and chapters", last: true) {
                Toggle("Keep metadata and chapters", isOn: $t.video.keepMetadata)
                    .labelsHidden()
                    .toggleStyle(NeutralSwitchStyle())
            }
        }
    }
}

// MARK: - Image

private struct ImageBase: View {
    @Binding var t: ConversionTemplate

    var body: some View {
        let f = t.format
        if f.isLossyImage && !(f == .webp && t.image.lossless) {
            ParamRow(label: "Quality") {
                RaisedMenu(title: t.image.quality == nil ? sameAsSource : "Custom", compact: true) {
                    menuItem(sameAsSource, selected: t.image.quality == nil) { t.image.quality = nil }
                    menuItem("Custom", selected: t.image.quality != nil) { if t.image.quality == nil { t.image.quality = 85 } }
                }
            }
            .help("Same as source: a JPEG's own quality, read from the file; 90 for other compressed images, 95 for lossless ones.")
            if let q = t.image.quality {
                ParamRow(label: "Value") {
                    HStack(spacing: 10) {
                        NeutralSlider(value: Binding(get: { Double(q) }, set: { t.image.quality = Int($0.rounded()) }),
                                      range: 1...100, step: 1)
                            .frame(width: 140)
                        Text("\(q)")
                            .font(.system(size: TypeScale.body))
                            .monospacedDigit()
                            .foregroundStyle(Color.soft)
                            .frame(width: 30, alignment: .trailing)
                    }
                }
            }
        }
        ParamRow(label: "Resize") {
            RaisedMenu(title: t.image.resize.title, compact: true) {
                ForEach(ResizeMode.allCases) { m in
                    menuItem(m.title, selected: t.image.resize == m) {
                        t.image.resize = m
                        t.image.resizeValue = m.defaultValue
                    }
                    if m == .none { Divider() }
                }
            }
        }
        if t.image.resize != .none {
            ParamRow(label: t.image.resize.title) {
                HStack(spacing: 6) {
                    ResizeNumberField(value: $t.image.resizeValue)
                        .frame(width: 84)
                    Text(t.image.resize.unit)
                        .font(.system(size: TypeScale.body))
                        .foregroundStyle(Color.quiet)
                }
            }
        }
        ParamRow(label: "Metadata", last: true) {
            RaisedMenu(title: t.image.metadata.title, compact: true) {
                ForEach(MetadataMode.allCases) { m in
                    menuItem(m.title, selected: t.image.metadata == m) { t.image.metadata = m }
                }
            }
            .disabled(f.imageViaFFmpeg)
        }
        .help(f.imageViaFFmpeg ? "\(f.title) files are written without metadata." : "EXIF, GPS, IPTC and XMP. Remove location takes out the GPS coordinates and place names.")
    }
}

private struct ResizeNumberField: View {
    @Binding var value: Double
    @State private var text: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: TypeScale.body))
            .monospacedDigit()
            .foregroundStyle(Color.strong)
            .multilineTextAlignment(.trailing)
            .focused($focused)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .matteField(focused: focused, cornerRadius: 7)
            .onAppear { text = formatNumber(value) }
            .onChange(of: value) { if !focused { text = formatNumber(value) } }
            .onChange(of: focused) { if !focused { commit() } }
            .onSubmit { commit() }
            .onKeyPress(.escape) {
                text = formatNumber(value)
                focused = false
                return .handled
            }
    }

    private func commit() {
        let cleaned = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        if let v = Double(cleaned), v > 0 {
            value = v
            text = formatNumber(v)
        } else {
            text = formatNumber(value)
        }
    }
}

private struct ImageAdvanced: View {
    @Binding var t: ConversionTemplate

    var body: some View {
        let f = t.format
        let hasExtra = f == .tiff || f == .webp
        ParamRow(label: "Allow enlarging") {
            Toggle("Allow enlarging", isOn: $t.image.enlarge)
                .labelsHidden()
                .toggleStyle(NeutralSwitchStyle())
        }
        .help("Off: an image smaller than the target size is kept at its size.")
        ParamRow(label: "Colour profile", last: !hasExtra) {
            RaisedMenu(title: t.image.color.title, compact: true) {
                ForEach(ColorMode.allCases) { c in
                    menuItem(c.title, selected: t.image.color == c) { t.image.color = c }
                }
            }
            .disabled(f.imageViaFFmpeg)
        }
        .help(f.imageViaFFmpeg ? "\(f.title) files are always converted to sRGB." : "Display P3 and other wide-gamut photos keep their profile unless converted.")
        if f == .tiff {
            ParamRow(label: "Compression", last: true) {
                RaisedMenu(title: t.image.tiffCompression?.title ?? sameAsSource, compact: true) {
                    menuItem(sameAsSource, selected: t.image.tiffCompression == nil) { t.image.tiffCompression = nil }
                    Divider()
                    ForEach(TIFFCompression.allCases) { c in
                        menuItem(c.title, selected: t.image.tiffCompression == c) { t.image.tiffCompression = c }
                    }
                }
            }
            .help("Same as source: a TIFF's own compression; LZW (lossless) for other images.")
        }
        if f == .webp {
            ParamRow(label: "Lossless", last: true) {
                Toggle("Lossless", isOn: $t.image.lossless)
                    .labelsHidden()
                    .toggleStyle(NeutralSwitchStyle())
            }
        }
        if f == .jpg || f == .bmp || f == .avif {
            Text("Transparent areas are filled with white: \(f.title) has no transparency.")
                .font(.system(size: TypeScale.small))
                .foregroundStyle(Color.quiet)
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
