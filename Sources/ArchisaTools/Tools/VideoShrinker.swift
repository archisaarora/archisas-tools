import Foundation
import AVFoundation
import CoreMedia

/// Re-encodes a video to land just under a size limit while looking as good as possible.
///
/// Instead of jumping between fixed presets (which drops straight to 640×480 and
/// looks pixelated), it works out the bitrate the limit allows for this video's
/// length, keeps the original resolution unless that bitrate is too low for it,
/// and encodes once. If the file still comes out too big, it adjusts and tries again.
enum VideoShrinker {
    struct Plan {
        var width: Int
        var height: Int
        var videoBitrate: Double
        var audioBitrate: Double
        var fps: Float
    }

    /// Bits per pixel per frame to aim for. Measured on 1080p test footage at a tight limit:
    /// keeping more resolution at the same bitrate looked closest to the original down to
    /// ~0.03; 0.04 keeps that sharpness with a little headroom for noisy real-world video.
    private static let bitsPerPixel = 0.04

    static func shrink(_ url: URL, target: Int64, to out: URL,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> (size: Int64, plan: Plan) {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration > 0, let video = try await asset.loadTracks(withMediaType: .video).first else {
            throw ConvertError("This file has no video to compress.")
        }
        let audio = try await asset.loadTracks(withMediaType: .audio).first
        let (natural, transform, fps, sourceRate) = try await video.load(.naturalSize, .preferredTransform,
                                                                          .nominalFrameRate, .estimatedDataRate)
        var channels = 2
        var sampleRate = 44_100.0
        if let audio, let desc = try await audio.load(.formatDescriptions).first,
           let basic = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee {
            channels = max(1, min(2, Int(basic.mChannelsPerFrame)))
            sampleRate = [44_100.0, 48_000.0].contains(basic.mSampleRate) ? basic.mSampleRate : 44_100
        }

        var budget = Double(target) * 8 * 0.94 / duration   // bits per second for everything, minus container overhead
        var result: (Int64, Plan)?
        for attempt in 0..<3 {
            let plan = makePlan(budget: budget, hasAudio: audio != nil, natural: natural,
                                fps: fps > 0 ? fps : 30, sourceRate: Double(sourceRate))
            try? FileManager.default.removeItem(at: out)
            try await encode(asset: asset, video: video, audio: audio, transform: transform, plan: plan,
                             channels: channels, sampleRate: sampleRate, duration: duration, to: out) { p in
                progress(attempt == 0 ? p : min(1, p))
            }
            let size = Int64((try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? NSNumber)?.int64Value ?? 0)
            result = (size, plan)
            if size <= target { break }
            // The encoder overshot: aim lower by however much it missed, plus a little.
            budget *= Double(target) / Double(size) * 0.93
        }
        guard let result else { throw ConvertError("Couldn't compress this video.") }
        return result
    }

    static func makePlan(budget: Double, hasAudio: Bool, natural: CGSize, fps: Float, sourceRate: Double) -> Plan {
        var audioBits = hasAudio ? 128_000.0 : 0
        var videoBits = budget - audioBits
        if hasAudio && videoBits < 600_000 { audioBits = 64_000; videoBits = budget - audioBits }
        // Never more than the original: an already-small video gets a bit smaller, not bigger.
        if sourceRate > 0 { videoBits = min(videoBits, sourceRate * 0.8) }
        videoBits = max(videoBits, 120_000)

        // Keep full resolution if the bitrate can carry it; otherwise scale down just enough.
        let w0 = abs(natural.width), h0 = abs(natural.height)
        let maxPixels = videoBits / (Double(fps) * bitsPerPixel)
        var scale = min(1, (maxPixels / Double(w0 * h0)).squareRoot())
        let longSide = max(w0, h0)
        scale = min(scale, 3840 / longSide)                 // no bigger than 4K
        scale = max(scale, min(1, 640 / longSide))          // and not smaller than 640 on the long side
        func even(_ v: CGFloat) -> Int { max(2, Int((v * scale / 2).rounded()) * 2) }
        return Plan(width: even(w0), height: even(h0), videoBitrate: videoBits, audioBitrate: audioBits, fps: fps)
    }

    private final class Pump: @unchecked Sendable {
        let reader: AVAssetReader
        let group = DispatchGroup()
        private let lock = NSLock()
        private var lastReported = -1.0

        init(reader: AVAssetReader) { self.reader = reader }

        func run(_ input: AVAssetWriterInput, from output: AVAssetReaderOutput, label: String,
                 onSample: ((CMSampleBuffer) -> Void)? = nil) {
            group.enter()
            var finished = false
            input.requestMediaDataWhenReady(on: DispatchQueue(label: "archisa.shrink.\(label)")) { [self] in
                guard !finished else { return }
                while input.isReadyForMoreMediaData {
                    guard let sample = output.copyNextSampleBuffer(), reader.status == .reading else {
                        finished = true
                        input.markAsFinished()
                        group.leave()
                        return
                    }
                    onSample?(sample)
                    if !input.append(sample) {
                        finished = true
                        reader.cancelReading()
                        input.markAsFinished()
                        group.leave()
                        return
                    }
                }
            }
        }

        func report(_ p: Double, _ progress: @Sendable (Double) -> Void) {
            lock.lock()
            defer { lock.unlock() }
            guard p - lastReported >= 0.01 else { return }
            lastReported = p
            progress(p)
        }
    }

    private static func encode(asset: AVAsset, video: AVAssetTrack, audio: AVAssetTrack?, transform: CGAffineTransform,
                               plan: Plan, channels: Int, sampleRate: Double, duration: Double, to out: URL,
                               progress: @escaping @Sendable (Double) -> Void) async throws {
        let reader = try AVAssetReader(asset: asset)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true

        let videoOut = AVAssetReaderTrackOutput(track: video, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        ])
        videoOut.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOut) else { throw ConvertError("Couldn't read this video.") }
        reader.add(videoOut)

        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: plan.width,
            AVVideoHeightKey: plan.height,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspectFill,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Int(plan.videoBitrate),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: Int(plan.fps.rounded()),
                AVVideoMaxKeyFrameIntervalKey: max(1, Int((plan.fps * 2).rounded())),
                AVVideoAllowFrameReorderingKey: true,
            ] as [String: Any],
        ])
        videoIn.transform = transform
        videoIn.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoIn) else { throw ConvertError("Couldn't set up the video encoder.") }
        writer.add(videoIn)

        var audioPair: (AVAssetReaderTrackOutput, AVAssetWriterInput)?
        if let audio {
            let audioOut = AVAssetReaderTrackOutput(track: audio, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVNumberOfChannelsKey: channels,
                AVSampleRateKey: sampleRate,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ])
            let audioIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: channels,
                AVSampleRateKey: sampleRate,
                AVEncoderBitRateKey: Int(plan.audioBitrate),
            ])
            audioIn.expectsMediaDataInRealTime = false
            if reader.canAdd(audioOut) && writer.canAdd(audioIn) {
                reader.add(audioOut)
                writer.add(audioIn)
                audioPair = (audioOut, audioIn)
            }
        }

        guard writer.startWriting() else { throw ConvertError(writer.error?.localizedDescription ?? "Couldn't start writing.") }
        guard reader.startReading() else { throw ConvertError(reader.error?.localizedDescription ?? "Couldn't read this video.") }
        writer.startSession(atSourceTime: .zero)

        let pump = Pump(reader: reader)
        pump.run(videoIn, from: videoOut, label: "video") { sample in
            let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            if t.isFinite { pump.report(min(1, max(0, t / duration)), progress) }
        }
        if let (o, i) = audioPair { pump.run(i, from: o, label: "audio") }

        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            pump.group.notify(queue: .global()) { c.resume() }
        }
        if reader.status == .failed || writer.status == .failed {
            writer.cancelWriting()
            throw ConvertError((reader.error ?? writer.error)?.localizedDescription ?? "Compression failed.")
        }
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw ConvertError(writer.error?.localizedDescription ?? "Compression failed.")
        }
        progress(1)
    }
}
