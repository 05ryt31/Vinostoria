@preconcurrency import AVFoundation
import Combine
import SwiftUI
import UIKit

final class ScanCamera: @unchecked Sendable {
    enum Availability: Equatable, Sendable {
        case preparing
        case running
        case denied
        case unavailable
        case interrupted
        case failed
    }

    private enum CaptureError: Error {
        case unavailable
        case noImage
    }

    fileprivate let session = AVCaptureSession()
    fileprivate let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)

    private let queue = DispatchQueue(label: "app.vinostoria.scan-camera", qos: .userInitiated)
    private let output = AVCapturePhotoOutput()
    private var isConfigured = false
    private var pendingCapture: PhotoCapture?

    @MainActor private lazy var captureRotation = device.map {
        AVCaptureDevice.RotationCoordinator(device: $0, previewLayer: nil)
    }

    @MainActor init() {}

    func notifications(for name: Notification.Name) -> some Publisher<Notification, Never> {
        NotificationCenter.default.publisher(for: name, object: session)
            .receive(on: DispatchQueue.main)
    }

    @MainActor
    func start() async -> Availability {
        guard device != nil else { return .unavailable }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { return .denied }
        case .denied:
            return .denied
        case .restricted:
            return .unavailable
        @unknown default:
            return .unavailable
        }

        guard !Task.isCancelled else { return .preparing }
        return await withCheckedContinuation { continuation in
            queue.async {
                guard self.configure() else {
                    continuation.resume(returning: .failed)
                    return
                }
                if !self.session.isRunning {
                    self.session.startRunning()
                }
                if self.session.isInterrupted {
                    continuation.resume(returning: .interrupted)
                } else {
                    continuation.resume(returning: self.session.isRunning ? .running : .failed)
                }
            }
        }
    }

    @MainActor
    func stop() {
        queue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    @MainActor
    func capture() async throws -> Data {
        let rotation = captureRotation?.videoRotationAngleForHorizonLevelCapture
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard self.session.isRunning, !self.session.isInterrupted, self.pendingCapture == nil,
                      let connection = self.output.connection(with: .video) else {
                    continuation.resume(throwing: CaptureError.unavailable)
                    return
                }
                if let rotation, connection.isVideoRotationAngleSupported(rotation) {
                    connection.videoRotationAngle = rotation
                }

                let delegate = PhotoCapture { [self] result in
                    queue.async {
                        self.pendingCapture = nil
                        continuation.resume(with: result)
                    }
                }
                self.pendingCapture = delegate
                self.output.capturePhoto(with: AVCapturePhotoSettings(), delegate: delegate)
            }
        }
    }

    private func configure() -> Bool {
        if isConfigured { return true }
        guard let device, let input = try? AVCaptureDeviceInput(device: device) else { return false }

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        guard session.canAddOutput(output) else {
            session.removeInput(input)
            return false
        }
        session.addOutput(output)
        isConfigured = true
        return true
    }

    private final class PhotoCapture: NSObject, AVCapturePhotoCaptureDelegate {
        private var image: Result<Data, Error>?
        private let completion: @Sendable (Result<Data, Error>) -> Void

        init(completion: @escaping @Sendable (Result<Data, Error>) -> Void) {
            self.completion = completion
        }

        func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
            image = Result {
                if let error { throw error }
                guard let data = photo.fileDataRepresentation() else { throw CaptureError.noImage }
                return data
            }
        }

        func photoOutput(
            _ output: AVCapturePhotoOutput,
            didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
            error: Error?
        ) {
            if let error {
                completion(.failure(error))
            } else {
                completion(image ?? .failure(CaptureError.noImage))
            }
        }
    }
}

struct ScanCameraPreview: UIViewRepresentable {
    let camera: ScanCamera

    func makeUIView(context: Context) -> Surface {
        Surface(camera: camera)
    }

    func updateUIView(_ uiView: Surface, context: Context) {}

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        private var previewLayer: AVCaptureVideoPreviewLayer {
            layer as! AVCaptureVideoPreviewLayer
        }
        private var rotation: AVCaptureDevice.RotationCoordinator?
        private var rotationObservation: NSKeyValueObservation?

        init(camera: ScanCamera) {
            super.init(frame: .zero)
            previewLayer.videoGravity = .resizeAspectFill
            previewLayer.session = camera.session
            if let device = camera.device {
                let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
                self.rotation = rotation
                rotationObservation = rotation.observe(\.videoRotationAngleForHorizonLevelPreview) { [weak self] _, _ in
                    Task { @MainActor in self?.updateRotation() }
                }
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("Use init(camera:)")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            updateRotation()
        }

        private func updateRotation() {
            guard let angle = rotation?.videoRotationAngleForHorizonLevelPreview,
                  let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
    }
}
