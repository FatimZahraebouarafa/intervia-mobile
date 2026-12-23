import UIKit
import Flutter
import AVFoundation
import CoreImage
import ImageIO
import PhotosUI
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    private var intervia: InterviaNative?

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
        let registrar = engineBridge.applicationRegistrar
        intervia = InterviaNative(messenger: registrar.messenger(), textures: registrar.textures())
    }
}

private enum MediaFailure: Error { case unavailable }

private final class CameraFrames: NSObject, FlutterTexture, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let lock = NSLock()
    private var latest: CVPixelBuffer?
    private let share: Bool
    private let update: () -> Void
    private let send: (Data) -> Void
    private let context = CIContext()
    private var lastVideo: TimeInterval = 0
    init(share: Bool, update: @escaping () -> Void, send: @escaping (Data) -> Void) {
        self.share = share
        self.update = update
        self.send = send
    }
    func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
        lock.lock()
        defer { lock.unlock() }
        return latest.map { Unmanaged.passRetained($0) }
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let pixel = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lock.lock()
        latest = pixel
        lock.unlock()
        update()
        let now = ProcessInfo.processInfo.systemUptime
        guard share, now - lastVideo >= 1.1 else { return }
        lastVideo = now
        let image = CIImage(cvPixelBuffer: pixel)
        let scale = min(1, 480 / max(image.extent.width, image.extent.height))
        let reduced = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        if let cg = context.createCGImage(reduced, from: reduced.extent),
           let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.55),
           jpeg.count < 120_000 {
            send(jpeg)
        }
    }
}

private final class InterviaNative: NSObject, UIDocumentPickerDelegate, PHPickerViewControllerDelegate {
    private let channel: FlutterMethodChannel
    private let textures: FlutterTextureRegistry
    private let cameraQueue = DispatchQueue(label: "intervia.camera")
    private let framesQueue = DispatchQueue(label: "intervia.frames")
    private var capture: AVCaptureSession?
    private var frameSource: CameraFrames?
    private var textureId: Int64?
    private var generation = 0
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var tapInstalled = false
    private var audioActive = false
    private var muted = false
    private var playbackEpoch = 0
    private var pendingAudio = 0
    private var queuedFrames = 0
    private var pickerResult: FlutterResult?
    private var permissionBusy = false

