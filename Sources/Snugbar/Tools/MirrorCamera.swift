import AVFoundation

struct CameraChoice: Hashable {
    let id: String
    let name: String
}

enum CameraAccess: Equatable { case notAsked, allowed, refused }

@MainActor
protocol MirrorCamera: AnyObject {
    var access: CameraAccess { get }
    func ask() async
    /// Shows what the camera sees while it runs.
    var layer: CALayer { get }
    /// - Parameter id: nil lets macOS choose.
    /// - Returns: false without a working camera.
    func start(_ id: String?, isMirrored: Bool) async -> Bool
    func stop()
    /// Called when a camera comes, goes or fails while it runs.
    var onChange: (() -> Void)? { get set }
}

/// The picture goes from the camera to the screen. No part of the app reads or stores it.
final class LiveCamera: MirrorCamera {
    private let work = CaptureWork()
    private let preview: AVCaptureVideoPreviewLayer
    private var listeners: [any NSObjectProtocol] = []
    var onChange: (() -> Void)?

    init() {
        preview = AVCaptureVideoPreviewLayer(session: work.session)
        preview.videoGravity = .resizeAspectFill
    }

    var layer: CALayer { preview }

    var access: CameraAccess {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .refused
        }
    }

    func ask() async { _ = await AVCaptureDevice.requestAccess(for: .video) }

    static var all: [CameraChoice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video,
            position: .unspecified
        ).devices.map { CameraChoice(id: $0.uniqueID, name: $0.localizedName) }
    }

    func start(_ id: String?, isMirrored: Bool) async -> Bool {
        listen()
        guard await work.start(id) else { return false }
        if let connection = preview.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = isMirrored
        }
        return true
    }

    func stop() {
        for listener in listeners { NotificationCenter.default.removeObserver(listener) }
        listeners = []
        work.stop()
    }

    private func listen() {
        guard listeners.isEmpty else { return }
        let names: [Notification.Name] = [
            AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification,
            AVCaptureSession.runtimeErrorNotification,
        ]
        listeners = names.map {
            NotificationCenter.default.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onChange?() }
            }
        }
    }
}

/// Starting and stopping a camera takes a moment, so it happens on a queue of its own, one after the other.
/// Unchecked: the session is changed only on that queue.
private final class CaptureWork: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "mirror")

    func start(_ id: String?) async -> Bool {
        await withCheckedContinuation { done in
            queue.async { done.resume(returning: self.startNow(id)) }
        }
    }

    func stop() {
        queue.async {
            self.session.stopRunning()
            self.session.inputs.forEach(self.session.removeInput)
        }
    }

    private func startNow(_ id: String?) -> Bool {
        // A chosen camera that isn't there now makes way for the usual one.
        guard let device = id.flatMap(AVCaptureDevice.init(uniqueID:)) ?? .default(for: .video) else {
            return false
        }
        session.beginConfiguration()
        session.inputs.forEach(session.removeInput)
        let input = try? AVCaptureDeviceInput(device: device)
        if let input, session.canAddInput(input) { session.addInput(input) }
        session.commitConfiguration()
        guard !session.inputs.isEmpty else { return false }
        if !session.isRunning { session.startRunning() }
        return session.isRunning
    }
}
