// Suppress Sendable warnings for AVFoundation classes in Swift 6
@preconcurrency import AVFoundation
import UIKit
import SwiftUI
import Combine

@MainActor
class CameraManager: NSObject, ObservableObject {
    
    // MARK: - Properties
    
    // Immutable, thread-safe references to AV objects.
    // Marked nonisolated so background threads can access them.
    nonisolated public let session = AVCaptureSession()
    nonisolated private let output = AVCapturePhotoOutput()
    // Accessed strictly on `CameraManager.sessionQueue`.
    nonisolated(unsafe) private var videoDevice: AVCaptureDevice?
    
    @Published var alert: CameraError?
    @Published var capturedImages: [UIImage] = []
    @Published var isCapturing: Bool = false
    @Published var hasTorch: Bool = false
    @Published var isTorchOn: Bool = false
    @Published var zoomFactor: CGFloat = 1.0

    #if targetEnvironment(simulator)
    private static let defaultSimulatorPhotos = ["FoodPhoto1", "FoodPhoto2", "FoodPhoto3", "FoodPhoto4", "FoodPhoto5"]
    private static var simulatorPhotoIndex = 0
    var simulatorPhotos: [String] = defaultSimulatorPhotos
    #endif
    
    // Global serial queue for camera operations
    nonisolated static let sessionQueue = DispatchQueue(label: "camera.session.queue")
    
    enum CameraError: Error, LocalizedError {
        case unauthorized
        case configurationFailed
        case runtimeError(String)
        
        var errorDescription: String? {
            switch self {
            case .unauthorized: return "Camera access was denied. Please enable it in Settings."
            case .configurationFailed: return "Unable to capture media."
            case .runtimeError(let message): return "Camera error: \(message)"
            }
        }
    }
    
    override init() {
        super.init()

        // Handle Runtime Errors
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(sessionRuntimeError),
            name: AVCaptureSession.runtimeErrorNotification,
            object: nil
        )

