import SwiftUI
import AVFoundation
import Muse360Core

struct QRScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onScanned: (PairingPayload) -> Void
    @State private var pastedUri = ""
    @State private var scanError: String?

    var body: some View {
        NavigationStack {
            ZStack {
                MuseTheme.bgBase.ignoresSafeArea()
                VStack(spacing: 16) {
                    #if !targetEnvironment(simulator)
                    QRCameraPreview { raw in
                        if let payload = PairingURIParser.parse(raw) {
                            onScanned(payload)
                            dismiss()
                        } else {
                            scanError = "QR code is not a valid Muse 360 pairing URI."
                        }
                    }
                    .frame(height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(MuseTheme.moviesCyan, lineWidth: 2))
                    #else
                    VStack(spacing: 10) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 56))
                            .foregroundStyle(MuseTheme.moviesCyan)
                        Text("Camera scanner activates on physical iOS devices.")
                            .font(.footnote)
                            .foregroundStyle(MuseTheme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 180)
                    .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 18))
                    #endif

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Or paste pairing URI")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(MuseTheme.textSecondary)
                        TextField("muse360://pair?server=https://...&code=...", text: $pastedUri)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(12)
                            .background(MuseTheme.elevated, in: RoundedRectangle(cornerRadius: 12))
                        Button("Use Pairing URI") {
                            if let payload = PairingURIParser.parse(pastedUri) {
                                onScanned(payload)
                                dismiss()
                            } else {
                                scanError = "Enter a valid muse360://pair?server=...&code=... link."
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(MuseTheme.moviesCyan)
                        .disabled(pastedUri.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    if let scanError {
                        Text(scanError)
                            .font(.caption)
                            .foregroundStyle(MuseTheme.danger)
                    }

                    Spacer()
                }
                .padding(16)
            }
            .navigationTitle("Scan Server QR")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}

#if !targetEnvironment(simulator)
private struct QRCameraPreview: UIViewRepresentable {
    let onCode: @Sendable (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        let session = AVCaptureSession()
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else { return view }

        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return view }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(context.coordinator, queue: .main)
        output.metadataObjectTypes = [.qr]

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = UIScreen.main.bounds
        view.layer.addSublayer(layer)
        context.coordinator.session = session
        context.coordinator.previewLayer = layer
        DispatchQueue.global(qos: .userInitiated).async {
            session.startRunning()
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.previewLayer?.frame = uiView.bounds
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.session?.stopRunning()
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
        let onCode: @Sendable (String) -> Void
        var session: AVCaptureSession?
        var previewLayer: AVCaptureVideoPreviewLayer?
        private var didEmit = false

        init(onCode: @escaping @Sendable (String) -> Void) {
            self.onCode = onCode
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !didEmit,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let value = obj.stringValue
            else { return }
            didEmit = true
            session?.stopRunning()
            onCode(value)
        }
    }
}
#endif
