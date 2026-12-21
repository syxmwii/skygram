import Foundation
import UIKit
import AVFoundation
import UniformTypeIdentifiers

struct NortGramCue {
    let start: Double
    let end: Double
    let text: String

    static func parse(_ source: String) -> [NortGramCue] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        func timestamp(_ raw: String) -> Double? {
            guard let stamp = raw.split(whereSeparator: { $0.isWhitespace }).first else { return nil }
            let parts = stamp.replacingOccurrences(of: ",", with: ".").components(separatedBy: ":")
            guard (2 ... 3).contains(parts.count), let seconds = Double(parts.last!), seconds >= 0, seconds < 60,
                  let minutes = Int(parts[parts.count - 2]), (0 ..< 60).contains(minutes),
                  let hours = Int(parts.count == 3 ? parts[0] : "0"), (0 ... 999).contains(hours) else { return nil }
            return Double(hours * 3600 + minutes * 60) + seconds
        }
        var result: [NortGramCue] = []
        var index = 0
        while index < lines.count, result.count < 50_000 {
            let time = lines[index].components(separatedBy: "-->")
            index += 1
            guard time.count == 2, let start = timestamp(time[0]), let end = timestamp(time[1]), end > start else { continue }
            let first = index
            while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).isEmpty { index += 1 }
            let value = lines[first ..< index].joined(separator: "\n").prefix(2048).replacingOccurrences(of: "<[^>]{1,100}>", with: "", options: .regularExpression)
            if !value.isEmpty { result.append(NortGramCue(start: start, end: end, text: value)) }
        }
        return result.sorted { $0.start < $1.start }
    }

    static func active(_ cues: [NortGramCue], at time: Double) -> String? {
        var low = 0
        var high = cues.count
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        guard low > 0, time < cues[low - 1].end else { return nil }
        return cues[low - 1].text
    }
}

final class NortGramSubtitles: NSObject, UIDocumentPickerDelegate {
    private let label = UILabel()
    private var cues: [NortGramCue] = []
    private var timer: Foundation.Timer?
    private var generation = 0
    private var russian = false
    private var present: ((UIViewController) -> Void)?
    var timestamp: (() -> Double?)?

    deinit { timer?.invalidate() }

    func reset() {
        generation += 1
        self.timer?.invalidate()
        self.timer = nil
        self.cues = []
        self.label.removeFromSuperview()
        self.label.text = nil
        self.present = nil
        self.timestamp = nil
    }

    func layout(in bounds: CGRect) {
        let width = max(1, bounds.width - 48)
        let size = self.label.sizeThatFits(CGSize(width: width - 16, height: 140))
        let height = min(140, size.height + 8)
        let bottom = bounds.height > 450 ? CGFloat(118) : 64
        self.label.frame = CGRect(x: (bounds.width - min(width, size.width + 16)) * 0.5, y: max(0, bounds.height - bottom - height), width: min(width, size.width + 16), height: height)
    }