        // Pre-configure session if already authorized so first tab visit only needs startRunning()
        #if !targetEnvironment(simulator)
        if AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
            CameraManager.sessionQueue.async {
                self.configureSession()
            }
        }
        #endif
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
        // Fire and forget stop + torch reset without capturing `self`
        let sessionToStop = session
        let deviceToReset = videoDevice
        CameraManager.sessionQueue.async {
            if let device = deviceToReset, device.hasTorch, device.torchMode != .off {
                do {
                    try device.lockForConfiguration()
                    device.torchMode = .off
                    device.unlockForConfiguration()
                } catch {}
            }
            if sessionToStop.isRunning {
                sessionToStop.stopRunning()
            }
        }
    }
    
    // MARK: - Public API
    
    func start() {
        #if targetEnvironment(simulator)
        return
        #endif
        
        // Dispatch to background queue
        CameraManager.sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.performStartup()
        }
    }
    
    func stop() {
        #if targetEnvironment(simulator)
        isTorchOn = false
        return
        #endif
        
        CameraManager.sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.applyTorchOnSessionQueue(enabled: false)
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }
    
    func takePhoto() {
        guard !isCapturing else { return }
        isCapturing = true

        #if targetEnvironment(simulator)
        simulatePhotoCapture()
        return
        #endif

        CameraManager.sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.performCapture()
        }
    }
    
    func reset() {
        capturedImages.removeAll()
        isCapturing = false
        setTorch(enabled: false)
        zoomFactor = 1.0
        setZoom(factor: 1.0)
    }

    func toggleTorch() {
        #if targetEnvironment(simulator)
        return
        #endif

        CameraManager.sessionQueue.async { [weak self] in
            guard let self = self else { return }
            let nextEnabled = (self.videoDevice?.torchMode ?? .off) != .on
            self.applyTorchOnSessionQueue(enabled: nextEnabled)
        }
    }

    func setTorch(enabled: Bool) {
        #if targetEnvironment(simulator)
        isTorchOn = false
        return
        #endif

        CameraManager.sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.applyTorchOnSessionQueue(enabled: enabled)
        }
    }

    func setZoom(factor: CGFloat) {
        #if targetEnvironment(simulator)
        zoomFactor = min(max(factor, 1.0), 5.0)
        return
        #endif

        CameraManager.sessionQueue.async { [weak self] in
            guard let self = self, let device = self.videoDevice else { return }
            let maxZoom = min(device.activeFormat.videoMaxZoomFactor, 5.0)
            let clamped = min(max(factor, 1.0), maxZoom)
            guard abs(clamped - device.videoZoomFactor) > 0.01 else { return }

            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = clamped
                device.unlockForConfiguration()
                Task { @MainActor in
                    self.zoomFactor = clamped
                }
            } catch {
                // Ignore transient configuration lock failures during gestures
            }
        }
    }
    
    // MARK: - Private Non-Isolated Helpers
    
    // These methods run on the background queue (sessionQueue).
    // They are 'nonisolated' so they don't block the Main Actor.

    nonisolated private func applyTorchOnSessionQueue(enabled: Bool) {
        guard let device = self.videoDevice, device.hasTorch else {
            Task { @MainActor in self.isTorchOn = false }
            return
        }
        if enabled && !device.isTorchAvailable {
            Task { @MainActor in self.isTorchOn = false }
            return
        }
        let targetMode: AVCaptureDevice.TorchMode = enabled ? .on : .off
        if device.torchMode == targetMode {
            Task { @MainActor in self.isTorchOn = enabled }
            return
        }
        do {
            try device.lockForConfiguration()
            device.torchMode = targetMode
            device.unlockForConfiguration()
            let actualOn = device.torchMode == .on
            Task { @MainActor in self.isTorchOn = actualOn }
        } catch {
            Task { @MainActor in self.isTorchOn = device.torchMode == .on }
        }
    }
    
    nonisolated private func performStartup() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // Audio session configuration failed — camera still usable
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            self.configureSession()
            if !self.session.isRunning { self.session.startRunning() }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if granted {
                    CameraManager.sessionQueue.async {
                        self.configureSession()
                        if !self.session.isRunning { self.session.startRunning() }
                    }
                }
            }
        case .denied, .restricted:
            Task { @MainActor in self.alert = .unauthorized }
        @unknown default:
            break
        }
    }

    /// Configures inputs/outputs on the session. Safe to call multiple times — skips if already configured.
    nonisolated private func configureSession() {
        // Already configured — nothing to do
        if !session.inputs.isEmpty { return }

        session.beginConfiguration()
        session.sessionPreset = .photo

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            Task { @MainActor in self.alert = .configurationFailed }
            session.commitConfiguration()
            return
        }

        do {
            let input = try AVCaptureDeviceInput(device: device)
            if session.canAddInput(input) {
                session.addInput(input)
            } else {
                Task { @MainActor in self.alert = .configurationFailed }
                session.commitConfiguration()
                return
            }
        } catch {
            Task { @MainActor in self.alert = .configurationFailed }
            session.commitConfiguration()
            return
        }

        if session.canAddOutput(output) {
            session.addOutput(output)
        } else {
            Task { @MainActor in self.alert = .configurationFailed }
            session.commitConfiguration()
            return
        }

        self.videoDevice = device
        let deviceHasTorch = device.hasTorch
        session.commitConfiguration()
        Task { @MainActor in
            self.hasTorch = deviceHasTorch
        }
    }
    
    nonisolated private func performCapture() {
        let settings = AVCapturePhotoSettings()
        if let connection = self.output.connection(with: .video), connection.isActive {
            // Set capture rotation based on current device orientation so photos are upright
            let angle: CGFloat = switch UIDevice.current.orientation {
            case .portrait: 90
            case .landscapeLeft: 0
            case .landscapeRight: 180
            case .portraitUpsideDown: 270
            default: 90
            }
            connection.videoRotationAngle = angle
            self.output.capturePhoto(with: settings, delegate: self)
        }
    }
    
    #if targetEnvironment(simulator)
    private func simulatePhotoCapture() {
        let photos = simulatorPhotos
        let index = CameraManager.simulatorPhotoIndex % photos.count
        CameraManager.simulatorPhotoIndex += 1
        if let image = UIImage(named: photos[index]) {
            self.capturedImages.append(image)
        }
        self.isCapturing = false
    }
    #endif

    // MARK: - Error Handling
    
    @objc private func sessionRuntimeError(notification: Notification) {
        guard let error = notification.userInfo?[AVCaptureSessionErrorKey] as? AVError else { return }
        
        if error.code == .mediaServicesWereReset {
            CameraManager.sessionQueue.async { [weak self] in
                guard let self = self else { return }
                if !self.session.isRunning {
                    self.session.startRunning()
                }
            }
        } else {
            self.alert = .runtimeError(error.localizedDescription)
        }
    }
}

// MARK: - Delegate
extension CameraManager: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        // Extinguish continuous torch as soon as capture completes and photo review opens.
        CameraManager.sessionQueue.async { [weak self] in
            self?.applyTorchOnSessionQueue(enabled: false)
        }

        if let error = error {
            Task { @MainActor in
                self.isCapturing = false
                self.alert = .runtimeError(error.localizedDescription)
            }
            return
        }

        if let data = photo.fileDataRepresentation(), let image = UIImage(data: data) {
            Task { @MainActor in
                self.capturedImages.append(image)
                self.isCapturing = false
            }
        } else {
            Task { @MainActor in
                self.isCapturing = false
            }
        }
    }
}
