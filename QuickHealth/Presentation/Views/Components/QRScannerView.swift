import SwiftUI
import AVFoundation
import AudioToolbox
import Vision

struct QRScannerView: UIViewControllerRepresentable {
    let onCodeScanned: (String) -> Void
    let onClose: () -> Void

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let controller = QRScannerViewController()
        controller.onCodeScanned = onCodeScanned
        controller.onClose = onClose
        return controller
    }

    func updateUIViewController(_ uiViewController: QRScannerViewController, context: Context) {}
}

final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    var onCodeScanned: ((String) -> Void)?
    var onClose: (() -> Void)?

    private let preferredBarcodeTypes: [AVMetadataObject.ObjectType] = [
        .code128,
        .ean13,
        .ean8,
        .upce,
        .code39,
        .code39Mod43,
        .code93,
        .itf14,
        .interleaved2of5,
        .dataMatrix,
        .aztec,
        .pdf417
    ]

    private let captureSession = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "quickhealth.barcodescanner.session")
    private let metadataQueue = DispatchQueue(label: "quickhealth.barcodescanner.metadata")
    private let visionQueue = DispatchQueue(label: "quickhealth.barcodescanner.vision")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var metadataOutput: AVCaptureMetadataOutput?
    private var enabledCodeTypes = Set<AVMetadataObject.ObjectType>()
    private var isSessionConfigured = false
    private var hasScanned = false
    private var hasSetupOverlay = false
    private var lastVisionProcessingTime: CFAbsoluteTime = 0
    private var isVisionProcessingFrame = false
    private var visionFallbackStartsAt: CFAbsoluteTime = 0

    private let permissionLabel: UILabel = {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.textColor = .white
        label.textAlignment = .center
        label.numberOfLines = 0
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.text = "Apunta la camara al codigo de barras"
        return label
    }()

    private let closeButton: UIButton = {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setTitle("Cerrar", for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        button.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        button.contentEdgeInsets = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        button.layer.cornerRadius = 10
        return button
    }()

    private let scanFrameView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.isUserInteractionEnabled = false
        view.layer.cornerRadius = 16
        view.layer.borderWidth = 2
        view.layer.borderColor = UIColor.systemGreen.cgColor
        view.backgroundColor = .clear
        return view
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupOverlayIfNeeded()
        configureCameraAccessAndSession()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
        previewLayer?.connection?.videoOrientation = .portrait
        updateRectOfInterest()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasScanned = false
        lastVisionProcessingTime = 0
        visionFallbackStartsAt = CFAbsoluteTimeGetCurrent() + 0.75
        startSessionIfNeeded()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stopSessionIfNeeded()
    }

    private func setupOverlayIfNeeded() {
        guard !hasSetupOverlay else { return }
        hasSetupOverlay = true

        view.addSubview(scanFrameView)
        view.addSubview(permissionLabel)
        view.addSubview(closeButton)

        closeButton.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)

        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            closeButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),

            scanFrameView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            scanFrameView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            scanFrameView.widthAnchor.constraint(equalToConstant: 320),
            scanFrameView.heightAnchor.constraint(equalToConstant: 170),

            permissionLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            permissionLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            permissionLabel.topAnchor.constraint(equalTo: scanFrameView.bottomAnchor, constant: 16)
        ])
    }

    private func configureCameraAccessAndSession() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSessionIfNeeded()
            startSessionIfNeeded()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self = self else { return }
                if granted {
                    self.configureSessionIfNeeded()
                    self.startSessionIfNeeded()
                } else {
                    DispatchQueue.main.async {
                        self.showPermissionMessage(
                            "Permite acceso a la camara en Configuracion para escanear el codigo de barras."
                        )
                    }
                }
            }
        case .restricted, .denied:
            showPermissionMessage("Permite acceso a la camara en Configuracion para escanear el codigo de barras.")
        @unknown default:
            showPermissionMessage("No se pudo iniciar la camara.")
        }
    }

    private func configureSessionIfNeeded() {
        guard !isSessionConfigured else { return }

        sessionQueue.async { [weak self] in
            guard let self = self, !self.isSessionConfigured else { return }

            self.captureSession.beginConfiguration()
            self.captureSession.sessionPreset = .high

            defer {
                self.captureSession.commitConfiguration()
            }

            guard
                let videoDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                    ?? AVCaptureDevice.default(for: .video)
            else {
                DispatchQueue.main.async {
                    self.showPermissionMessage("No se encontro una camara disponible.")
                }
                return
            }

            do {
                let videoInput = try AVCaptureDeviceInput(device: videoDevice)
                guard self.captureSession.canAddInput(videoInput) else {
                    DispatchQueue.main.async {
                        self.showPermissionMessage("No se pudo configurar la camara.")
                    }
                    return
                }
                self.captureSession.addInput(videoInput)

                try? videoDevice.lockForConfiguration()
                if videoDevice.isFocusModeSupported(.continuousAutoFocus) {
                    videoDevice.focusMode = .continuousAutoFocus
                }
                if videoDevice.isExposureModeSupported(.continuousAutoExposure) {
                    videoDevice.exposureMode = .continuousAutoExposure
                }
                videoDevice.unlockForConfiguration()
            } catch {
                DispatchQueue.main.async {
                    self.showPermissionMessage("No se pudo configurar la camara.")
                }
                return
            }

            let metadataOutput = AVCaptureMetadataOutput()
            guard self.captureSession.canAddOutput(metadataOutput) else {
                DispatchQueue.main.async {
                    self.showPermissionMessage("No se pudo iniciar el lector de codigo de barras.")
                }
                return
            }
            self.captureSession.addOutput(metadataOutput)
            metadataOutput.setMetadataObjectsDelegate(self, queue: self.metadataQueue)

            let availableTypes = metadataOutput.availableMetadataObjectTypes
            let supportedTypes = self.preferredBarcodeTypes.filter { availableTypes.contains($0) }
            let activeTypes = supportedTypes.isEmpty ? availableTypes : supportedTypes
            metadataOutput.metadataObjectTypes = activeTypes

            let videoDataOutput = AVCaptureVideoDataOutput()
            videoDataOutput.alwaysDiscardsLateVideoFrames = true
            videoDataOutput.setSampleBufferDelegate(self, queue: self.visionQueue)
            guard self.captureSession.canAddOutput(videoDataOutput) else {
                DispatchQueue.main.async {
                    self.showPermissionMessage("No se pudo iniciar el analisis de imagen para codigos.")
                }
                return
            }
            self.captureSession.addOutput(videoDataOutput)

            self.metadataOutput = metadataOutput
            self.enabledCodeTypes = Set(activeTypes)
            self.isSessionConfigured = true

            DispatchQueue.main.async {
                let previewLayer = AVCaptureVideoPreviewLayer(session: self.captureSession)
                previewLayer.videoGravity = .resizeAspectFill
                previewLayer.frame = self.view.bounds
                self.view.layer.insertSublayer(previewLayer, at: 0)
                self.previewLayer = previewLayer
                self.updateRectOfInterest()
            }
        }
    }

    private func startSessionIfNeeded() {
        sessionQueue.async { [weak self] in
            guard let self = self, self.isSessionConfigured else { return }
            if !self.captureSession.isRunning {
                self.captureSession.startRunning()
            }
        }
        DispatchQueue.main.async { [weak self] in
            self?.permissionLabel.text = "Apunta la camara al codigo de barras"
        }
    }

    private func stopSessionIfNeeded() {
        sessionQueue.async { [weak self] in
            guard let self = self, self.captureSession.isRunning else { return }
            self.captureSession.stopRunning()
        }
    }

    private func updateRectOfInterest() {
        guard let metadataOutput = metadataOutput else { return }
        // Full-frame scanning is more robust on dense printed barcodes than a narrow rect of interest.
        let rectOfInterest = CGRect(x: 0, y: 0, width: 1, height: 1)
        metadataOutput.rectOfInterest = rectOfInterest
    }

    private func showPermissionMessage(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.permissionLabel.text = message
        }
    }

    @objc
    private func didTapClose() {
        stopSessionIfNeeded()
        onClose?()
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !hasScanned else { return }

        for metadataObject in metadataObjects {
            guard
                let readableObject = metadataObject as? AVMetadataMachineReadableCodeObject,
                let code = readableObject.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                !code.isEmpty
            else {
                continue
            }

            if !enabledCodeTypes.isEmpty, !enabledCodeTypes.contains(readableObject.type) {
                continue
            }

            DispatchQueue.main.async { [weak self] in
                self?.handleDetectedCode(code)
            }
            return
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard !hasScanned else { return }

        let now = CFAbsoluteTimeGetCurrent()
        if now < visionFallbackStartsAt {
            return
        }
        if isVisionProcessingFrame || (now - lastVisionProcessingTime) < 0.45 {
            return
        }
        lastVisionProcessingTime = now
        isVisionProcessingFrame = true
        defer { isVisionProcessingFrame = false }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let request = VNDetectBarcodesRequest { [weak self] request, _ in
            guard let self = self, !self.hasScanned else { return }
            guard let observations = request.results as? [VNBarcodeObservation] else { return }
            guard let payload = observations.first(where: { ($0.payloadStringValue ?? "").isEmpty == false })?.payloadStringValue else {
                return
            }

            let code = payload.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !code.isEmpty else { return }

            DispatchQueue.main.async { [weak self] in
                self?.handleDetectedCode(code)
            }
        }

        request.symbologies = [
            .code128,
            .ean13,
            .ean8,
            .upce,
            .code39,
            .code93,
            .i2of5,
            .itf14,
            .pdf417,
            .dataMatrix,
            .aztec
        ]

        let orientation = cgImageOrientation(for: connection.videoOrientation)
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
        try? handler.perform([request])
    }

    private func cgImageOrientation(for videoOrientation: AVCaptureVideoOrientation) -> CGImagePropertyOrientation {
        switch videoOrientation {
        case .portrait:
            return .right
        case .portraitUpsideDown:
            return .left
        case .landscapeRight:
            return .up
        case .landscapeLeft:
            return .down
        @unknown default:
            return .right
        }
    }

    private func handleDetectedCode(_ code: String) {
        guard !hasScanned else { return }
        hasScanned = true
        stopSessionIfNeeded()
        AudioServicesPlaySystemSound(SystemSoundID(kSystemSoundID_Vibrate))
        onCodeScanned?(code)
    }
}