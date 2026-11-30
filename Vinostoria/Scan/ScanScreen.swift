import AVFoundation
import CoreTransferable
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ScanScreen: View {
    let ownerID: UUID
    @Binding var mode: ScanMode
    let onPhoto: (ScanPhoto) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var camera = ScanCamera()
    @State private var availability: ScanCamera.Availability = .preparing
    @State private var retry = 0
    @State private var showsLibrary = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var acquisition: Acquisition?
    @State private var didHandOffPhoto = false
    @State private var showsPhotoError = false

    private struct CameraTask: Equatable {
        let active: Bool
        let retry: Int
    }

    private struct Acquisition {
        enum Source {
            case camera
            case library(PhotosPickerItem)
        }

        let id = UUID()
        let source: Source
        let mode: ScanMode

        var usesLibrary: Bool {
            if case .library = source { return true }
            return false
        }
    }

    private var usesTestCapture: Bool {
        #if DEBUG && targetEnvironment(simulator)
        CandidateScanUITestFixture.isEnabled
        #else
        false
        #endif
    }

    private var cameraTask: CameraTask {
        let active = !usesTestCapture && scenePhase == .active && !showsLibrary
            && !didHandOffPhoto && acquisition?.usesLibrary != true
        return CameraTask(active: active, retry: retry)
    }

    private var guide: LocalizedStringKey {
        switch mode {
        case .bottle: "ボトル全体を枠に合わせてください"
        case .label: "ラベルを枠に合わせてください"
        }
    }

    var body: some View {
        VStack(spacing: 20) {
            header
            viewfinder
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            modePicker
            captureControls
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background {
            ZStack {
                Brand.burgundy
                if availability == .running && cameraTask.active {
                    ScanCameraPreview(camera: camera)
                        .accessibilityHidden(true)
                }
            }
            .ignoresSafeArea()
        }
        .foregroundStyle(Brand.ivory)
        .preferredColorScheme(.dark)
        .photosPicker(isPresented: $showsLibrary, selection: $selectedPhoto, matching: .images, preferredItemEncoding: .current)
        .onChange(of: selectedPhoto) { _, photo in
            guard let photo else { return }
            acquisition = Acquisition(source: .library(photo), mode: mode)
            selectedPhoto = nil
        }
        .task(id: cameraTask) {
            if usesTestCapture {
                availability = .running
                return
            }
            guard cameraTask.active else {
                camera.stop()
                return
            }
            availability = .preparing
            let status = await camera.start()
            if !Task.isCancelled {
                availability = status
            }
        }
        .task(id: acquisition?.id) {
            if let acquisition {
                await acquirePhoto(acquisition)
            }
        }
        .onDisappear { camera.stop() }
        .onReceive(camera.notifications(for: AVCaptureSession.wasInterruptedNotification)) { _ in
            if cameraTask.active { availability = .interrupted }
        }
        .onReceive(camera.notifications(for: AVCaptureSession.interruptionEndedNotification)) { _ in
            if cameraTask.active { retry += 1 }
        }
        .onReceive(camera.notifications(for: AVCaptureSession.runtimeErrorNotification)) { _ in
            if cameraTask.active { availability = .failed }
        }
        .alert("写真を読み込めませんでした", isPresented: $showsPhotoError) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text("もう一度撮影するか、ライブラリから写真を選んでください。")
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(guide)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .glassEffect(.regular.tint(Brand.burgundy.opacity(0.34)), in: .capsule)
                .accessibilityIdentifier("screen.scan")
            ScanCloseButton {
                camera.stop()
                dismiss()
            }
        }
    }

    @ViewBuilder private var viewfinder: some View {
        if acquisition != nil {
            ProgressView("写真を読み込んでいます")
        } else {
            switch availability {
            case .preparing:
                ProgressView("カメラを準備しています")
            case .running:
                brackets
            case .denied:
                VStack(spacing: 12) {
                    Text("撮影するには、設定でカメラを許可してください。")
                    Button("設定を開く") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(.glass)
                }
                .multilineTextAlignment(.center)
            case .unavailable:
                Text("ライブラリからボトルの写真を選んでください。")
                    .multilineTextAlignment(.center)
            case .interrupted, .failed:
                VStack(spacing: 12) {
                    Text(availability == .interrupted ? "カメラを一時停止しています。" : "カメラを起動できませんでした。")
                    Button("もう一度試す") { retry += 1 }
                        .buttonStyle(.glass)
                }
                .multilineTextAlignment(.center)
            }
        }
    }

    private var brackets: some View {
        GeometryReader { geometry in
            let target = mode == .bottle ? CGSize(width: 164, height: 361) : CGSize(width: 240, height: 205)
            let scale = min(1, geometry.size.width / target.width, geometry.size.height / target.height)

            ScanBrackets()
                .stroke(Brand.gold, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .frame(width: target.width * scale, height: target.height * scale)
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .accessibilityHidden(true)
    }

    private var modePicker: some View {
        Picker("撮影モード", selection: $mode) {
            Text("ボトル").tag(ScanMode.bottle)
            Text("ラベル").tag(ScanMode.label)
        }
        .pickerStyle(.segmented)
        .padding(4)
        .frame(maxWidth: 220)
        .glassEffect(.regular.tint(Brand.burgundy.opacity(0.34)), in: .capsule)
        .disabled(acquisition != nil)
        .accessibilityIdentifier("scan.mode")
    }

    private var captureControls: some View {
        let canCapture = acquisition == nil && (usesTestCapture || (availability == .running && cameraTask.active))

        return ZStack(alignment: .leading) {
            Button {
                camera.stop()
                showsLibrary = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.body)
                    Text("ライブラリ")
                        .font(.caption)
                }
                .padding(.horizontal, 10)
                .frame(minWidth: 84, minHeight: 56)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
            }
            .buttonStyle(.plain)
            .disabled(acquisition != nil)
            .accessibilityIdentifier("scan.library")
            .zIndex(1)

            Button {
                acquisition = Acquisition(source: .camera, mode: mode)
            } label: {
                Circle()
                    .fill(Brand.ivory)
                    .overlay { Circle().strokeBorder(Brand.gold, lineWidth: 1.5) }
                    .frame(width: 58, height: 58)
                    .frame(width: 76, height: 76)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .buttonStyle(.plain)
            .disabled(!canCapture)
            .opacity(canCapture ? 1 : 0.45)
            .accessibilityLabel("撮影")
            .accessibilityIdentifier("scan.shutter")
            .frame(maxWidth: .infinity)
        }
    }

    @MainActor
    private func acquirePhoto(_ request: Acquisition) async {
        defer {
            if acquisition?.id == request.id && !didHandOffPhoto { acquisition = nil }
        }

        do {
            let photo: ScanPhoto
            switch request.source {
            case .camera:
                let data = try await captureData()
                photo = try await ScanPhoto.prepare(data, ownerID: ownerID, mode: request.mode)
            case .library(let item):
                guard let imported = try await item.loadTransferable(type: ImportedScanPhoto.self) else {
                    if !Task.isCancelled, acquisition?.id == request.id { showsPhotoError = true }
                    return
                }
                photo = try await imported.prepare(ownerID: ownerID, mode: request.mode)
            }

            guard !Task.isCancelled, acquisition?.id == request.id else { return }
            didHandOffPhoto = true
            camera.stop()
            onPhoto(photo)
        } catch {
            if !Task.isCancelled, acquisition?.id == request.id { showsPhotoError = true }
        }
    }

    @MainActor
    private func captureData() async throws -> Data {
        #if DEBUG && targetEnvironment(simulator)
        if usesTestCapture {
            return CandidateScanUITestFixture.photoData()
        }
        #endif
        return try await camera.capture()
    }
}

private final class ImportedScanPhoto: Transferable, Sendable {
    private let url: URL

    private init(url: URL) {
        self.url = url
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            let fileManager = FileManager.default
            let url = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let imported = ImportedScanPhoto(url: url)
            try fileManager.copyItem(at: received.file, to: url)
            return imported
        }
    }

    func prepare(ownerID: UUID, mode: ScanMode) async throws -> ScanPhoto {
        defer { withExtendedLifetime(self) {} }
        return try await ScanPhoto.prepare(file: url, ownerID: ownerID, mode: mode)
    }
}