    init(messenger: FlutterBinaryMessenger, textures: FlutterTextureRegistry) {
        self.textures = textures
        channel = FlutterMethodChannel(name: "intervia/native", binaryMessenger: messenger)
        super.init()
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else { result(FlutterMethodNotImplemented); return }
            self.handle(call, result)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(backgroundNotification(_:)),
            name: UIScene.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(backgroundNotification(_:)),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(interruption(_:)),
            name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(cameraError(_:)),
            name: AVCaptureSession.runtimeErrorNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(cameraError(_:)),
            name: AVCaptureSession.wasInterruptedNotification, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    private func error(_ code: String, _ message: String) -> FlutterError {
        FlutterError(code: code, message: message, details: nil)
    }
    private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]
        do {
            switch call.method {
            case "permissions": permissions(args?["camera"] as? Bool == true, result)
            case "pick": pick(args?["photo"] as? Bool == true, result)
            case "camera": startCamera(share: args?["share"] as? Bool == true, result: result)
            case "startAudio": try startAudio(); result(nil)
            case "mute": muted = call.arguments as? Bool == true; result(nil)
            case "play":
                if let data = (call.arguments as? FlutterStandardTypedData)?.data {
                    try play(data)
                }
                result(nil)
            case "flush": flush(); result(nil)
            case "stop": stopMedia(); result(nil)
            default: result(FlutterMethodNotImplemented)
            }
        } catch {
            stopMedia()
            if call.method == "play" { channel.invokeMethod("mediaError", arguments: "Lecture audio interrompue.") }
            result(self.error("NATIVE_ERROR", "Opération iOS impossible. Vérifiez les autorisations et le périphérique."))
        }
    }
    private func permissions(_ camera: Bool, _ result: @escaping FlutterResult) {
        guard !permissionBusy else { result(error("BUSY", "Autorisation en cours.")); return }
        permissionBusy = true
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            let finish: (Bool) -> Void = { allowed in
                DispatchQueue.main.async {
                    self?.permissionBusy = false
                    result(granted && allowed)
                }
            }
            guard granted, camera else { finish(granted); return }
            AVCaptureDevice.requestAccess(for: .video, completionHandler: finish)
        }
    }

    private func startCamera(share: Bool, result: @escaping FlutterResult) {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
              capture == nil, let device = AVCaptureDevice.default(.builtInWideAngleCamera,
                    for: .video, position: .front) else {
            result(error("CAMERA", "Caméra frontale indisponible ou non autorisée.")); return
        }
        let session = AVCaptureSession(), gen = generation
        capture = session
        let frames = CameraFrames(share: share, update: { [weak self] in
            // Flutter's frame signal may be sent from the capture queue; keep registry access on main.
            DispatchQueue.main.async {
                guard let self = self, self.generation == gen, let id = self.textureId else { return }
                self.textures.textureFrameAvailable(id)
            }
        }, send: { [weak self] data in
            DispatchQueue.main.async {
                guard let self = self, self.generation == gen, self.capture != nil else { return }
                self.channel.invokeMethod("video", arguments: FlutterStandardTypedData(bytes: data))
            }
        })
        frameSource = frames
        let id = textures.register(frames)
        textureId = id
        let delegateQueue = framesQueue
        cameraQueue.async { [weak self] in
            do {
                session.beginConfiguration()
                if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
                let input: AVCaptureDeviceInput
                do { input = try AVCaptureDeviceInput(device: device) }
                catch { session.commitConfiguration(); throw error }
                let output = AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames = true
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                guard session.canAddInput(input), session.canAddOutput(output) else {
                    session.commitConfiguration(); throw MediaFailure.unavailable
                }
                session.addInput(input)
                session.addOutput(output)
                output.setSampleBufferDelegate(frames, queue: delegateQueue)
                if let connection = output.connection(with: .video) {
                    if connection.isVideoOrientationSupported { connection.videoOrientation = .portrait }
                    if connection.isVideoMirroringSupported {
                        connection.automaticallyAdjustsVideoMirroring = false
                        connection.isVideoMirrored = true
                    }
                }
                session.commitConfiguration()
                session.startRunning()
                guard session.isRunning else { throw MediaFailure.unavailable }
                DispatchQueue.main.async {
                    guard let self = self, self.generation == gen else {
                        result(FlutterError(code: "CANCELLED", message: "Caméra interrompue.", details: nil)); return
                    }
                    result(id)
                }
            } catch {
                DispatchQueue.main.async {
                    if let self = self, self.generation == gen { self.stopMedia() }
                    result(FlutterError(code: "CAMERA", message: "Impossible de démarrer la caméra.", details: nil))
                }
            }
        }
    }

    private func startAudio() throws {
        if engine != nil { return }
        let session = AVAudioSession.sharedInstance()
        guard session.recordPermission == .granted else { throw MediaFailure.unavailable }
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth])
        audioActive = true
        try session.setActive(true)
        let e = AVAudioEngine(), p = AVAudioPlayerNode()
        engine = e
        player = p
        let input = e.inputNode
        try input.setVoiceProcessingEnabled(true)
        let source = input.outputFormat(forBus: 0)
        guard source.sampleRate > 0, source.channelCount > 0,
              let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                         channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: source, to: target),
              let output = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1) else {
            throw MediaFailure.unavailable
        }
        e.attach(p)
        e.connect(p, to: e.mainMixerNode, format: output)
        let gen = generation
        let permits = DispatchSemaphore(value: 8)
        input.installTap(onBus: 0, bufferSize: 2048, format: source) { [weak self] buffer, _ in
            let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * 16_000 / source.sampleRate)) + 32
            guard let pcm = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            var given = false
            var conversionError: NSError?
            let status = converter.convert(to: pcm, error: &conversionError) { _, state in
                if given { state.pointee = .noDataNow; return nil }
                given = true
                state.pointee = .haveData
                return buffer
            }
            guard status != .error, conversionError == nil, pcm.frameLength > 0,
                  let samples = pcm.int16ChannelData?[0] else { return }
            guard permits.wait(timeout: .now()) == .success else { return }
            let bytes = Data(bytes: samples, count: Int(pcm.frameLength) * 2)
            DispatchQueue.main.async {
                defer { permits.signal() }
                guard let self = self, self.generation == gen, self.engine != nil, !self.muted else { return }
                self.channel.invokeMethod("audio", arguments: FlutterStandardTypedData(bytes: bytes))
            }
        }
        tapInstalled = true
        muted = false
        e.prepare()
        try e.start()
        p.play()
    }

    private func play(_ data: Data) throws {
        guard let p = player, engine?.isRunning == true, !data.isEmpty,
              data.count <= 262_144, data.count % 2 == 0 else { return }
        let count = data.count / 2
        guard pendingAudio < 64, queuedFrames + count <= 240_000,
              let format = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let samples = buffer.floatChannelData?[0] else { throw MediaFailure.unavailable }
        buffer.frameLength = AVAudioFrameCount(count)
        data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            for i in 0..<count {
                let value = UInt16(bytes[2*i]) | (UInt16(bytes[2*i+1]) << 8)
                samples[i] = Float(Int16(bitPattern: value)) / 32768
            }
        }
        pendingAudio += 1
        queuedFrames += count
        let epoch = playbackEpoch
        p.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self, self.playbackEpoch == epoch else { return }
                self.pendingAudio = max(0, self.pendingAudio - 1)
                self.queuedFrames = max(0, self.queuedFrames - count)
            }
        }
    }
    private func flush() {
        playbackEpoch += 1
        pendingAudio = 0
        queuedFrames = 0
        player?.stop()
        if engine?.isRunning == true { player?.play() }
    }
    private func stopMedia() {
        generation += 1
        playbackEpoch += 1
        pendingAudio = 0
        queuedFrames = 0
        muted = true
        if let session = capture { cameraQueue.async { session.stopRunning() } }
        capture = nil
        if let id = textureId { textures.unregisterTexture(id) }
        textureId = nil
        frameSource = nil
        player?.stop()
        if let e = engine {
            if tapInstalled { e.inputNode.removeTap(onBus: 0) }
            e.stop()
        }
        tapInstalled = false
        engine = nil
        player = nil
        if audioActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            audioActive = false
        }
    }
    @objc private func backgroundNotification(_ notification: Notification) { background() }
    private func background() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.engine != nil || self.capture != nil else { return }
            self.stopMedia()
            self.channel.invokeMethod("mediaPaused", arguments: nil)
        }
    }
    @objc private func interruption(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              raw == AVAudioSession.InterruptionType.began.rawValue else { return }
        background()
    }
    @objc private func cameraError(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let capture = self.capture,
                  (notification.object as? AVCaptureSession) === capture else { return }
            self.stopMedia()
            self.channel.invokeMethod("mediaError", arguments: "Caméra interrompue.")
        }
    }

    private func presenter() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var controller = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
        while let next = controller?.presentedViewController { controller = next }
        return controller
    }
    private func pick(_ photo: Bool, _ result: @escaping FlutterResult) {
        guard pickerResult == nil, let controller = presenter() else {
            result(error("PICKER", "Sélecteur indisponible.")); return
        }
        pickerResult = result
        if photo {
            var cfg = PHPickerConfiguration()
            cfg.filter = .images
            cfg.selectionLimit = 1
            let picker = PHPickerViewController(configuration: cfg)
            picker.delegate = self
            controller.present(picker, animated: true)
        } else {
            let docx = UTType(filenameExtension: "docx") ?? .data
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf, .plainText, docx], asCopy: true)
            picker.allowsMultipleSelection = false
            picker.delegate = self
            controller.present(picker, animated: true)
        }
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        let r = pickerResult; pickerResult = nil; r?(nil)
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let r = pickerResult; pickerResult = nil
        guard let result = r, let url = urls.first else { r?(nil); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let types = ["pdf": "application/pdf", "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                             "txt": "text/plain"]
                guard let mime = types[url.pathExtension.lowercased()] else { throw MediaFailure.unavailable }
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                let limit = 5 * 1024 * 1024
                var data = Data()
                while let chunk = try file.read(upToCount: 64 * 1024), !chunk.isEmpty {
                    guard data.count + chunk.count <= limit else { throw MediaFailure.unavailable }
                    data.append(chunk)
                }
                guard !data.isEmpty else { throw MediaFailure.unavailable }
                let response: [String: Any] = ["name": url.lastPathComponent, "mime": mime,
                    "bytes": FlutterStandardTypedData(bytes: data)]
                DispatchQueue.main.async { result(response) }
            } catch {
                DispatchQueue.main.async { result(FlutterError(code: "FILE_INVALID",
                    message: "Format non accepté ou fichier trop volumineux (5 Mo).", details: nil)) }
            }
        }
    }
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        let r = pickerResult; pickerResult = nil
        picker.dismiss(animated: true)
        guard let result = r, let provider = results.first?.itemProvider else { r?(nil); return }
        provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, _ in
            var payload: [String: Any]?
            if let url = url, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
               let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1200
               ] as CFDictionary),
               let jpeg = UIImage(cgImage: thumb).jpegData(compressionQuality: 0.8),
               jpeg.count <= 2 * 1024 * 1024 {
                payload = ["name": "profile.jpg", "mime": "image/jpeg", "bytes": FlutterStandardTypedData(bytes: jpeg)]
            }
            DispatchQueue.main.async {
                if let payload = payload { result(payload) }
                else { result(FlutterError(code: "FILE_INVALID", message: "Photo illisible ou trop volumineuse.", details: nil)) }
            }
        }
    }
}
