import SwiftUI
import AVFoundation
import UIKit

struct CameraView: View {
    @ObservedObject var model: CameraManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var appColorScheme: ColorScheme = .light
    var onImagesCaptured: ([UIImage], MealType) -> Void

    @State private var photoToReview: UIImage?
    @State private var selectedMealType: MealType = MealType.from(date: Date())
    @State private var cameraAuthStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var showEstimateDisclaimer = false
    @State private var baseZoomFactor: CGFloat = 1.0
    @ObservedObject private var store = SettingsStore.shared
    @ScaledMetric(relativeTo: .largeTitle) private var glyph64: CGFloat = 64

    private var isCameraDenied: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        if case .unauthorized = model.alert { return true }
        return cameraAuthStatus == .denied || cameraAuthStatus == .restricted
        #endif
    }

    var body: some View {
        ZStack {
            if isCameraDenied {
                cameraDeniedView
            } else if let image = photoToReview {
                // Photo review
                Color.black.ignoresSafeArea()

                GeometryReader { geometry in
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                }
                .ignoresSafeArea()

                VStack {
                    Spacer()

                    MealTypePicker(selection: $selectedMealType)
                        .padding(.bottom, 16)

                    HStack(spacing: 40) {
                        // Retake
                        Button(action: {
                            withAnimation {
                                photoToReview = nil
                                selectedMealType = MealType.from(date: Date())
                                baseZoomFactor = 1.0
                                model.reset()
                            }
                        }) {
                            Label("Retake", systemImage: "arrow.counterclockwise")
                                .font(.body)
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 14)
                                .background(Capsule().fill(Color.white.opacity(0.25)))
                        }
                        .accessibilityIdentifier(AccessibilityID.Camera.retakeButton)

                        // Use Photo
                        Button(action: {
                            onImagesCaptured(model.capturedImages, selectedMealType)
                        }) {
                            Label("Use", systemImage: "checkmark")
                                .font(.body)
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 14)
                                .background(Capsule().fill(Color.cwAccent))
                                .shadow(radius: 4)
                        }
                        .accessibilityIdentifier(AccessibilityID.Camera.usePhotoButton)
                    }
                    .padding(.bottom, 50)
                }
            } else {
                // Camera preview with pinch-to-zoom
                CameraPreview(session: model.session)
                    .ignoresSafeArea()
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in
                                model.setZoom(factor: baseZoomFactor * value.magnification)
                            }
                            .onEnded { _ in
                                baseZoomFactor = model.zoomFactor
                            }
                    )

                VStack {
                    LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 100)
                        .ignoresSafeArea()
                    Spacer()
                    LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 160)
                        .ignoresSafeArea()
                }
                .allowsHitTesting(false)

                VStack {
                    Spacer()

                    if model.zoomFactor > 1.05 {
                        Button {
                            withAnimation(.snappy) {
                                baseZoomFactor = 1.0
                                model.setZoom(factor: 1.0)
                            }
                        } label: {
                            Text(String(format: "%.1f×", model.zoomFactor))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(Color.black.opacity(0.55)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Zoom \(String(format: "%.1f", model.zoomFactor))x, tap to reset")
                        .padding(.bottom, 12)
                    }

                    Button(action: {
                        let generator = UIImpactFeedbackGenerator(style: .heavy)
                        generator.impactOccurred()
                        model.takePhoto()
                    }) {
                        ZStack {
                            Circle()
                                .stroke(Color.white, lineWidth: 4)
                                .frame(width: 80, height: 80)

                            Circle()
                                .fill(Color.cwPrimary)
                                .frame(width: 68, height: 68)
                        }
                    }
                    .disabled(model.isCapturing)
                    .opacity(model.isCapturing ? 0.5 : 1.0)
                    .accessibilityLabel("Capture photo")
                    .accessibilityIdentifier(AccessibilityID.Camera.captureButton)
                    .padding(.bottom, 40)
                }
            }
        }
        .onAppear {
            baseZoomFactor = 1.0
            model.start()
        }
        .onDisappear { model.stop() }
        .onChange(of: model.capturedImages.count) {
            if let image = model.capturedImages.first {
                selectedMealType = MealType.from(date: Date())
                withAnimation { photoToReview = image }
                if !store.hasSeenEstimateDisclaimer {
                    showEstimateDisclaimer = true
                }
            } else {
                withAnimation { photoToReview = nil }
            }
        }
        .sheet(isPresented: $showEstimateDisclaimer) {
            CalorieDisclaimerSheet { dontShowAgain in
                if dontShowAgain {
                    store.dismissEstimateDisclaimer()
                }
                showEstimateDisclaimer = false
            }
            .preferredColorScheme(appColorScheme)
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                cameraAuthStatus = AVCaptureDevice.authorizationStatus(for: .video)
            } else {
                model.setTorch(enabled: false)
            }
        }
        .alert(isPresented: Binding<Bool>(
            get: {
                guard let alert = model.alert else { return false }
                if case .unauthorized = alert { return false }
                return true
            },
            set: { _ in model.alert = nil }
        )) {
            Alert(title: Text("Camera Error"), message: Text(model.alert?.localizedDescription ?? "Unknown error"), dismissButton: .default(Text("OK")))
        }
    }

    private var cameraDeniedView: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "camera.fill")
                .font(.system(size: glyph64))
                .foregroundStyle(Color.cwPrimary.opacity(0.6))

            Text("Camera Access Required")
                .font(.title2)
                .fontWeight(.bold)
                .foregroundStyle(Color.cwTextPrimary)

            Text("To scan your meals, please allow camera access in Settings.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.cwTextSecondary)
                .padding(.horizontal, 40)

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("Open Settings", systemImage: "gear")
            }
            .buttonStyle(CWPrimaryButtonStyle())
            .padding(.horizontal, 40)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.cwBackground.ignoresSafeArea())
    }
}

// UIKit wrapper for AVCaptureVideoPreviewLayer
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> VideoPreviewView {
        let view = VideoPreviewView()
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: VideoPreviewView, context: Context) {
        if uiView.videoPreviewLayer.session != session {
            uiView.videoPreviewLayer.session = session
        }
    }

    class VideoPreviewView: UIView {
        override class var layerClass: AnyClass {
            AVCaptureVideoPreviewLayer.self
        }

        var videoPreviewLayer: AVCaptureVideoPreviewLayer {
            return layer as! AVCaptureVideoPreviewLayer
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            videoPreviewLayer.frame = bounds
            if let connection = videoPreviewLayer.connection {
                let angle: CGFloat = switch UIDevice.current.orientation {
                case .portrait: 90
                case .landscapeLeft: 0
                case .landscapeRight: 180
                case .portraitUpsideDown: 270
                default: 90
                }
                connection.videoRotationAngle = angle
            }
        }
    }
}

struct MealTypePicker: View {
    @Binding var selection: MealType

    var body: some View {
        HStack(spacing: 8) {
            ForEach(MealType.allCases, id: \.self) { type in
                Button {
                    selection = type
                } label: {
                    Text(type.rawValue)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Capsule().fill(selection == type ? Color.cwAccent : Color.white.opacity(0.25))
                        )
                }
                .accessibilityAddTraits(selection == type ? [.isSelected] : [])
            }
        }
        .accessibilityIdentifier(AccessibilityID.MealTypePicker.picker)
    }
}