struct ScanPhotoReview: View {
    let photo: ScanPhoto
    let identify: () -> Void
    let retake: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Spacer()
                ScanCloseButton { dismiss() }
            }
            GeometryReader { geometry in
                ScannedBottleImage(photo: photo)
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
            Button(action: identify) {
                Text("この写真で特定する")
                    .foregroundStyle(Brand.burgundy)
            }
            .buttonStyle(.glassProminent)
            .tint(Brand.gold)
            .accessibilityIdentifier("scan.identify")
            Button("撮り直す", systemImage: "arrow.counterclockwise", action: retake)
                .buttonStyle(.glass)
                .accessibilityIdentifier("scan.retake")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(Brand.burgundy.ignoresSafeArea())
        .foregroundStyle(Brand.ivory)
        .preferredColorScheme(.dark)
    }
}

struct ScannedBottleImage: View {
    let photo: ScanPhoto

    @State private var preview: (id: UUID, image: UIImage)?

    var body: some View {
        ZStack {
            if let preview, preview.id == photo.id {
                Image(uiImage: preview.image)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("ボトルの写真")
                    .accessibilityIdentifier("scan.preview")
            }
        }
        .task(id: photo.id) {
            guard preview?.id != photo.id, let image = UIImage(data: photo.jpegData) else { return }
            let prepared = await image.byPreparingForDisplay() ?? image
            guard !Task.isCancelled else { return }
            preview = (photo.id, prepared)
        }
    }
}

struct ScanCloseButton: View {
    var identifier = "scan.close"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("閉じる")
        .accessibilityIdentifier(identifier)
    }
}

private struct ScanBrackets: Shape {
    func path(in rect: CGRect) -> Path {
        let length = min(18, rect.width / 4, rect.height / 4)
        let corners = [
            (rect.minX, rect.minY, 1.0, 1.0),
            (rect.maxX, rect.minY, -1.0, 1.0),
            (rect.minX, rect.maxY, 1.0, -1.0),
            (rect.maxX, rect.maxY, -1.0, -1.0)
        ]
        return Path { path in
            for (x, y, horizontal, vertical) in corners {
                path.move(to: CGPoint(x: x + length * horizontal, y: y))
                path.addLine(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x, y: y + length * vertical))
            }
        }
    }
}
