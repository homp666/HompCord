import AVFoundation
import ReplayKit
import CoreImage
import UIKit

// ReplayKit supplies camera-independent, in-app video. Do not forward the app
// audio (other participants) or the microphone through a second transport.
private final class FramePump: @unchecked Sendable {
    private let lock = NSLock()
    private var active = true
    private var last: CFTimeInterval = 0
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var output: CVPixelBuffer?
    private var first = true

    func close() {
        lock.lock()
        active = false
        lock.unlock()
    }

    func push(_ sample: CMSampleBuffer, ready: (Int, Int) -> Void) {
        guard lock.try() else { return }
        defer { lock.unlock() }
        let now = CACurrentMediaTime()
        guard active, now - last >= 0.064,
              let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
        last = now
        let orientation = (CMGetAttachment(sample, key: RPVideoSampleOrientationKey as CFString,
                                          attachmentModeOut: nil) as? NSNumber)?.int32Value ?? 1
        let image = CIImage(cvPixelBuffer: buffer).oriented(forExifOrientation: orientation)
        let bounds = image.extent
        let ratio = min(1, 720 / bounds.height, 1280 / bounds.width)
        let width = Int(bounds.width * ratio) & ~1
        let height = Int(bounds.height * ratio) & ~1
        guard width >= 16, height >= 16 else { return }
        if output.map({ CVPixelBufferGetWidth($0) != width || CVPixelBufferGetHeight($0) != height }) ?? true {
            let attrs = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]] as CFDictionary
            guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attrs, &output) == kCVReturnSuccess else { return }
        }
        guard let output else { return }
        let aligned = image.transformed(by: .init(translationX: -bounds.minX, y: -bounds.minY))
        context.render(aligned.transformed(by: .init(scaleX: ratio, y: ratio)), to: output)
        guard CVPixelBufferLockBaseAddress(output, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(output, .readOnly) }
        guard let pixels = CVPixelBufferGetBaseAddress(output) else { return }
        if first { first = false; ready(width, height) }
        homp_replay_frame(pixels.assumingMemoryBound(to: UInt8.self), UInt32(width), UInt32(height),
                          CVPixelBufferGetBytesPerRow(output), CVPixelBufferGetDataSize(output))
    }
}

@MainActor
final class AppCapture: NSObject, RPScreenRecorderDelegate {
    private var pump: FramePump?
    private var failure: (() -> Void)?
    private var awaitingFrame = false
    private var stopping = false
    private var starting = false

    func start(ready: @escaping (Int, Int) -> Void, failure: @escaping () -> Void) {
        let recorder = RPScreenRecorder.shared()
        guard !starting, !stopping, pump == nil, recorder.isAvailable, !recorder.isRecording else { failure(); return }
        recorder.isMicrophoneEnabled = false
        recorder.isCameraEnabled = false
        recorder.delegate = self
        let owner = FramePump()
        self.pump = owner
        self.failure = failure
        awaitingFrame = true
        starting = true
        recorder.startCapture(handler: { [weak self] sample, kind, error in
            if error != nil {
                DispatchQueue.main.async { [weak self] in
                    if self?.pump === owner { self?.failure?() }
                }
            } else if kind == .video {
                owner.push(sample) { width, height in
                    DispatchQueue.main.async { [weak self] in
                        if self?.pump === owner {
                            self?.awaitingFrame = false
                            ready(width, height)
                        }
                    }
                }
            }
        }, completionHandler: { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.starting = false
                if self.pump !== owner {
                    if error == nil { self.stopRecorder() }
                } else if error != nil {
                    self.failure?()
                }
            }
        })
        DispatchQueue.main.asyncAfter(deadline: .now() + 40) { [weak self] in
            if self?.pump === owner && self?.awaitingFrame == true { self?.failure?() }
        }
    }

    func stop() {
        guard let pump else { return }
        pump.close()
        self.pump = nil
        failure = nil
        if !starting { stopRecorder() }
    }

    private func stopRecorder() {
        let recorder = RPScreenRecorder.shared()
        guard recorder.isRecording, !stopping else { return }
        stopping = true
        recorder.stopCapture { [weak self] _ in
            DispatchQueue.main.async { self?.stopping = false }
        }
    }

    nonisolated func screenRecorder(_ screenRecorder: RPScreenRecorder,
                                    didStopRecordingWith previewViewController: RPPreviewViewController?,
                                    error: Error?) {
        Task { @MainActor in self.failure?() }
    }
}