    func choose(in view: UIView, file: URL?, russian: Bool, present: @escaping (UIViewController) -> Void) {
        self.russian = russian
        self.present = present
        let token = self.generation
        let menu = UIAlertController(title: russian ? "Субтитры" : "Subtitles", message: file == nil ? (russian ? "Для встроенных дорожек скачайте видео" : "Download the video for embedded tracks") : nil, preferredStyle: .alert)
        menu.addAction(UIAlertAction(title: russian ? "Из файла · SRT, VTT" : "From file · SRT, VTT", style: .default) { [weak self] _ in
            guard let self, self.generation == token else { return }
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: ["srt", "vtt"].compactMap { UTType(filenameExtension: $0) } + [.plainText], asCopy: true)
            picker.delegate = self
            present(picker)
        })
        if let file {
            menu.addAction(UIAlertAction(title: russian ? "Встроенные дорожки" : "Embedded tracks", style: .default) { [weak self] _ in
                self?.tracks(file, token: token)
            })
        }
        if !self.cues.isEmpty {
            menu.addAction(UIAlertAction(title: russian ? "Выключить" : "Off", style: .default) { [weak self] _ in self?.reset() })
        }
        menu.addAction(UIAlertAction(title: russian ? "Отмена" : "Cancel", style: .cancel))
        self.label.font = .systemFont(ofSize: 17, weight: .semibold)
        self.label.textColor = .white
        self.label.backgroundColor = UIColor.black.withAlphaComponent(0.78)
        self.label.numberOfLines = 4
        self.label.textAlignment = .center
        self.label.layer.cornerRadius = 8
        self.label.clipsToBounds = true
        self.label.isHidden = self.label.text == nil
        view.addSubview(self.label)
        present(menu)
    }

    private func tracks(_ url: URL, token: Int) {
        let asset = AVURLAsset(url: url)
        Task { @MainActor [weak self] in
            let tracks = (try? await asset.loadTracks(withMediaCharacteristic: .legible)) ?? []
            guard let self, self.generation == token else { return }
            guard !tracks.isEmpty else { self.failed(); return }
            let menu = UIAlertController(title: self.russian ? "Дорожка" : "Track", message: nil, preferredStyle: .alert)
            for (index, track) in tracks.enumerated() {
                let code = try? await track.load(.languageCode)
                let name = code.flatMap { Locale.current.localizedString(forLanguageCode: $0) } ?? "CC"
                menu.addAction(UIAlertAction(title: "\(index + 1) · \(name)", style: .default) { [weak self] _ in
                    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                        let result = Self.embedded(asset, track)
                        DispatchQueue.main.async { [weak self] in self?.apply(result, token: token) }
                    }
                })
            }
            menu.addAction(UIAlertAction(title: self.russian ? "Отмена" : "Cancel", style: .cancel))
            if self.generation == token { self.present?(menu) }
        }
    }

    // MPEG-4 timed text contains a two-byte big-endian length and optional style atoms.
    private static func embedded(_ asset: AVAsset, _ track: AVAssetTrack) -> [NortGramCue] {
        guard let reader = try? AVAssetReader(asset: asset) else { return [] }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }
        var result: [NortGramCue] = []
        var total = 0
        while let sample = output.copyNextSampleBuffer() {
            guard let format = CMSampleBufferGetFormatDescription(sample), CMFormatDescriptionGetMediaSubType(format) == 0x74783367,
                  let buffer = CMSampleBufferGetDataBuffer(sample) else { continue }
            let length = CMBlockBufferGetDataLength(buffer)
            total += length
            guard total <= 8_388_608, result.count < 50_000 else { reader.cancelReading(); return [] }
            guard length >= 2, length <= 65536 else { continue }
            var bytes = [UInt8](repeating: 0, count: length)
            let status = bytes.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(buffer, atOffset: 0, dataLength: length, destination: $0.baseAddress!) }
            guard status == 0 else { continue }
            let count = Int(bytes[0]) * 256 + Int(bytes[1])
            guard count > 0, count <= length - 2 else { continue }
            let data = Data(bytes[2 ..< (count + 2)])
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else { continue }
            let start = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            let duration = CMSampleBufferGetDuration(sample).seconds
            if start.isFinite, duration.isFinite, duration > 0 {
                result.append(NortGramCue(start: start, end: start + duration, text: String(text.prefix(2048))))
            }
        }
        return reader.status == .completed ? result.sorted { $0.start < $1.start } : []
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let token = self.generation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let source: String?
            if let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, bytes <= 4_194_304 {
                source = try? String(contentsOf: url, encoding: .utf8)
            } else {
                source = nil
            }
            let result = source.map(NortGramCue.parse) ?? []
            DispatchQueue.main.async { [weak self] in self?.apply(result, token: token) }
        }
    }

    private func failed() {
        let alert = UIAlertController(title: self.russian ? "Нет поддерживаемых субтитров" : "No supported subtitles", message: "UTF-8 · SRT / WebVTT (≤ 4 MB) · MP4 Timed Text", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        self.present?(alert)
    }

    private func apply(_ cues: [NortGramCue], token: Int) {
        guard token == self.generation else { return }
        guard !cues.isEmpty else { self.failed(); return }
        self.cues = cues
        self.timer?.invalidate()
        self.timer = Foundation.Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, let view = self.label.superview, let time = self.timestamp?() else { return }
            let text = NortGramCue.active(self.cues, at: time)
            if text != self.label.text {
                self.label.text = text
                self.label.isHidden = text == nil
                self.layout(in: view.bounds)
            }
        }
    }
}
