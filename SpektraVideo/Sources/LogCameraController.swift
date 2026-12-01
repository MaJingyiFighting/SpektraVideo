import Foundation
import AVFoundation
import Photos
import PhotosUI
import UIKit
import CoreMotion
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers

struct ImportedPhotoItem: Identifiable, Equatable {
    let id: UUID
    let url: URL
    let displayName: String
    let formatBadge: String
    let isRaw: Bool
    let isStagedTemp: Bool
    let pixelWidth: Int
    let pixelHeight: Int
    let exifFocalText: String
    let exifShutterText: String
    let exifISOText: String
    var thumbnail: UIImage?
    var asShotKelvin: Float
    var rawBaselineLiftEV: Float
    var isCalibrated: Bool

    var dimensionText: String {
        guard pixelWidth > 0, pixelHeight > 0 else { return formatBadge }
        return "\(pixelWidth)×\(pixelHeight)"
    }

    var aspectRatio: CGFloat {
        guard pixelWidth > 0, pixelHeight > 0 else { return 3.0 / 4.0 }
        return CGFloat(pixelWidth) / CGFloat(pixelHeight)
    }

    static func == (lhs: ImportedPhotoItem, rhs: ImportedPhotoItem) -> Bool {
        lhs.id == rhs.id &&
        lhs.url == rhs.url &&
        lhs.pixelWidth == rhs.pixelWidth &&
        lhs.pixelHeight == rhs.pixelHeight &&
        lhs.isCalibrated == rhs.isCalibrated &&
        (lhs.thumbnail === rhs.thumbnail)
    }
}

enum CaptureMode: String, CaseIterable, Identifiable {
    case photo
    case video
    var id: Self { self }
    var label: String { self == .photo ? String(localized: "Photo") : String(localized: "Video") }
}

struct NativePhotoDimension: Identifiable, Equatable, Hashable {
    let width: Int32
    let height: Int32
    var id: String { "\(width)x\(height)" }
    var megapixels: Int {
        let raw = Int(round(Double(width) * Double(height) / 1_000_000.0))
        if raw == 49 { return 48 }
        return raw
    }
    var shortLabel: String { "\(megapixels)MP" }
    var menuTitle: String { "\(megapixels)MP (\(width)×\(height))" }
    var cmDimensions: CMVideoDimensions {
        CMVideoDimensions(width: width, height: height)
    }
}

enum PhotoCaptureFormat: String, CaseIterable, Identifiable {
    case heif
    case proRAW
    case bayerRAW
    var id: Self { self }
    var shortLabel: String {
        switch self {
        case .heif: return String(localized: "Standard")
        case .proRAW: return "ProRAW"
        case .bayerRAW: return "RAW"
        }
    }
    var menuTitle: String {
        switch self {
        case .heif: return String(localized: "Processed Photo Only")
        case .proRAW: return "Apple ProRAW (12-bit)"
        case .bayerRAW: return String(localized: "Bayer RAW (DNG)")
        }
    }
}

enum ExportFileFormat: String, CaseIterable, Identifiable {
    case heif
    case jpeg
    case tiff16
    var id: Self { self }
    var label: String {
        switch self {
        case .heif: return "HEIF"
        case .jpeg: return "JPEG"
        case .tiff16: return "TIFF 16-bit"
        }
    }
    var fileType: UTType {
        switch self {
        case .heif: return .heic
        case .jpeg: return .jpeg
        case .tiff16: return .tiff
        }
    }
}

enum ExportColorGamut: String, CaseIterable, Identifiable {
    case displayP3
    case sRGB
    var id: Self { self }
    var shortLabel: String { self == .displayP3 ? "P3" : "sRGB" }
    var menuTitle: String { self == .displayP3 ? String(localized: "Display P3 Wide Gamut") : String(localized: "sRGB Standard Gamut") }
}

enum ExportDimensionLimit: String, CaseIterable, Identifiable {
    case original
    case longEdge2560
    case longEdge2048
    case longEdge1920
    case shortEdge1440
    case shortEdge1080
    var id: Self { self }
    var label: String {
        switch self {
        case .original: return String(localized: "Original Size")
        case .longEdge2560: return String(localized: "Long Edge 2560px")
        case .longEdge2048: return String(localized: "Long Edge 2048px")
        case .longEdge1920: return String(localized: "Long Edge 1920px")
        case .shortEdge1440: return String(localized: "Short Edge 1440px")
        case .shortEdge1080: return String(localized: "Short Edge 1080px")
        }
    }
    func scale(for size: CGSize) -> CGFloat {
        let longEdge = max(size.width, size.height)
        let shortEdge = min(size.width, size.height)
        guard longEdge > 0, shortEdge > 0 else { return 1.0 }
        switch self {
        case .original: return 1.0
        case .longEdge2560: return min(1.0, 2560.0 / longEdge)
        case .longEdge2048: return min(1.0, 2048.0 / longEdge)
        case .longEdge1920: return min(1.0, 1920.0 / longEdge)
        case .shortEdge1440: return min(1.0, 1440.0 / shortEdge)
        case .shortEdge1080: return min(1.0, 1080.0 / shortEdge)
        }
    }
}

enum SocialExportPreset: String, CaseIterable, Identifiable {
    case originalMaster
    case xiaohongshu
    case wechatMoments
    case weibo
    case qzone
    case instagram
    case threads
    case tiktokDouyin
    var id: Self { self }
    var name: String {
        switch self {
        case .originalMaster: return String(localized: "Original Quality")
        case .xiaohongshu: return String(localized: "Xiaohongshu")
        case .wechatMoments: return String(localized: "WeChat Moments")
        case .weibo: return String(localized: "Weibo")
        case .qzone: return String(localized: "Qzone")
        case .instagram: return "Instagram"
        case .threads: return "Threads"
        case .tiktokDouyin: return String(localized: "TikTok / Douyin")
        }
    }
    var menuTitle: String {
        name
    }
    var format: ExportFileFormat {
        switch self {
        case .wechatMoments, .weibo, .qzone, .tiktokDouyin: return .jpeg
        default: return .heif
        }
    }
    var gamut: ExportColorGamut {
        format == .jpeg ? .sRGB : .displayP3
    }
    var dimension: ExportDimensionLimit {
        switch self {
        case .originalMaster: return .original
        case .xiaohongshu: return .longEdge2560
        case .wechatMoments, .instagram, .tiktokDouyin: return .shortEdge1080
        case .weibo: return .longEdge2048
        case .qzone: return .longEdge1920
        case .threads: return .shortEdge1440
        }
    }
    var hdrEnabled: Bool {
        format == .heif
    }
    var requiresProPurchase: Bool {
        self != .originalMaster
    }
    var specBadge: String {
        switch self {
        case .originalMaster: return String(localized: "Original Pixels · P3 · HDR")
        case .xiaohongshu: return String(localized: "Long Edge 2560 · P3 · HDR")
        case .wechatMoments: return String(localized: "Short Edge 1080 · sRGB · 96% JPG")
        case .weibo: return String(localized: "Long Edge 2048 · sRGB · 96% JPG")
        case .qzone: return String(localized: "Long Edge 1920 · sRGB · 96% JPG")
        case .instagram: return String(localized: "Short Edge 1080 · P3 · HDR")
        case .threads: return String(localized: "Short Edge 1440 · P3 · HDR")
        case .tiktokDouyin: return String(localized: "Short Edge 1080 · sRGB · 96% JPG")
        }
    }
}

private final class PhotoCaptureProcessor: NSObject, AVCapturePhotoCaptureDelegate {
    let onShutter: () -> Void
    let completion: (Result<(Data, Bool), Error>) -> Void
    private var result: Result<(Data, Bool), Error>?

    init(onShutter: @escaping () -> Void, completion: @escaping (Result<(Data, Bool), Error>) -> Void) {
        self.onShutter = onShutter
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        onShutter()
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            result = .failure(error)
        } else if let data = photo.fileDataRepresentation() {
            result = .success((data, photo.isRawPhoto))
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let error {
            completion(.failure(error))
        } else if let result {
            completion(result)
        } else {
            completion(.failure(NSError(domain: "SpektraVideo.Photo", code: 1, userInfo: [NSLocalizedDescriptionKey: String(localized: "Could not load the photo.")])))
        }
    }
}

enum ActiveControlDrawer: Equatable {
    case lensZoom
    case shutter
    case iso
    case whiteBalance
    case evBias
    case filmLook
}

enum VideoCodecPreset: Int, CaseIterable, Equatable {
    case hevc25 = 0
    case hevc50 = 1
    case hevc90 = 2
    case proRes422 = 3

    var menuTitle: String {
        switch self {
        case .hevc25:    return String(localized: "HEVC 10-bit · 25M (Compact)")
        case .hevc50:    return String(localized: "HEVC 10-bit · 50M (Standard)")
        case .hevc90:    return String(localized: "HEVC 10-bit · 90M (High Bitrate)")
        case .proRes422: return String(localized: "Apple ProRes 422 (Master)")
        }
    }

    var shortBadge: String {
        switch self {
        case .hevc25:    return "HEVC 25M"
        case .hevc50:    return "HEVC 50M"
        case .hevc90:    return "HEVC 90M"
        case .proRes422: return "ProRes 422"
        }
    }

    func targetBitrate(is4K: Bool, fps: Int) -> Int {
        let fpsScale = fps >= 60 ? 1.3 : 1.0
        let baseMbps: Double
        switch (self, is4K) {
        case (.hevc25, false):    baseMbps = 25
        case (.hevc25, true):     baseMbps = 60
        case (.hevc50, false):    baseMbps = 50
        case (.hevc50, true):     baseMbps = 110
        case (.hevc90, false):    baseMbps = 90
        case (.hevc90, true):     baseMbps = 180
        case (.proRes422, false): baseMbps = 150
        case (.proRes422, true):  baseMbps = 420
        }
        return Int(baseMbps * 1_000_000.0 * fpsScale)
    }
}

struct LensOption: Identifiable, Equatable {
    let id: String
    let mmTitle: String         // "13mm", "24mm", "48mm", "120mm", String(localized: "Front")
    let zoomLabel: String       // "0.5×", "1×", "2×", "5×", String(localized: "Front")
    let displayZoom: Float      // 等效主摄倍数 (0.5, 1.0, 2.0, 5.0)
    let focalMM: Int            // 等效 35mm 焦距
    let deviceType: AVCaptureDevice.DeviceType
    let position: AVCaptureDevice.Position
    let nativeZoom: CGFloat
}

final class CameraTelemetry: ObservableObject {
    @Published var liveISO: Int = 100
    @Published var liveShutterDenom: Int = 60
    @Published var liveAperture: Float = 1.8
    @Published var liveKelvin: Int = 5200
    @Published var liveTint: Int = 0
    @Published var recordingSeconds: Double = 0.0
}

final class HorizonLevelModel: ObservableObject {
    @Published var levelAngle: Double = 0.0
    @Published var isLevel: Bool = false
}

final class LogCameraController: NSObject, ObservableObject {
    @Published var params = SpectralFilmParameters() {
        didSet {
            paramsLock.lock()
            paramsSnapshot = params
            let importing = isImportModeSnapshot
            paramsLock.unlock()
            if importing && oldValue != params {
                scheduleImportPreviewRender(reloadSource: false)
            }
        }
    }

    @Published var isImportMode: Bool = false {
        didSet {
            paramsLock.lock()
            isImportModeSnapshot = isImportMode
            paramsLock.unlock()
            updateMotionState()
        }
    }
    @Published var importedItems: [ImportedPhotoItem] = []
    @Published var selectedImportedIndex: Int = 0
    @Published var isLoadingImport: Bool = false
    @Published var isDevelopingImport: Bool = false
    @Published var importDevelopProgress: String? = nil
    @Published var selectedCategory: FilmCategory = .colorNegative
    @Published var captureMode: CaptureMode = .photo {
        didSet {
            if captureMode == .video && !isImportMode && filmSubTab == 3 {
                filmSubTab = 0
            }
        }
    }
    @Published var availablePhotoDimensions: [NativePhotoDimension] = [NativePhotoDimension(width: 4032, height: 3024)]
    @Published var selectedPhotoDimension: NativePhotoDimension = NativePhotoDimension(width: 4032, height: 3024)
    @Published var availablePhotoCaptureFormats: [PhotoCaptureFormat] = [.heif]
    @Published var selectedPhotoCaptureFormat: PhotoCaptureFormat = .heif
    @Published var saveOriginalRawDNG: Bool = false

    @Published var selectedExportPreset: SocialExportPreset? = .originalMaster
    @Published var exportFileFormat: ExportFileFormat = .heif
    @Published var exportColorGamut: ExportColorGamut = .displayP3
    @Published var exportDimensionLimit: ExportDimensionLimit = .original
    @Published var exportHDREnabled: Bool = true
    @Published var isCapturingPhoto: Bool = false
    @Published var shutterCurtainOpacity: Double = 0.0

    @Published var activeDrawer: ActiveControlDrawer? = nil
    @Published var filmSubTab: Int = 0
    @Published var captureAngle: CGFloat = 90
    @Published var showProPaywall: Bool = false
    @Published var showRebateImprintSheet: Bool = false

    @Published var filmRebateStyle: FilmRebateStyle = {
        let raw = UserDefaults.standard.string(forKey: "spektravideo.filmRebate.style") ?? FilmRebateStyle.none.rawValue
        return FilmRebateStyle(rawValue: raw) ?? .none
    }() {
        didSet {
            UserDefaults.standard.set(filmRebateStyle.rawValue, forKey: "spektravideo.filmRebate.style")
        }
    }

    @Published var filmRebateOrientation: FilmRebateOrientation = {
        let raw = UserDefaults.standard.string(forKey: "spektravideo.filmRebate.orientation") ?? FilmRebateOrientation.horizontal.rawValue
        return FilmRebateOrientation(rawValue: raw) ?? .horizontal
    }() {
        didSet {
            UserDefaults.standard.set(filmRebateOrientation.rawValue, forKey: "spektravideo.filmRebate.orientation")
        }
    }

    @Published var customRebateImprint: String = UserDefaults.standard.string(forKey: "spektravideo.filmRebate.customText") ?? "" {
        didSet {
            UserDefaults.standard.set(customRebateImprint, forKey: "spektravideo.filmRebate.customText")
        }
    }

    @Published var rebateFrameNumber: Int = {
        let saved = UserDefaults.standard.integer(forKey: "spektravideo.filmRebate.frameNumber")
        return (1...36).contains(saved) ? saved : 1
    }() {
        didSet {
            let clamped = min(max(rebateFrameNumber, 1), 36)
            if rebateFrameNumber != clamped {
                rebateFrameNumber = clamped
            } else {
                UserDefaults.standard.set(clamped, forKey: "spektravideo.filmRebate.frameNumber")
            }
        }
    }

    @Published var focusReticlePoint: CGPoint? = nil
    @Published var focusReticleID: Int = 0

    @Published var showGridAndLevel: Bool = true {
        didSet { updateMotionState() }
    }

    @Published var lenses: [LensOption] = []
    @Published var selectedLensId: String = "back_24"
    @Published var displayZoom: Float = 1.0
    var wheelDragStartZoom: Float? = nil
    var wheelLastHapticTenth: Int = -1
    var wheelAutoCollapseGen: Int = 0
    @Published var isFrontCamera: Bool = false
    private var telephotoBaseZoom: Float = 5.0
    private var pinchStartZoom: Float = 1.0
    private var pendingLensSwitchWork: DispatchWorkItem?
    private var lastZoomDetent: Float = 1.0
    private let selectionFeedback = UISelectionFeedbackGenerator()

    @Published var is4K: Bool = false {
        didSet { if oldValue != is4K { reconfigureDevice() } }
    }
    @Published var fps: Int = 30 {
        didSet { if oldValue != fps { reconfigureDevice() } }
    }
    @Published var lockFrameRate: Bool = false {
        didSet { if oldValue != lockFrameRate { applyFrameRate() } }
    }
    @Published var codecPreset: VideoCodecPreset = .hevc50
    @Published var preferAppleLog: Bool = true {
        didSet { if oldValue != preferAppleLog { reconfigureDevice() } }
    }
    @Published var isAppleLogActive: Bool = false
    @Published var saveRawLogAlongside: Bool = false

    static let shutterStops: [Int] = [24, 30, 48, 50, 60, 80, 100, 120, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1600, 2000, 4000]
    static let photoShutterStops: [Int] = [4, 8, 15, 24, 30, 48, 50, 60, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1600, 2000, 4000, 8000]
    static let isoStops: [Int] = [50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200]
    static let wbStops: [Int] = Array(stride(from: 2600, through: 7800, by: 100))

    @Published var evBias: Float = 0.0 {
        didSet {
            if isImportMode {
                if oldValue != evBias { scheduleImportPreviewRender(reloadSource: false) }
            } else {
                applyExposure()
            }
        }
    }
    @Published var shutterDenom: Int = 0 {
        didSet {
            if isExposureLocked { isExposureLocked = false }
            applyExposure()
        }
    }
    @Published var isoValue: Int = 0 {
        didSet {
            if isExposureLocked { isExposureLocked = false }
            applyExposure()
        }
    }
    @Published var isExposureLocked: Bool = false {
        didSet { applyExposure() }
    }

    @Published var wbKelvin: Float = 0 {
        didSet {
            if wbKelvin > 0 && isWBLocked { isWBLocked = false }
            if isImportMode {
                if oldValue != wbKelvin { scheduleImportPreviewRender(reloadSource: true) }
            } else {
                applyWhiteBalance()
            }
        }
    }
    @Published var isWBLocked: Bool = false {
        didSet { applyWhiteBalance() }
    }

    @Published var isRecording: Bool = false
    @Published var statusToast: String? = nil

    let telemetry = CameraTelemetry()
    let levelModel = HorizonLevelModel()
    let engine: SpectralFilmMetalEngine?
    let canvasCoordinator: MetalCanvasCoordinator?

    private let paramsLock = NSLock()
    private var paramsSnapshot = SpectralFilmParameters()
    private var isImportModeSnapshot: Bool = false

    private let importRenderQueue = DispatchQueue(label: "app.spektravideo.cam.importRender", qos: .userInteractive)
    private let importLoadQueue = DispatchQueue(label: "app.spektravideo.cam.importLoad", qos: .userInitiated)
    private let importStateLock = NSLock()
    private var importWorkerRunning: Bool = false
    private var importNeedsSourceReload: Bool = false
    private var importNeedsPreviewRender: Bool = false
    private var importSessionGen: UInt64 = 0
    private var activeSecurityScopedURLs: [URL] = []
    private var savedCameraEVBias: Float = 0.0
    private var savedCameraWBKelvin: Float = 0.0
    private var savedCameraWBLocked: Bool = false
    private var savedCameraLiveKelvin: Int = 5200
    private var savedCameraCaptureAngle: CGFloat = 90

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "app.spektravideo.cam.session", qos: .userInteractive)
    private let videoOutputQueue = DispatchQueue(label: "app.spektravideo.cam.video", qos: .userInteractive)
    private let audioOutputQueue = DispatchQueue(label: "app.spektravideo.cam.audio", qos: .userInteractive)
    private let photoQueue = DispatchQueue(label: "app.spektravideo.cam.photo", qos: .userInitiated)
    private lazy var photoCIContext = CIContext(options: [
        .cacheIntermediates: false,
        .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
    ])
    private var photoCaptures: [Int64: PhotoCaptureProcessor] = [:]
    private lazy var photoEngine = SpectralFilmMetalEngine()
    private var pendingSessionChanges = 0
    private var isChangingSession: Bool { pendingSessionChanges > 0 }

    private var videoDevice: AVCaptureDevice?
    private var videoInput: AVCaptureDeviceInput?
    private var activeDeviceType: AVCaptureDevice.DeviceType = .builtInWideAngleCamera
    private var currentOutputPixelFormat: OSType = 0
    private let videoOutput = AVCaptureVideoDataOutput()
    private var photoOutput = AVCapturePhotoOutput()
    private let audioOutput = AVCaptureAudioDataOutput()

    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private let motionManager = CMMotionManager()
    private var smoothedLevelAngle: Double = 0.0
    private var lastLevelHapticTime: CFTimeInterval = 0

    private let renderSemaphore = DispatchSemaphore(value: 2)
    private var frameCountForUI: Int = 0

    private let recordingLock = NSLock()
    private var isRecordingInternal: Bool = false
    private var recordingAngleSnapshot: CGFloat = 90
    private var filmAssetWriter: AVAssetWriter?
    private var filmVideoInput: AVAssetWriterInput?
    private var filmAudioInput: AVAssetWriterInput?
    private var filmPixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var filmOutputURL: URL?
    private var filmSessionStarted: Bool = false
    private var recordingStartPTS: CMTime = .invalid

    private var rawLogAssetWriter: AVAssetWriter?
    private var rawLogVideoInput: AVAssetWriterInput?
    private var rawLogOutputURL: URL?
    private var rawLogSessionStarted: Bool = false

    override init() {
        let eng = SpectralFilmMetalEngine()
        self.engine = eng
        let coord = eng.map { MetalCanvasCoordinator(engine: $0) }
        self.canvasCoordinator = coord
        super.init()

        coord?.onTapViewfinder = { [weak self] normPt, viewPt in
            guard let self else { return }
            if self.activeDrawer != nil {
                self.activeDrawer = nil
            }
            guard !self.isImportMode else { return }
            self.focusAndExpose(atNormalizedPortraitPoint: normPt, viewPoint: viewPt)
        }
        coord?.onPinchZoom = { [weak self] scale, state in
            guard let self, !self.isImportMode else { return }
            if state == .began {
                self.pinchStartZoom = self.displayZoom
            } else if state == .changed {
                self.setDisplayZoom(self.pinchStartZoom * Float(scale), allowLensSwitch: !self.isRecording)
            }
        }
        coord?.onPhysicalCaptureButton = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isImportMode {
                    self.saveCurrentImportedPhoto()
                } else if self.captureMode == .photo {
                    self.capturePhoto()
                } else {
                    self.toggleRecording()
                }
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.sessionQueue.async {
                if self.session.isRunning { self.session.stopRunning() }
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, !self.isImportMode else { return }
            self.sessionQueue.async {
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
    }

    var currentFocalMMText: String {
        if isFrontCamera { return String(localized: "Front 24mm") }
        let mm = Int(round(24.0 * Double(displayZoom)))
        return "\(mm)mm"
    }

    func selectFilm(index: Int) {
        guard index >= 0 && index < SpectralCatalog.films.count else { return }
        var next = params
        next.filmIndex = index
        let film = SpectralCatalog.films[index]
        if let defaultPaperIdx = SpectralCatalog.papers.firstIndex(where: { $0.id == film.defaultPaperId }) {
            next.paperIndex = defaultPaperIdx
        }
        params = next
    }

    func start() {
        DispatchQueue.main.async {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        if !isImportMode {
            cleanStagedImportDirectory()
        }
        updateMotionState()
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard let self, granted else { return }
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { _ in }
            self.sessionQueue.async {
                guard !self.isImportModeSnapshot else { return }
                self.setupSessionIfNeeded()
                if !self.session.isRunning {
                    self.session.startRunning()
                }
            }
        }
    }

    // MARK: - 独立状态模型的电子水平仪（仅当倾角变化 >= 0.15° 时触发局部胶囊重绘）

    private func updateMotionState() {
        if showGridAndLevel && !isImportMode && motionManager.isAccelerometerAvailable {
            motionManager.accelerometerUpdateInterval = 1.0 / 20.0
            motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let self, let a = data?.acceleration else { return }
                let localGx: Double
                let localGy: Double
                if self.captureAngle == 0 {
                    localGx = -a.y
                    localGy = -a.x
                } else if self.captureAngle == 180 {
                    localGx = a.y
                    localGy = a.x
                } else {
                    localGx = a.x
                    localGy = -a.y
                }
                guard hypot(localGx, localGy) > 0.25 else { return }
                let deg = atan2(localGx, localGy) * 180.0 / .pi
                let smoothed = self.smoothedLevelAngle * 0.65 + deg * 0.35
                self.smoothedLevelAngle = smoothed
                let nowLevel = abs(smoothed) <= 1.0
                if nowLevel && !self.levelModel.isLevel {
                    let now = CACurrentMediaTime()
                    if now - self.lastLevelHapticTime > 0.7 {
                        self.lastLevelHapticTime = now
                        self.selectionFeedback.selectionChanged()
                    }
                }
                if abs(smoothed - self.levelModel.levelAngle) >= 0.15 || nowLevel != self.levelModel.isLevel {
                    self.levelModel.levelAngle = smoothed
                    self.levelModel.isLevel = nowLevel
                }
            }
        } else {
            motionManager.stopAccelerometerUpdates()
        }
    }

    // MARK: - 原生虚拟多摄设备（builtInTripleCamera）无缝零卡顿变焦

    private func preferredBackCameraDevice() -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera,
            .builtInDualWideCamera,
            .builtInDualCamera,
            .builtInWideAngleCamera
        ]
        for t in types {
            if let dev = AVCaptureDevice.default(t, for: .video, position: .back) {
                return dev
            }
        }
        return nil
    }

    private func buildLensOptions() -> [LensOption] {
        var list: [LensOption] = []
        let backDev = preferredBackCameraDevice()
        let backType = backDev?.deviceType ?? .builtInWideAngleCamera
        let mult = Float(max(backDev?.displayVideoZoomFactorMultiplier ?? 1.0, 0.1))

        if AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back) != nil {
            list.append(LensOption(id: "back_13", mmTitle: "13mm", zoomLabel: "0.5×", displayZoom: 0.5, focalMM: 13, deviceType: backType, position: .back, nativeZoom: CGFloat(0.5 / mult)))
        }
        if AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil {
            list.append(LensOption(id: "back_24", mmTitle: "24mm", zoomLabel: "1×", displayZoom: 1.0, focalMM: 24, deviceType: backType, position: .back, nativeZoom: CGFloat(1.0 / mult)))
            list.append(LensOption(id: "back_48", mmTitle: "48mm", zoomLabel: "2×", displayZoom: 2.0, focalMM: 48, deviceType: backType, position: .back, nativeZoom: CGFloat(2.0 / mult)))
        }
        if AVCaptureDevice.default(.builtInTelephotoCamera, for: .video, position: .back) != nil {
            var teleZ: Float = 5.0
            if let triple = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back) {
                let factors = triple.virtualDeviceSwitchOverVideoZoomFactors.map { Float(truncating: $0) }
                if let f = factors.first, let l = factors.last, f > 0.1, factors.count >= 2 {
                    teleZ = round((l / f) * 10.0) / 10.0
                }
            }
            self.telephotoBaseZoom = max(teleZ, 3.0)
            let mm = Int(round(24.0 * Double(self.telephotoBaseZoom)))
            let zLbl = self.telephotoBaseZoom == floor(self.telephotoBaseZoom) ? "\(Int(self.telephotoBaseZoom))×" : String(format: "%.1f×", self.telephotoBaseZoom)
            list.append(LensOption(id: "back_tele", mmTitle: "\(mm)mm", zoomLabel: zLbl, displayZoom: self.telephotoBaseZoom, focalMM: mm, deviceType: backType, position: .back, nativeZoom: CGFloat(self.telephotoBaseZoom / mult)))
        }
        if AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) != nil {
            list.append(LensOption(id: "front", mmTitle: String(localized: "Front"), zoomLabel: String(localized: "Front"), displayZoom: 1.0, focalMM: 24, deviceType: .builtInWideAngleCamera, position: .front, nativeZoom: 1.0))
        }
        return list
    }

    private var isConfigured = false

    private func setupSessionIfNeeded() {
        guard !isConfigured else { return }
        isConfigured = true

        let discovered = buildLensOptions()
        DispatchQueue.main.async { self.lenses = discovered }

        session.beginConfiguration()
        session.automaticallyConfiguresCaptureDeviceForWideColor = false

        if let aDevice = AVCaptureDevice.default(for: .audio),
           let aInput = try? AVCaptureDeviceInput(device: aDevice),
           session.canAddInput(aInput) {
            session.addInput(aInput)
        }

        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: videoOutputQueue)
        if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }

        audioOutput.setSampleBufferDelegate(self, queue: audioOutputQueue)
        if session.canAddOutput(audioOutput) { session.addOutput(audioOutput) }

        let initialLens = discovered.first(where: { $0.id == "back_24" }) ?? discovered.first
        if let lens = initialLens {
            attachLensLocked(lens)
        }
        session.commitConfiguration()
    }

    func selectLens(_ lens: LensOption) {
        guard !isCapturingPhoto, !isChangingSession else { return }
        selectionFeedback.selectionChanged()
        if lens.position == .front {
            guard !isRecording else {
                showToast(String(localized: "Stop recording before switching cameras."))
                return
            }
            selectedLensId = lens.id
            isFrontCamera = true
            displayZoom = 1.0
            sessionQueue.async { [weak self] in
                guard let self else { return }
                self.updateSessionConfiguration {
                    self.attachLensLocked(lens)
                }
            }
            return
        }

        if isFrontCamera {
            guard !isRecording else {
                showToast(String(localized: "Stop recording before switching cameras."))
                return
            }
            isFrontCamera = false
            selectedLensId = lens.id
            displayZoom = lens.displayZoom
            sessionQueue.async { [weak self] in
                guard let self else { return }
                self.updateSessionConfiguration {
                    self.attachLensLocked(lens)
                }
            }
            return
        }

        selectedLensId = lens.id
        setDisplayZoom(lens.displayZoom, allowLensSwitch: true, animatedRamp: true)
    }

    func setDisplayZoom(_ rawDisplayZoom: Float, allowLensSwitch: Bool, animatedRamp: Bool = false) {
        guard !isCapturingPhoto, !isChangingSession else { return }
        let minZ: Float = isFrontCamera ? 1.0 : (lenses.contains(where: { $0.id == "back_13" }) ? 0.5 : 1.0)
        let maxZ: Float = isFrontCamera ? 3.0 : 15.0
        var clamped = min(max(rawDisplayZoom, minZ), maxZ)

        if !animatedRamp {
            let detents: [Float] = [0.5, 1.0, 1.5, 2.0, 3.0, telephotoBaseZoom]
            for d in detents {
                if abs(clamped - d) < 0.03 && abs(lastZoomDetent - d) >= 0.03 {
                    clamped = d
                    selectionFeedback.selectionChanged()
                    break
                }
            }
        }
        lastZoomDetent = clamped
        if abs(displayZoom - clamped) > 0.005 {
            displayZoom = clamped
        }

        if !isFrontCamera {
            let nextLensId: String
            if clamped < 0.98 {
                nextLensId = "back_13"
            } else if clamped >= telephotoBaseZoom - 0.05 && lenses.contains(where: { $0.id == "back_tele" }) {
                nextLensId = "back_tele"
            } else if clamped >= 1.95 {
                nextLensId = "back_48"
            } else {
                nextLensId = "back_24"
            }
            if selectedLensId != nextLensId {
                selectedLensId = nextLensId
            }
        }

        // 在虚拟多摄设备（builtInTripleCamera / builtInDualWideCamera）上直接调整 videoZoomFactor，全程不停止 Session、不拆装 Input
        sessionQueue.async { [weak self] in
            guard let self, let dev = self.videoDevice else { return }
            let targetNativeZ = self.nativeZoomFactor(forDisplayZoom: clamped, on: dev)
            do {
                try dev.lockForConfiguration()
                if animatedRamp {
                    dev.ramp(toVideoZoomFactor: targetNativeZ, withRate: 28.0)
                } else {
                    if dev.isRampingVideoZoom {
                        dev.cancelVideoZoomRamp()
                    }
                    dev.videoZoomFactor = targetNativeZ
                }
                dev.unlockForConfiguration()
            } catch {}
        }
    }

    private func nativeZoomFactor(forDisplayZoom z: Float, on device: AVCaptureDevice) -> CGFloat {
        let mult = Float(max(device.displayVideoZoomFactorMultiplier, 0.1))
        let raw = CGFloat(z / mult)
        let maxAllowed = min(device.maxAvailableVideoZoomFactor, device.activeFormat.videoMaxZoomFactor, 30.0)
        return min(max(raw, device.minAvailableVideoZoomFactor), maxAllowed)
    }

    private func attachLensLocked(_ lens: LensOption) {
        let targetDev: AVCaptureDevice?
        if lens.position == .front {
            targetDev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        } else {
            targetDev = preferredBackCameraDevice()
        }
        guard let dev = targetDev,
              let input = try? AVCaptureDeviceInput(device: dev) else { return }

        if session.outputs.contains(photoOutput) { session.removeOutput(photoOutput) }
        if let oldInput = videoInput { session.removeInput(oldInput) }
        if session.canAddInput(input) {
            session.addInput(input)
            videoInput = input
            videoDevice = dev
            activeDeviceType = dev.deviceType
        }
        let initialNativeZ = nativeZoomFactor(forDisplayZoom: displayZoom, on: dev)
        applyCaptureModeFormatAndColorSpaceLocked(on: dev, initialZoom: initialNativeZ)
        if dev.isVirtualDevice {
            do {
                try dev.lockForConfiguration()
                if dev.activePrimaryConstituentDeviceSwitchingBehavior != .unsupported {
                    dev.setPrimaryConstituentDeviceSwitchingBehavior(
                        .restricted,
                        restrictedSwitchingBehaviorConditions: [.videoZoomChanged]
                    )
                }
                dev.unlockForConfiguration()
            } catch {}
        }
        setupRotationAndSystemControlsLocked(for: dev)
        applyExposureOnDevice(dev)
        applyWhiteBalanceOnDevice(dev)
    }

    private func setupRotationAndSystemControlsLocked(for device: AVCaptureDevice) {
        if let conn = videoOutput.connection(with: .video) {
            if conn.isVideoRotationAngleSupported(90) {
                conn.videoRotationAngle = 90
            }
            if conn.isVideoMirroringSupported {
                conn.automaticallyAdjustsVideoMirroring = false
                conn.isVideoMirrored = (device.position == .front)
            }
            if conn.isVideoStabilizationSupported {
                conn.preferredVideoStabilizationMode = .standard
            }
        }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        self.rotationCoordinator = coordinator
        updateCaptureAngle(coordinator.videoRotationAngleForHorizonLevelCapture)

        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.new]) { [weak self] coord, _ in
            self?.updateCaptureAngle(coord.videoRotationAngleForHorizonLevelCapture)
        }

        if #available(iOS 18.0, *), session.supportsControls {
            for existing in session.controls {
                session.removeControl(existing)
            }
            let mult = Float(max(device.displayVideoZoomFactorMultiplier, 0.1))
            let sysZoom = AVCaptureSystemZoomSlider(device: device) { [weak self] z in
                guard let self else { return }
                let disp = Float(z) * mult
                DispatchQueue.main.async {
                    if abs(self.displayZoom - disp) > 0.01 {
                        self.displayZoom = disp
                    }
                }
            }
            if session.canAddControl(sysZoom) { session.addControl(sysZoom) }

            let sysEV = AVCaptureSystemExposureBiasSlider(device: device) { [weak self] bias in
                DispatchQueue.main.async {
                    self?.evBias = bias
                }
            }
            if session.canAddControl(sysEV) { session.addControl(sysEV) }
            session.setControlsDelegate(self, queue: sessionQueue)
        }
    }

    private func updateCaptureAngle(_ angle: CGFloat) {
        guard angle == 0 || angle == 90 || angle == 180 else { return }
        DispatchQueue.main.async {
            if !self.isRecording && self.captureAngle != angle {
                self.captureAngle = angle
            }
        }
    }

    // MARK: - 触屏对焦与测光

    func focusAndExpose(atNormalizedPortraitPoint portraitPoint: CGPoint, viewPoint: CGPoint) {
        let nx = min(max(portraitPoint.x, 0.0), 1.0)
        let ny = min(max(portraitPoint.y, 0.0), 1.0)
        let sensorPt = isFrontCamera
            ? CGPoint(x: ny, y: nx)
            : CGPoint(x: ny, y: 1.0 - nx)

        selectionFeedback.selectionChanged()
        focusReticleID &+= 1
        let currentID = focusReticleID
        focusReticlePoint = viewPoint
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            if self?.focusReticleID == currentID {
                self?.focusReticlePoint = nil
            }
        }

        sessionQueue.async { [weak self] in
            guard let self, let dev = self.videoDevice else { return }
            do {
                try dev.lockForConfiguration()
                if dev.isFocusPointOfInterestSupported {
                    dev.focusPointOfInterest = sensorPt
                    if dev.isFocusModeSupported(.continuousAutoFocus) {
                        dev.focusMode = .continuousAutoFocus
                    } else if dev.isFocusModeSupported(.autoFocus) {
                        dev.focusMode = .autoFocus
                    }
                }
                if !self.isExposureLocked && self.shutterDenom == 0 && self.isoValue == 0 && dev.isExposurePointOfInterestSupported {
                    dev.exposurePointOfInterest = sensorPt
                    if dev.isExposureModeSupported(.continuousAutoExposure) {
                        dev.exposureMode = .continuousAutoExposure
                    }
                }
                dev.unlockForConfiguration()
            } catch {}
        }
    }

    private func reconfigureDevice() {
        guard !isRecording, !isCapturingPhoto else { return }
        pendingSessionChanges += 1
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if let device = self.videoDevice {
                let nativeZ = self.nativeZoomFactor(forDisplayZoom: self.displayZoom, on: device)
                self.updateSessionConfiguration {
                    self.applyCaptureModeFormatAndColorSpaceLocked(on: device, initialZoom: nativeZ)
                    if let connection = self.videoOutput.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
                        connection.videoRotationAngle = 90
                    }
                    self.applyExposureOnDevice(device)
                    self.applyWhiteBalanceOnDevice(device)
                }
            }
            DispatchQueue.main.async { self.pendingSessionChanges -= 1 }
        }
    }

    private func updateSessionConfiguration(_ configure: () -> Void) {
        let wasRunning = session.isRunning
        if wasRunning { session.stopRunning() }
        videoOutputQueue.sync {}
        renderSemaphore.wait()
        renderSemaphore.wait()
        renderSemaphore.signal()
        renderSemaphore.signal()
        session.beginConfiguration()
        configure()
        session.commitConfiguration()
        if wasRunning { session.startRunning() }
    }

    private func applyCaptureModeFormatAndColorSpaceLocked(on device: AVCaptureDevice, initialZoom: CGFloat) {
        if session.outputs.contains(photoOutput) { session.removeOutput(photoOutput) }
        if captureMode == .video {
            applyFormatAndColorSpaceLocked(on: device, initialZoom: initialZoom)
        } else {
            applyPhotoFormatAndColorSpaceLocked(on: device, initialZoom: initialZoom)
        }
    }

    private func applyPhotoFormatAndColorSpaceLocked(on device: AVCaptureDevice, initialZoom: CGFloat) {
        let candidates = device.formats.filter { format in
            let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            return dimensions.width * 3 == dimensions.height * 4
                && format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }
                && !format.supportedMaxPhotoDimensions.isEmpty
        }
        guard let format = candidates.max(by: { a, b in
            let maxA = a.supportedMaxPhotoDimensions.map { Int64($0.width) * Int64($0.height) }.max() ?? 0
            let maxB = b.supportedMaxPhotoDimensions.map { Int64($0.width) * Int64($0.height) }.max() ?? 0
            if maxA != maxB { return maxA < maxB }
            let da = CMVideoFormatDescriptionGetDimensions(a.formatDescription)
            let db = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
            let distanceA = abs(Int(da.width) - 1920) + abs(Int(da.height) - 1440)
            let distanceB = abs(Int(db.width) - 1920) + abs(Int(db.height) - 1440)
            return distanceA > distanceB
        }) else {
            showToast(String(localized: "This camera does not support photo capture."))
            return
        }
        do {
            try device.lockForConfiguration()
            device.activeFormat = format
            device.activeColorSpace = format.supportedColorSpaces.contains(.P3_D65) ? .P3_D65 : .sRGB
            applyPhotoFrameRateOnLockedDevice(device)
            device.videoZoomFactor = min(max(initialZoom, device.minAvailableVideoZoomFactor), min(device.maxAvailableVideoZoomFactor, format.videoMaxZoomFactor, 30.0))
            device.unlockForConfiguration()
        } catch {
            showToast(String(localized: "Could not configure the camera. Try again."))
            return
        }
        photoOutput = AVCapturePhotoOutput()
        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
            photoOutput.maxPhotoQualityPrioritization = .quality
            configurePhotoCapabilities(on: device)
        }
        let available = videoOutput.availableVideoPixelFormatTypes
        let pixelFormat = available.contains(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
            ? kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange : kCVPixelFormatType_32BGRA
        currentOutputPixelFormat = pixelFormat
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: pixelFormat]
        DispatchQueue.main.async { self.isAppleLogActive = false }
    }

    private func applyPhotoFrameRateOnLockedDevice(_ device: AVCaptureDevice) {
        device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
        device.activeVideoMaxFrameDuration = .invalid
    }

    private func selectBestVideoFormat(
        from candidates: [AVCaptureDevice.Format],
        targetW: Int32,
        targetH: Int32,
        prefer10Bit: Bool
    ) -> AVCaptureDevice.Format? {
        let matchingDims = candidates.filter {
            let d = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
            return d.width == targetW && d.height == targetH
        }
        let pool = matchingDims.isEmpty ? candidates : matchingDims
        guard !pool.isEmpty else { return nil }

        // 优先挑选：1) 10-bit 像素格式（若开启 Log）；2) 传感器像素合并模式（isVideoBinned，降低 4K 发热与功耗）；3) 最高帧率 <= 60fps（避免误入 4K 120fps 慢动作高功耗档）
        return pool.max { a, b in
            let subA = CMFormatDescriptionGetMediaSubType(a.formatDescription)
            let subB = CMFormatDescriptionGetMediaSubType(b.formatDescription)
            let is10A = (subA == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange || subA == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange)
            let is10B = (subB == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange || subB == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange)
            if prefer10Bit && is10A != is10B {
                return !is10A && is10B
            }
            let maxFpsA = a.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
            let maxFpsB = b.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
            let normalRateA = maxFpsA <= 60.1
            let normalRateB = maxFpsB <= 60.1
            if normalRateA != normalRateB {
                return !normalRateA && normalRateB
            }
            if a.isVideoBinned != b.isVideoBinned {
                return !a.isVideoBinned && b.isVideoBinned
            }
            return maxFpsA < maxFpsB
        }
    }

    private func applyFormatAndColorSpaceLocked(on device: AVCaptureDevice, initialZoom: CGFloat) {
        let targetW: Int32 = is4K ? 3840 : 1920
        let targetH: Int32 = is4K ? 2160 : 1080
        let targetFPS = Double(fps)

        let matchFPS: (AVCaptureDevice.Format) -> Bool = { fmt in
            (fmt.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0) >= targetFPS - 0.1
        }

        var chosenFormat: AVCaptureDevice.Format? = nil
        var supportsLog = false

        if preferAppleLog {
            let logFormats = device.formats.filter { $0.supportedColorSpaces.contains(.appleLog) && matchFPS($0) }
            chosenFormat = selectBestVideoFormat(from: logFormats, targetW: targetW, targetH: targetH, prefer10Bit: true)
            supportsLog = (chosenFormat != nil)
        }

        if chosenFormat == nil {
            let stdFormats = device.formats.filter { matchFPS($0) }
            chosenFormat = selectBestVideoFormat(from: stdFormats, targetW: targetW, targetH: targetH, prefer10Bit: false) ?? device.activeFormat
        }

        do {
            try device.lockForConfiguration()
            if let fmt = chosenFormat {
                if device.activeFormat != fmt {
                    device.activeFormat = fmt
                }
                if supportsLog {
                    if device.activeColorSpace != .appleLog {
                        device.activeColorSpace = .appleLog
                    }
                } else if fmt.supportedColorSpaces.contains(.P3_D65) {
                    if device.activeColorSpace != .P3_D65 {
                        device.activeColorSpace = .P3_D65
                    }
                } else {
                    if device.activeColorSpace != .sRGB {
                        device.activeColorSpace = .sRGB
                    }
                }
                applyFrameRateOnLockedDevice(device)
                device.videoZoomFactor = min(max(initialZoom, device.minAvailableVideoZoomFactor), min(device.maxAvailableVideoZoomFactor, device.activeFormat.videoMaxZoomFactor, 30.0))
            }
            device.unlockForConfiguration()
        } catch {}

        let availTypes = videoOutput.availableVideoPixelFormatTypes
        let pxFormat: OSType
        if supportsLog && availTypes.contains(kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange) {
            pxFormat = kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        } else if availTypes.contains(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange) {
            pxFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        } else {
            pxFormat = kCVPixelFormatType_32BGRA
        }
        currentOutputPixelFormat = pxFormat
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: pxFormat]

        let isLogNow = (device.activeColorSpace == .appleLog)
        DispatchQueue.main.async {
            if self.isAppleLogActive != isLogNow {
                self.isAppleLogActive = isLogNow
            }
        }
    }

    private func applyFrameRate() {
        sessionQueue.async { [weak self] in
            guard let self, let dev = self.videoDevice else { return }
            do {
                try dev.lockForConfiguration()
                if self.captureMode == .photo { self.applyPhotoFrameRateOnLockedDevice(dev) }
                else { self.applyFrameRateOnLockedDevice(dev) }
                dev.unlockForConfiguration()
            } catch {}
        }
    }

    private func applyFrameRateOnLockedDevice(_ device: AVCaptureDevice) {
        let targetFPS = Double(fps)
        let ranges = device.activeFormat.videoSupportedFrameRateRanges
        guard let r = ranges.first(where: { $0.minFrameRate <= targetFPS && targetFPS <= $0.maxFrameRate })
            ?? ranges.max(by: { $0.maxFrameRate < $1.maxFrameRate }) else { return }
        let actual = min(max(targetFPS, r.minFrameRate), r.maxFrameRate)
        let dur = CMTime(value: 1, timescale: CMTimeScale(round(actual)))
        device.activeVideoMinFrameDuration = dur
        device.activeVideoMaxFrameDuration = lockFrameRate ? dur : .invalid
    }

    // MARK: - 原生曝光与白平衡

    private func applyExposure() {
        sessionQueue.async { [weak self] in
            guard let self, let dev = self.videoDevice else { return }
            self.applyExposureOnDevice(dev)
        }
    }

    private func applyExposureOnDevice(_ device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }

            let bias = min(max(evBias, device.minExposureTargetBias), device.maxExposureTargetBias)
            device.setExposureTargetBias(bias, completionHandler: nil)

            if isExposureLocked {
                if device.isExposureModeSupported(.locked) && device.exposureMode != .locked {
                    device.exposureMode = .locked
                }
                return
            }

            if shutterDenom == 0 && isoValue == 0 {
                if device.isExposureModeSupported(.continuousAutoExposure) && device.exposureMode != .continuousAutoExposure {
                    device.exposureMode = .continuousAutoExposure
                }
                return
            }

            guard device.isExposureModeSupported(.custom) else { return }
            let fmt = device.activeFormat
            let minS = CMTimeGetSeconds(fmt.minExposureDuration)
            let rawS = shutterDenom > 0 ? (1.0 / Double(shutterDenom)) : CMTimeGetSeconds(device.exposureDuration)
            if captureMode == .photo && rawS > (1.0 / 30.0) {
                device.activeVideoMinFrameDuration = .invalid
                device.activeVideoMaxFrameDuration = .invalid
            }
            let frameCapS = CMTimeGetSeconds(device.activeVideoMinFrameDuration)
            let maxS = captureMode == .photo
                ? min(CMTimeGetSeconds(fmt.maxExposureDuration), 0.5)
                : min(CMTimeGetSeconds(fmt.maxExposureDuration), frameCapS > 0 ? frameCapS : 1.0 / Double(max(fps, 24)))
            let dur = CMTimeMakeWithSeconds(min(max(rawS, minS), maxS), preferredTimescale: 1_000_000)

            let iso: Float
            if isoValue > 0 {
                iso = min(max(Float(isoValue), fmt.minISO), fmt.maxISO)
            } else {
                iso = AVCaptureDevice.currentISO
            }
            device.setExposureModeCustom(duration: dur, iso: iso, completionHandler: nil)
        } catch {}
    }

    private func applyWhiteBalance() {
        sessionQueue.async { [weak self] in
            guard let self, let dev = self.videoDevice else { return }
            self.applyWhiteBalanceOnDevice(dev)
        }
    }

    private func applyWhiteBalanceOnDevice(_ device: AVCaptureDevice) {
        guard !device.isAdjustingWhiteBalance else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }

            if isWBLocked {
                if device.isWhiteBalanceModeSupported(.locked) {
                    device.whiteBalanceMode = .locked
                }
                return
            }

            if wbKelvin <= 0 {
                if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    device.whiteBalanceMode = .continuousAutoWhiteBalance
                }
                return
            }

            guard device.isWhiteBalanceModeSupported(.locked) else { return }
            let tt = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: min(max(wbKelvin, 2500), 8000), tint: 0)
            let g = device.deviceWhiteBalanceGains(for: tt)
            let m = device.maxWhiteBalanceGain
            let safe = AVCaptureDevice.WhiteBalanceGains(
                redGain: min(max(g.redGain, 1.0), m),
                greenGain: min(max(g.greenGain, 1.0), m),
                blueGain: min(max(g.blueGain, 1.0), m)
            )
            device.setWhiteBalanceModeLocked(with: safe, completionHandler: nil)
        } catch {}
    }

    // MARK: - 照片拍摄与原生尺寸导出

    func setCaptureMode(_ mode: CaptureMode) {
        guard !isRecording, !isCapturingPhoto, !isChangingSession, captureMode != mode else { return }
        captureMode = mode
        reconfigureDevice()
    }

    func setPhotoDimension(_ dim: NativePhotoDimension) {
        guard !isCapturingPhoto, availablePhotoDimensions.contains(dim) else { return }
        selectedPhotoDimension = dim
    }

    func setPhotoCaptureFormat(_ format: PhotoCaptureFormat) {
        guard !isCapturingPhoto, availablePhotoCaptureFormats.contains(format) else { return }
        selectedPhotoCaptureFormat = format
        if format == .bayerRAW {
            let nativeDisplayZoom: Float = activeDeviceType == .builtInUltraWideCamera ? 0.5 : activeDeviceType == .builtInTelephotoCamera ? telephotoBaseZoom : 1.0
            setDisplayZoom(nativeDisplayZoom, allowLensSwitch: false)
        }
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoDevice else { return }
            self.configurePhotoCapabilities(on: device)
        }
    }

    @MainActor
    func applyExportPreset(_ preset: SocialExportPreset) {
        if preset.requiresProPurchase && !ProPurchaseManager.shared.isProUnlocked {
            showProPaywall = true
            return
        }
        selectedExportPreset = preset
        exportFileFormat = preset.format
        exportColorGamut = preset.gamut
        exportDimensionLimit = preset.dimension
        exportHDREnabled = preset.hdrEnabled
        showToast(String(format: NSLocalizedString("Switched to %@ export settings", comment: ""), preset.name))
    }

    enum PhotoSaveSpec: Equatable {
        case renderedOnly
        case appleProRaw
        case saveBoth
    }

    enum VideoSaveSpec: Equatable {
        case renderedOnly
        case appleLog10Bit
        case saveBoth
    }

    var currentPhotoSaveSpec: PhotoSaveSpec {
        if saveOriginalRawDNG { return .saveBoth }
        if selectedPhotoCaptureFormat == .proRAW { return .appleProRaw }
        return .renderedOnly
    }

    var currentVideoSaveSpec: VideoSaveSpec {
        if saveRawLogAlongside { return .saveBoth }
        if preferAppleLog { return .appleLog10Bit }
        return .renderedOnly
    }

    var photoSaveSpecShortBadge: String {
        switch currentPhotoSaveSpec {
        case .renderedOnly: return String(localized: "Processed")
        case .appleProRaw:  return "ProRaw"
        case .saveBoth:     return String(localized: "Both")
        }
    }

    var videoSaveSpecShortBadge: String {
        switch currentVideoSaveSpec {
        case .renderedOnly:  return String(localized: "Processed")
        case .appleLog10Bit: return "Log"
        case .saveBoth:      return String(localized: "Both")
        }
    }

    @MainActor
    func selectPhotoSaveSpec(_ spec: PhotoSaveSpec) {
        guard !isCapturingPhoto else { return }
        switch spec {
        case .renderedOnly:
            saveOriginalRawDNG = false
            setPhotoCaptureFormat(.heif)
        case .appleProRaw:
            saveOriginalRawDNG = false
            if availablePhotoCaptureFormats.contains(.proRAW) {
                setPhotoCaptureFormat(.proRAW)
            } else if availablePhotoCaptureFormats.contains(.bayerRAW) {
                setPhotoCaptureFormat(.bayerRAW)
            } else {
                setPhotoCaptureFormat(.heif)
            }
        case .saveBoth:
            if !ProPurchaseManager.shared.isProUnlocked {
                showProPaywall = true
                return
            }
            if availablePhotoCaptureFormats.contains(.proRAW) {
                setPhotoCaptureFormat(.proRAW)
            } else if availablePhotoCaptureFormats.contains(.bayerRAW) {
                setPhotoCaptureFormat(.bayerRAW)
            }
            saveOriginalRawDNG = true
            showToast(String(localized: "Processed photos and DNG originals will both be saved."))
        }
    }

    @MainActor
    func selectVideoSaveSpec(_ spec: VideoSaveSpec) {
        guard !isRecording else { return }
        switch spec {
        case .renderedOnly:
            saveRawLogAlongside = false
            preferAppleLog = false
        case .appleLog10Bit:
            saveRawLogAlongside = false
            preferAppleLog = true
        case .saveBoth:
            if !ProPurchaseManager.shared.isProUnlocked {
                showProPaywall = true
                return
            }
            preferAppleLog = true
            saveRawLogAlongside = true
            showToast(String(localized: "Processed and original Apple Log videos will both be saved."))
        }
    }

    @MainActor
    func setSaveRawLogAlongside(_ enabled: Bool) {
        if enabled && !ProPurchaseManager.shared.isProUnlocked {
            showProPaywall = true
            return
        }
        saveRawLogAlongside = enabled
        if enabled {
            showToast(String(localized: "Original Apple Log video will also be saved."))
        }
    }

    @MainActor
    var activePhotoRebateStyle: FilmRebateStyle {
        guard isImportMode || captureMode == .photo else { return .none }
        if filmRebateStyle.requiresProPurchase && !ProPurchaseManager.shared.isProUnlocked {
            return .none
        }
        return filmRebateStyle
    }

    var previewRebateFrameNumber: Int {
        if isImportMode && importedItems.count > 1 {
            return selectedImportedIndex + 1
        }
        return rebateFrameNumber
    }

    func resolvedRebateImprint(for film: FilmStockItem) -> String {
        let trimmed = customRebateImprint.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return trimmed.isEmpty ? FilmRebateCatalog.defaultEdgeImprint(for: film) : trimmed
    }

    @MainActor
    func selectFilmRebateStyle(_ style: FilmRebateStyle) {
        if style.requiresProPurchase && !ProPurchaseManager.shared.isProUnlocked {
            showProPaywall = true
            return
        }
        filmRebateStyle = style
    }

    func updateExportSpec(
        format: ExportFileFormat? = nil,
        gamut: ExportColorGamut? = nil,
        dimension: ExportDimensionLimit? = nil,
        hdrEnabled: Bool? = nil
    ) {
        if let format { exportFileFormat = format }
        if let gamut { exportColorGamut = gamut }
        if let dimension { exportDimensionLimit = dimension }
        if let hdrEnabled { exportHDREnabled = hdrEnabled }
        selectedExportPreset = SocialExportPreset.allCases.first {
            $0.format == exportFileFormat &&
            $0.gamut == exportColorGamut &&
            $0.dimension == exportDimensionLimit &&
            $0.hdrEnabled == exportHDREnabled
        }
    }

    private func configurePhotoCapabilities(on device: AVCaptureDevice) {
        guard session.outputs.contains(photoOutput) else { return }
        let rawDimensions = device.activeFormat.supportedMaxPhotoDimensions
        if let largest = rawDimensions.max(by: { Int64($0.width) * Int64($0.height) < Int64($1.width) * Int64($1.height) }) {
            if photoOutput.maxPhotoDimensions.width != largest.width || photoOutput.maxPhotoDimensions.height != largest.height {
                photoOutput.maxPhotoDimensions = largest
            }
        }
        photoOutput.isAppleProRAWEnabled = photoOutput.isAppleProRAWSupported

        var formats: [PhotoCaptureFormat] = [.heif]
        if photoOutput.availableRawPhotoPixelFormatTypes.contains(where: AVCapturePhotoOutput.isAppleProRAWPixelFormat) {
            formats.append(.proRAW)
        }
        if photoOutput.availableRawPhotoPixelFormatTypes.contains(where: AVCapturePhotoOutput.isBayerRAWPixelFormat) {
            formats.append(.bayerRAW)
        }

        var nativeDims: [NativePhotoDimension] = []
        for d in rawDimensions {
            let item = NativePhotoDimension(width: d.width, height: d.height)
            if item.megapixels >= 10 && !nativeDims.contains(item) {
                nativeDims.append(item)
            }
        }
        nativeDims.sort { Int64($0.width) * Int64($0.height) < Int64($1.width) * Int64($1.height) }
        if nativeDims.isEmpty {
            nativeDims = [NativePhotoDimension(width: 4032, height: 3024)]
        }

        DispatchQueue.main.async {
            self.availablePhotoCaptureFormats = formats
            if !formats.contains(self.selectedPhotoCaptureFormat) {
                self.selectedPhotoCaptureFormat = .heif
            }
            let filteredDims: [NativePhotoDimension]
            if self.selectedPhotoCaptureFormat == .bayerRAW {
                let bayer = nativeDims.filter { $0.megapixels <= 13 }
                filteredDims = bayer.isEmpty ? [nativeDims[0]] : bayer
            } else {
                filteredDims = nativeDims
            }
            self.availablePhotoDimensions = filteredDims
            if !filteredDims.contains(self.selectedPhotoDimension) {
                self.selectedPhotoDimension = filteredDims.last ?? filteredDims[0]
            }
        }
    }

    @MainActor
    func capturePhoto() {
        guard captureMode == .photo, !isRecording, !isCapturingPhoto, !isChangingSession else { return }
        isCapturingPhoto = true
        pendingLensSwitchWork?.cancel()

        let requestedFormat = selectedPhotoCaptureFormat
        let requestedDim = selectedPhotoDimension
        let angle = captureAngle
        var currentParams = params
        if shutterDenom > 0 || isoValue > 0 {
            currentParams.filmExposureEV += evBias
        }
        let fileFormat = exportFileFormat
        let colorGamut = exportColorGamut
        let dimLimit = exportDimensionLimit
        let hdrEnabled = exportHDREnabled
        let keepRawDNG = saveOriginalRawDNG
        let rebateStyle = activePhotoRebateStyle
        let rebateOrientation = filmRebateOrientation
        let safeFilmIdx = min(max(currentParams.filmIndex, 0), SpectralCatalog.films.count - 1)
        let activeFilm = SpectralCatalog.films[safeFilmIdx]
        let rebateText = resolvedRebateImprint(for: activeFilm)
        let rebateFrame = rebateFrameNumber
        let isMonochromeFilm = activeFilm.category == .blackAndWhite
        let basePresetLabel = selectedExportPreset?.name ?? "\(fileFormat.label) · \(colorGamut.shortLabel)"
        let presetLabel = rebateStyle == .none ? basePresetLabel : "\(rebateStyle.shortTag) · \(basePresetLabel)"

        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard self.session.isRunning,
                  let device = self.videoDevice,
                  let connection = self.photoOutput.connection(with: .video),
                  connection.isActive else {
                self.finishPhotoCapture(message: String(localized: "Camera is getting ready. Please wait."))
                return
            }

            let effectiveFormat: PhotoCaptureFormat = (requestedFormat == .proRAW && device.exposureMode == .custom) ? .heif : requestedFormat
            let settings: AVCapturePhotoSettings
            if effectiveFormat == .heif {
                let codec: AVVideoCodecType = self.photoOutput.availablePhotoCodecTypes.contains(.hevc) ? .hevc : .jpeg
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: codec])
                settings.photoQualityPrioritization = .quality
            } else {
                let rawPixelType = self.photoOutput.availableRawPhotoPixelFormatTypes.first {
                    effectiveFormat == .proRAW ? AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) : AVCapturePhotoOutput.isBayerRAWPixelFormat($0)
                }
                guard let rawPixelType else {
                    self.finishPhotoCapture(message: String(localized: "This camera does not support this RAW format."))
                    return
                }
                if effectiveFormat == .bayerRAW && abs(device.videoZoomFactor - 1.0) > 0.001 {
                    self.finishPhotoCapture(message: String(localized: "Bayer RAW requires the lens at its native 1× zoom."))
                    return
                }
                settings = AVCapturePhotoSettings(rawPixelFormatType: rawPixelType)
                settings.photoQualityPrioritization = effectiveFormat == .bayerRAW ? .speed : .quality
            }

            let supported = device.activeFormat.supportedMaxPhotoDimensions
            let targetCM = requestedDim.cmDimensions
            if supported.contains(where: { $0.width == targetCM.width && $0.height == targetCM.height }) {
                settings.maxPhotoDimensions = targetCM
            } else if let best = supported.max(by: { Int64($0.width) * Int64($0.height) < Int64($1.width) * Int64($1.height) }) {
                settings.maxPhotoDimensions = best
            }

            if connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = (device.position == .front)
            }

            let captureID = settings.uniqueID
            let processor = PhotoCaptureProcessor(
                onShutter: { [weak self] in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        self.shutterCurtainOpacity = 0.78
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                            self?.shutterCurtainOpacity = 0.0
                        }
                    }
                },
                completion: { [weak self] result in
                    guard let self else { return }
                    self.sessionQueue.async {
                        self.photoCaptures.removeValue(forKey: captureID)
                    }
                    self.photoQueue.async {
                        switch result {
                        case .success(let (data, isRaw)):
                            self.developAndSavePhoto(
                                data: data,
                                isRaw: isRaw,
                                params: currentParams,
                                fileFormat: fileFormat,
                                colorGamut: colorGamut,
                                dimensionLimit: dimLimit,
                                hdrEnabled: hdrEnabled,
                                keepRawDNG: keepRawDNG,
                                rebateStyle: rebateStyle,
                                rebateOrientation: rebateOrientation,
                                rebateText: rebateText,
                                rebateFrame: rebateFrame,
                                isMonochromeFilm: isMonochromeFilm,
                                presetLabel: presetLabel
                            )
                        case .failure:
                            self.finishPhotoCapture(message: String(localized: "Could not take the photo. Try again."))
                        }
                    }
                }
            )
            self.photoCaptures[captureID] = processor
            self.photoOutput.capturePhoto(with: settings, delegate: processor)
        }
    }

    private func developAndSavePhoto(
        data: Data,
        isRaw: Bool,
        params: SpectralFilmParameters,
        fileFormat: ExportFileFormat,
        colorGamut: ExportColorGamut,
        dimensionLimit: ExportDimensionLimit,
        hdrEnabled: Bool,
        keepRawDNG: Bool,
        rebateStyle: FilmRebateStyle,
        rebateOrientation: FilmRebateOrientation,
        rebateText: String,
        rebateFrame: Int,
        isMonochromeFilm: Bool,
        presetLabel: String
    ) {
        autoreleasepool {
            let inputCI: CIImage?
            if isRaw, let rawFilter = CIRAWFilter(imageData: data, identifierHint: UTType.dng.identifier) {
                rawFilter.extendedDynamicRangeAmount = hdrEnabled ? 1.0 : 0.0
                inputCI = rawFilter.outputImage
            } else {
                inputCI = CIImage(data: data, options: [.applyOrientationProperty: true, .expandToHDR: hdrEnabled])
            }
            guard let rawCI = inputCI,
                  let photoEngine = self.photoEngine,
                  let developed = photoEngine.renderStillPhoto(
                      inputCIImage: rawCI,
                      params: params,
                      outputDisplayP3: colorGamut == .displayP3,
                      preserveHDR: hdrEnabled
                  ) else {
                finishPhotoCapture(message: String(localized: "Could not process the film look. Try again."))
                return
            }

            let finalImage = FilmRebatePhotoCompositor.composeAndScale(
                developedPhoto: developed,
                dimensionLimit: dimensionLimit,
                style: rebateStyle,
                orientation: rebateOrientation,
                filmName: rebateText,
                frameNumber: rebateFrame,
                isMonochrome: isMonochromeFilm
            )

            guard let outColorSpace = CGColorSpace(name: colorGamut == .displayP3 ? CGColorSpace.displayP3 : CGColorSpace.sRGB) else {
                finishPhotoCapture(message: String(localized: "Could not configure the color gamut."))
                return
            }

            let sdrImage = finalImage.applyingFilter("CIColorClamp", parameters: [
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1)
            ])

            var repOptions: [CIImageRepresentationOption: Any] = [
                CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.96
            ]
            if hdrEnabled && fileFormat != .tiff16 {
                repOptions[.hdrImage] = finalImage
            }

            let encodedData: Data?
            switch fileFormat {
            case .heif:
                encodedData = photoCIContext.heifRepresentation(of: sdrImage, format: .RGBA8, colorSpace: outColorSpace, options: repOptions)
            case .jpeg:
                encodedData = photoCIContext.jpegRepresentation(of: sdrImage, colorSpace: outColorSpace, options: repOptions)
            case .tiff16:
                let tiffSpace = hdrEnabled
                    ? CGColorSpace(name: colorGamut == .displayP3 ? CGColorSpace.extendedLinearDisplayP3 : CGColorSpace.extendedLinearSRGB)!
                    : outColorSpace
                encodedData = photoCIContext.tiffRepresentation(
                    of: hdrEnabled ? finalImage : sdrImage,
                    format: hdrEnabled ? .RGBAh : .RGBA16,
                    colorSpace: tiffSpace,
                    options: [:]
                )
            }

            guard let encodedData else {
                finishPhotoCapture(message: String(localized: "Could not encode the photo."))
                return
            }

            let outW = Int(round(finalImage.extent.width))
            let outH = Int(round(finalImage.extent.height))
            let summary = String(format: NSLocalizedString("Saved %@×%@ · %@", comment: ""), String(outW), String(outH), presetLabel)

            PHPhotoLibrary.shared().performChanges({
                let opts = PHAssetResourceCreationOptions()
                opts.uniformTypeIdentifier = fileFormat.fileType.identifier
                opts.originalFilename = "SpektraVideo_\(UUID().uuidString).\(fileFormat.fileType.preferredFilenameExtension ?? "heic")"
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: encodedData, options: opts)

                if keepRawDNG && isRaw {
                    let rawOpts = PHAssetResourceCreationOptions()
                    rawOpts.uniformTypeIdentifier = UTType.dng.identifier
                    rawOpts.originalFilename = "SpektraVideo_\(UUID().uuidString).dng"
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: rawOpts)
                }
            }, completionHandler: { [weak self] success, _ in
                if success && rebateStyle != .none {
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.rebateFrameNumber = (self.rebateFrameNumber % 36) + 1
                    }
                }
                self?.finishPhotoCapture(message: success ? summary : String(localized: "Could not save. Check Photos access in Settings."))
            })
        }
    }

    private func finishPhotoCapture(message: String) {
        DispatchQueue.main.async {
            self.isCapturingPhoto = false
            self.showToast(message)
        }
    }

    // MARK: - 录制控制

    func toggleRecording() {
        guard captureMode == .video, !isChangingSession else { return }
        recordingLock.lock()
        let rec = isRecordingInternal
        recordingLock.unlock()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if rec { stopRecording() } else { startRecording() }
    }

    private func startRecording() {
        let angleNow = captureAngle
        recordingLock.lock()
        guard !isRecordingInternal else { recordingLock.unlock(); return }
        isRecordingInternal = true
        recordingAngleSnapshot = angleNow
        filmSessionStarted = false
        rawLogSessionStarted = false
        recordingStartPTS = .invalid
        recordingLock.unlock()

        DispatchQueue.main.async {
            self.isRecording = true
            self.telemetry.recordingSeconds = 0.0
            self.statusToast = nil
        }
    }

    private func stopRecording() {
        recordingLock.lock()
        guard isRecordingInternal else { recordingLock.unlock(); return }
        isRecordingInternal = false
        let writer = filmAssetWriter, vIn = filmVideoInput, aIn = filmAudioInput, url = filmOutputURL
        let rawWriter = rawLogAssetWriter, rawVIn = rawLogVideoInput, rawURL = rawLogOutputURL
        filmAssetWriter = nil; filmVideoInput = nil; filmAudioInput = nil; filmPixelBufferAdaptor = nil; filmOutputURL = nil
        rawLogAssetWriter = nil; rawLogVideoInput = nil; rawLogOutputURL = nil
        recordingLock.unlock()

        DispatchQueue.main.async { self.isRecording = false }

        videoOutputQueue.async { [weak self] in
            let group = DispatchGroup()
            var savedCount = 0

            if let writer, let url {
                group.enter()
                vIn?.markAsFinished(); aIn?.markAsFinished()
                writer.finishWriting {
                    if writer.status == .completed {
                        PHPhotoLibrary.shared().performChanges({
                            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                        }) { ok, _ in
                            if ok { savedCount += 1 }
                            try? FileManager.default.removeItem(at: url)
                            group.leave()
                        }
                    } else {
                        try? FileManager.default.removeItem(at: url)
                        group.leave()
                    }
                }
            }

            if let rawWriter, let rawURL {
                group.enter()
                rawVIn?.markAsFinished()
                rawWriter.finishWriting {
                    if rawWriter.status == .completed {
                        PHPhotoLibrary.shared().performChanges({
                            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: rawURL)
                        }) { ok, _ in
                            if ok { savedCount += 1 }
                            try? FileManager.default.removeItem(at: rawURL)
                            group.leave()
                        }
                    } else {
                        try? FileManager.default.removeItem(at: rawURL)
                        group.leave()
                    }
                }
            }

            group.notify(queue: .main) {
                guard let self else { return }
                self.showToast(savedCount > 0 ? String(localized: "Saved to Photos") : String(localized: "Could not save the video."))
            }
        }
    }

    private func showToast(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            self?.statusToast = text
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
                if self?.statusToast == text { self?.statusToast = nil }
            }
        }
    }

    private func writerTransform(for angle: CGFloat) -> CGAffineTransform {
        if angle == 0 { return CGAffineTransform(rotationAngle: -.pi / 2.0) }
        if angle == 180 { return CGAffineTransform(rotationAngle: .pi / 2.0) }
        return .identity
    }

    private func ensureWritersConfigured(width: Int, height: Int, pts: CMTime, angle: CGFloat) {
        if filmAssetWriter != nil { return }

        let ts = Int(Date().timeIntervalSince1970 * 1000)
        let filmURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("SpektraVideo_\(ts).mov")
        try? FileManager.default.removeItem(at: filmURL)
        guard let writer = try? AVAssetWriter(outputURL: filmURL, fileType: .mov) else { return }

        let is4KNow = max(width, height) >= 3840
        let targetBps = codecPreset.targetBitrate(is4K: is4KNow, fps: fps)
        let transform = writerTransform(for: angle)

        let p3ColorProps: [String: Any] = [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_P3_D65,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
        ]

        var vSettings: [String: Any]
        if codecPreset == .proRes422 {
            vSettings = [
                AVVideoCodecKey: AVVideoCodecType.proRes422,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoColorPropertiesKey: p3ColorProps
            ]
            if !writer.canApply(outputSettings: vSettings, forMediaType: .video) {
                vSettings = [
                    AVVideoCodecKey: AVVideoCodecType.hevc,
                    AVVideoWidthKey: width,
                    AVVideoHeightKey: height,
                    AVVideoColorPropertiesKey: p3ColorProps,
                    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: targetBps]
                ]
            }
        } else {
            vSettings = [
                AVVideoCodecKey: AVVideoCodecType.hevc,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoColorPropertiesKey: p3ColorProps,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: targetBps]
            ]
        }

        let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: vSettings)
        vInput.expectsMediaDataInRealTime = true
        vInput.transform = transform

        let sourceBufAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vInput, sourcePixelBufferAttributes: sourceBufAttrs)
        if writer.canAdd(vInput) { writer.add(vInput) }

        let aSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 44100.0,
            AVEncoderBitRateKey: 128_000
        ]
        let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: aSettings)
        aInput.expectsMediaDataInRealTime = true
        if writer.canAdd(aInput) { writer.add(aInput) }

        writer.startWriting()
        writer.startSession(atSourceTime: pts)

        self.filmAssetWriter = writer
        self.filmVideoInput = vInput
        self.filmAudioInput = aInput
        self.filmPixelBufferAdaptor = adaptor
        self.filmOutputURL = filmURL
        self.filmSessionStarted = true
        self.recordingStartPTS = pts

        if saveRawLogAlongside {
            let rawURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppleLogRaw_\(ts).mov")
            try? FileManager.default.removeItem(at: rawURL)
            if let rWriter = try? AVAssetWriter(outputURL: rawURL, fileType: .mov) {
                let rawVSettings: [String: Any] = [
                    AVVideoCodecKey: AVVideoCodecType.hevc,
                    AVVideoWidthKey: width,
                    AVVideoHeightKey: height,
                    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: max(targetBps, 60_000_000)]
                ]
                let rVInput = AVAssetWriterInput(mediaType: .video, outputSettings: rawVSettings)
                rVInput.expectsMediaDataInRealTime = true
                rVInput.transform = transform
                if rWriter.canAdd(rVInput) {
                    rWriter.add(rVInput)
                    rWriter.startWriting()
                    rWriter.startSession(atSourceTime: pts)
                    self.rawLogAssetWriter = rWriter
                    self.rawLogVideoInput = rVInput
                    self.rawLogOutputURL = rawURL
                    self.rawLogSessionStarted = true
                }
            }
        }
    }
}

@available(iOS 18.0, *)
extension LogCameraController: AVCaptureSessionControlsDelegate {
    func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}
    func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {}
}

extension LogCameraController: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioOutput {
            recordingLock.lock()
            let active = isRecordingInternal && filmSessionStarted
            let aInput = filmAudioInput
            recordingLock.unlock()
            if active, let aInput, aInput.isReadyForMoreMediaData {
                aInput.append(sampleBuffer)
            }
            return
        }

        paramsLock.lock()
        let importingNow = isImportModeSnapshot
        paramsLock.unlock()
        guard !importingNow,
              output === videoOutput,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let engine = self.engine else { return }

        if renderSemaphore.wait(timeout: .now()) != .success { return }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)

        var isLogFrame = false
        var isBT2020Frame = false
        var colorSpaceName = "Display P3"
        if let dev = self.videoDevice {
            if dev.activeColorSpace == .appleLog {
                isLogFrame = true
                isBT2020Frame = true
                colorSpaceName = "ITU-R BT.2020"
            } else if dev.activeColorSpace == .P3_D65 {
                colorSpaceName = "Display P3"
            } else {
                colorSpaceName = "sRGB"
            }
        }
        let colorMeta = FrameColorMetadata(isAppleLog: isLogFrame, isBT2020: isBT2020Frame, inputColorSpaceName: colorSpaceName)

        paramsLock.lock()
        let currentParams = paramsSnapshot
        paramsLock.unlock()

        recordingLock.lock()
        let recRequested = isRecordingInternal
        let angleSnapshot = recordingAngleSnapshot
        recordingLock.unlock()

        var recordDestPB: CVPixelBuffer? = nil
        var activeAdaptor: AVAssetWriterInputPixelBufferAdaptor? = nil
        var activeFilmVIn: AVAssetWriterInput? = nil
        var recElapsed: Double = 0.0
        var recActive = false

        if recRequested {
            ensureWritersConfigured(width: w, height: h, pts: pts, angle: angleSnapshot)
            recordingLock.lock()
            if isRecordingInternal && filmSessionStarted {
                recActive = true
                activeAdaptor = filmPixelBufferAdaptor
                activeFilmVIn = filmVideoInput
                if recordingStartPTS.isValid {
                    recElapsed = max(CMTimeGetSeconds(CMTimeSubtract(pts, recordingStartPTS)), 0.0)
                }
                if let rIn = rawLogVideoInput, rawLogSessionStarted, rIn.isReadyForMoreMediaData {
                    rIn.append(sampleBuffer)
                }
            }
            recordingLock.unlock()

            if recActive, let adaptor = activeAdaptor, let vIn = activeFilmVIn, vIn.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool {
                var outPB: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outPB)
                recordDestPB = outPB
            }
        }

        engine.renderFrame(
            sampleBuffer: pixelBuffer,
            colorMeta: colorMeta,
            params: currentParams,
            recordingDestinationBuffer: recordDestPB
        ) { [weak self] outTex, _ in
            guard let self else { return }
            defer { self.renderSemaphore.signal() }

            self.paramsLock.lock()
            let stillCameraMode = !self.isImportModeSnapshot
            self.paramsLock.unlock()
            if stillCameraMode, let outTex {
                self.canvasCoordinator?.present(texture: outTex)
            }

            if recActive, let recPB = recordDestPB, let adaptor = activeAdaptor, let vIn = activeFilmVIn {
                self.videoOutputQueue.async {
                    self.recordingLock.lock()
                    let stillRec = self.isRecordingInternal && self.filmSessionStarted
                    self.recordingLock.unlock()
                    if stillRec && vIn.isReadyForMoreMediaData {
                        adaptor.append(recPB, withPresentationTime: pts)
                    }
                }
            }

            self.frameCountForUI &+= 1
            if self.frameCountForUI % 18 == 0, let dev = self.videoDevice {
                let t = max(CMTimeGetSeconds(dev.exposureDuration), 1e-5)
                let s = Int(round(dev.iso))
                let denom = max(Int(round(1.0 / t)), 1)
                let fNum = dev.lensAperture
                var kVal = 5200
                let gains = dev.deviceWhiteBalanceGains
                let maxG = dev.maxWhiteBalanceGain
                if gains.redGain >= 1.0 && gains.greenGain >= 1.0 && gains.blueGain >= 1.0 &&
                   gains.redGain <= maxG && gains.greenGain <= maxG && gains.blueGain <= maxG {
                    let tt = dev.temperatureAndTintValues(for: gains)
                    if tt.temperature.isFinite {
                        kVal = Int(round(min(max(tt.temperature, 2000), 10000)) / 50.0) * 50
                    }
                }
                DispatchQueue.main.async {
                    if self.telemetry.liveISO != s { self.telemetry.liveISO = s }
                    if self.telemetry.liveShutterDenom != denom { self.telemetry.liveShutterDenom = denom }
                    if abs(self.telemetry.liveAperture - fNum) > 0.05 { self.telemetry.liveAperture = fNum }
                    if self.telemetry.liveKelvin != kVal { self.telemetry.liveKelvin = kVal }
                    if recActive {
                        self.telemetry.recordingSeconds = recElapsed
                    }
                }
            }
        }
    }
}


// MARK: - 相册 / 文件 / 文件夹照片与相机 RAW 导入冲印管线

extension LogCameraController: PHPickerViewControllerDelegate, UIDocumentPickerDelegate {
    static let rawExtensions: Set<String> = [
        "dng", "arw", "cr2", "cr3", "nef", "nrw", "raf", "rw2",
        "orf", "pef", "srw", "3fr", "iiq", "erf", "kdc", "mos",
        "mrw", "raw", "rwl", "x3f"
    ]
    static let flatImageExtensions: Set<String> = [
        "heic", "heif", "avif", "jpg", "jpeg", "png", "tif", "tiff", "webp", "bmp"
    ]
    static let supportedImportExtensions: Set<String> = rawExtensions.union(flatImageExtensions)

    private static let linearProPhotoSpace: CGColorSpace? = {
        let d50: [CGFloat] = [0.9642, 1.0000, 0.8249]
        let black: [CGFloat] = [0, 0, 0]
        let gamma: [CGFloat] = [1, 1, 1]
        let primaries: [CGFloat] = [
            0.7976749, 0.2880402, 0.0000000,
            0.1351917, 0.7118741, 0.0000000,
            0.0313534, 0.0000857, 0.8252100
        ]
        return d50.withUnsafeBufferPointer { wp in
            black.withUnsafeBufferPointer { bp in
                gamma.withUnsafeBufferPointer { gp in
                    primaries.withUnsafeBufferPointer { mp in
                        CGColorSpace(
                            calibratedRGBWhitePoint: wp.baseAddress!,
                            blackPoint: bp.baseAddress,
                            gamma: gp.baseAddress!,
                            matrix: mp.baseAddress
                        )
                    }
                }
            }
        }
    }()

    var currentImportedItem: ImportedPhotoItem? {
        guard isImportMode,
              selectedImportedIndex >= 0,
              selectedImportedIndex < importedItems.count else {
            return nil
        }
        return importedItems[selectedImportedIndex]
    }

    var currentImportedAspectRatio: CGFloat? {
        currentImportedItem?.aspectRatio
    }

    private var stagedImportDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("SpektraImported", isDirectory: true)
    }

    func cleanStagedImportDirectory() {
        try? FileManager.default.removeItem(at: stagedImportDirectory)
    }

    private func releaseSecurityScopedURLs() {
        for url in activeSecurityScopedURLs {
            url.stopAccessingSecurityScopedResource()
        }
        activeSecurityScopedURLs.removeAll()
    }

    @MainActor
    private func topPresenterViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = activeScene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
            ?? activeScene?.windows.first?.rootViewController else {
            return nil
        }
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }

    private func presentPicker(_ picker: UIViewController) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.activeDrawer = nil
            guard let host = self.topPresenterViewController() else { return }
            if host.presentedViewController != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                    self?.topPresenterViewController()?.present(picker, animated: true)
                }
            } else {
                host.present(picker, animated: true)
            }
        }
    }

    func presentPhotosImportPicker() {
        guard !isRecording, !isLoadingImport, !isDevelopingImport else { return }
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 0
        config.preferredAssetRepresentationMode = .current
        config.selection = .ordered
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        presentPicker(picker)
    }

    func presentFilesImportPicker() {
        guard !isRecording, !isLoadingImport, !isDevelopingImport else { return }
        var types: [UTType] = [.image, .rawImage]
        for ext in Self.rawExtensions.sorted() {
            if let t = UTType(filenameExtension: ext) ?? UTType(filenameExtension: ext, conformingTo: .data),
               !types.contains(t) {
                types.append(t)
            }
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types)
        picker.allowsMultipleSelection = true
        picker.delegate = self
        presentPicker(picker)
    }

    func presentFolderImportPicker() {
        guard !isRecording, !isLoadingImport, !isDevelopingImport else { return }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.allowsMultipleSelection = true
        picker.delegate = self
        presentPicker(picker)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard !results.isEmpty else { return }

        DispatchQueue.main.async {
            self.isLoadingImport = true
        }

        let dir = stagedImportDirectory
        importLoadQueue.async { [weak self] in
            guard let self else { return }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            let group = DispatchGroup()
            let lock = NSLock()
            var stagedByIndex: [Int: (URL, String)] = [:]

            for (idx, item) in results.enumerated() {
                let provider = item.itemProvider
                let preferredId: String
                if let rawId = provider.registeredTypeIdentifiers.first(where: { id in
                    UTType(id)?.conforms(to: .rawImage) == true
                }) {
                    preferredId = rawId
                } else if provider.hasItemConformingToTypeIdentifier(UTType.rawImage.identifier) {
                    preferredId = UTType.rawImage.identifier
                } else if let imgId = provider.registeredTypeIdentifiers.first(where: { id in
                    UTType(id)?.conforms(to: .image) == true
                }) {
                    preferredId = imgId
                } else {
                    continue
                }

                group.enter()
                let suggested = provider.suggestedName
                provider.loadFileRepresentation(forTypeIdentifier: preferredId) { tempURL, _ in
                    defer { group.leave() }
                    guard let tempURL else { return }
                    let ext = tempURL.pathExtension.isEmpty
                        ? (UTType(preferredId)?.preferredFilenameExtension ?? "heic")
                        : tempURL.pathExtension
                    let dst = dir.appendingPathComponent(String(format: "%04d_%@.%@", idx, UUID().uuidString, ext))
                    do {
                        try FileManager.default.copyItem(at: tempURL, to: dst)
                        let name = suggested ?? tempURL.deletingPathExtension().lastPathComponent
                        lock.lock()
                        stagedByIndex[idx] = (dst, name)
                        lock.unlock()
                    } catch {}
                }
            }

            group.wait()
            let ordered = stagedByIndex.keys.sorted().compactMap { stagedByIndex[$0] }
            guard !ordered.isEmpty else {
                DispatchQueue.main.async {
                    self.isLoadingImport = false
                    self.showToast(String(localized: "Could not load the photo."))
                }
                return
            }
            self.loadImportedEntries(
                ordered.map { (url: $0.0, name: $0.1, isStagedTemp: true) },
                newScopedRoots: []
            )
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard !urls.isEmpty else { return }

        DispatchQueue.main.async {
            self.isLoadingImport = true
        }

        importLoadQueue.async { [weak self] in
            guard let self else { return }
            var scopedRoots: [URL] = []
            var entries: [(url: URL, name: String, isStagedTemp: Bool)] = []
            var seenPaths = Set<String>()

            for picked in urls {
                if picked.startAccessingSecurityScopedResource() {
                    scopedRoots.append(picked)
                }
                let isDir = ((try? picked.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true) || picked.hasDirectoryPath
                if isDir {
                    if let enumerator = FileManager.default.enumerator(
                        at: picked,
                        includingPropertiesForKeys: [.isRegularFileKey, .isHiddenKey],
                        options: [.skipsHiddenFiles, .skipsPackageDescendants]
                    ) {
                        var folderURLs: [URL] = []
                        for case let fileURL as URL in enumerator {
                            let ext = fileURL.pathExtension.lowercased()
                            guard Self.supportedImportExtensions.contains(ext) else { continue }
                            folderURLs.append(fileURL)
                        }
                        folderURLs.sort {
                            $0.path.localizedStandardCompare($1.path) == .orderedAscending
                        }
                        for fileURL in folderURLs {
                            let canonical = fileURL.standardizedFileURL.path
                            if seenPaths.insert(canonical).inserted {
                                entries.append((fileURL, fileURL.deletingPathExtension().lastPathComponent, false))
                            }
                        }
                    }
                } else {
                    let ext = picked.pathExtension.lowercased()
                    let supported = Self.supportedImportExtensions.contains(ext)
                        || (UTType(filenameExtension: ext)?.conforms(to: .image) == true)
                        || (UTType(filenameExtension: ext)?.conforms(to: .rawImage) == true)
                    if supported {
                        let canonical = picked.standardizedFileURL.path
                        if seenPaths.insert(canonical).inserted {
                            entries.append((picked, picked.deletingPathExtension().lastPathComponent, false))
                        }
                    }
                }
            }

            guard !entries.isEmpty else {
                for u in scopedRoots { u.stopAccessingSecurityScopedResource() }
                DispatchQueue.main.async {
                    self.isLoadingImport = false
                    self.showToast(String(localized: "No supported photos or RAW files found."))
                }
                return
            }

            self.loadImportedEntries(entries, newScopedRoots: scopedRoots)
        }
    }

    private func loadImportedEntries(
        _ entries: [(url: URL, name: String, isStagedTemp: Bool)],
        newScopedRoots: [URL]
    ) {
        let eagerThumbnailLimit = 16
        var built: [ImportedPhotoItem] = []
        built.reserveCapacity(entries.count)
        for (idx, entry) in entries.enumerated() {
            autoreleasepool {
                if let item = Self.makeImportedPhotoItem(
                    url: entry.url,
                    displayName: entry.name,
                    isStagedTemp: entry.isStagedTemp,
                    includeThumbnail: idx < eagerThumbnailLimit
                ) {
                    built.append(item)
                }
            }
        }

        guard !built.isEmpty else {
            for u in newScopedRoots { u.stopAccessingSecurityScopedResource() }
            DispatchQueue.main.async {
                self.isLoadingImport = false
                self.showToast(String(localized: "Could not load the photo."))
            }
            return
        }

        let deferredItems = Array(built.dropFirst(eagerThumbnailLimit)).map { (id: $0.id, url: $0.url) }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if !self.isImportMode {
                self.savedCameraEVBias = self.evBias
                self.savedCameraWBKelvin = self.wbKelvin
                self.savedCameraWBLocked = self.isWBLocked
                self.savedCameraLiveKelvin = self.telemetry.liveKelvin
                self.savedCameraCaptureAngle = self.captureAngle
            }

            let previousTempURLs = self.importedItems.filter(\.isStagedTemp).map(\.url)
            self.releaseSecurityScopedURLs()
            self.activeSecurityScopedURLs = newScopedRoots
            for oldTemp in previousTempURLs {
                try? FileManager.default.removeItem(at: oldTemp)
            }

            self.importStateLock.lock()
            self.importSessionGen &+= 1
            let activeBatchGen = self.importSessionGen
            self.importStateLock.unlock()

            self.sessionQueue.async { [weak self] in
                guard let self else { return }
                if self.session.isRunning {
                    self.session.stopRunning()
                }
            }

            if let drawer = self.activeDrawer, drawer == .lensZoom || drawer == .shutter || drawer == .iso {
                self.activeDrawer = nil
            }
            self.focusReticlePoint = nil
            self.importedItems = built
            self.selectedImportedIndex = 0
            self.captureAngle = 90
            self.isImportMode = true
            self.wbKelvin = 0
            self.evBias = 0
            self.isLoadingImport = false
            self.telemetry.liveKelvin = Int(round(built[0].asShotKelvin / 50.0)) * 50
            self.scheduleImportPreviewRender(reloadSource: true)

            if !deferredItems.isEmpty {
                self.populateDeferredThumbnails(deferredItems, expectedGen: activeBatchGen)
            }
        }
    }

    private func populateDeferredThumbnails(_ targets: [(id: UUID, url: URL)], expectedGen: UInt64) {
        importLoadQueue.async { [weak self] in
            guard let self else { return }
            var batch: [(UUID, UIImage)] = []
            batch.reserveCapacity(8)

            let flushBatch = { [weak self] (pairs: [(UUID, UIImage)]) in
                guard !pairs.isEmpty else { return }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.isImportMode else { return }
                    let map = Dictionary(uniqueKeysWithValues: pairs)
                    for idx in self.importedItems.indices {
                        if let thumb = map[self.importedItems[idx].id] {
                            self.importedItems[idx].thumbnail = thumb
                        }
                    }
                }
            }

            for target in targets {
                self.importStateLock.lock()
                let stillSameBatch = self.isImportModeSnapshot && self.importSessionGen >= expectedGen
                self.importStateLock.unlock()
                guard stillSameBatch else { return }

                var loadedThumb: UIImage?
                autoreleasepool {
                    if let readableURL = Self.ensureUbiquitousFileAvailable(target.url),
                       let src = CGImageSourceCreateWithURL(readableURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) {
                        loadedThumb = Self.loadThumbnailImage(from: src)
                    }
                }
                if let loadedThumb {
                    batch.append((target.id, loadedThumb))
                    if batch.count >= 8 {
                        let copy = batch
                        batch.removeAll(keepingCapacity: true)
                        flushBatch(copy)
                    }
                }
            }
            flushBatch(batch)
        }
    }

    func selectImportedPhoto(at index: Int) {
        guard isImportMode,
              index >= 0,
              index < importedItems.count,
              index != selectedImportedIndex else {
            return
        }
        importStateLock.lock()
        importSessionGen &+= 1
        importStateLock.unlock()
        selectedImportedIndex = index
        let item = importedItems[index]
        if wbKelvin == 0 {
            telemetry.liveKelvin = Int(round(item.asShotKelvin / 50.0)) * 50
        }
        scheduleImportPreviewRender(reloadSource: true)
    }

    func exitImportMode() {
        guard isImportMode else { return }
        importStateLock.lock()
        importSessionGen &+= 1
        importNeedsSourceReload = false
        importNeedsPreviewRender = false
        importStateLock.unlock()

        let tempURLs = importedItems.filter(\.isStagedTemp).map(\.url)
        isImportMode = false
        captureAngle = savedCameraCaptureAngle
        importedItems.removeAll()
        selectedImportedIndex = 0
        importDevelopProgress = nil
        telemetry.liveKelvin = savedCameraLiveKelvin
        isWBLocked = savedCameraWBLocked
        wbKelvin = savedCameraWBKelvin
        evBias = savedCameraEVBias
        if activeDrawer == .evBias || activeDrawer == .whiteBalance {
            activeDrawer = nil
        }

        canvasCoordinator?.clear()
        releaseSecurityScopedURLs()
        importLoadQueue.async {
            for u in tempURLs {
                try? FileManager.default.removeItem(at: u)
            }
        }
        importRenderQueue.async { [weak self] in
            self?.engine?.clearImportedPreviewTextures()
        }
        sessionQueue.async { [weak self] in
            guard let self, !self.isImportModeSnapshot else { return }
            self.setupSessionIfNeeded()
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    private static func ensureUbiquitousFileAvailable(_ url: URL) -> URL? {
        if let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
           values.isUbiquitousItem == true,
           values.ubiquitousItemDownloadingStatus != .current {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            var coordError: NSError?
            var resolvedURL: URL?
            let coordinator = NSFileCoordinator(filePresenter: nil)
            coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordError) { newURL in
                resolvedURL = newURL
            }
            if coordError != nil {
                return nil
            }
            return resolvedURL ?? url
        }
        return url
    }

    private static func loadThumbnailImage(from src: CGImageSource) -> UIImage? {
        let fastOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: false,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 160
        ]
        if let embedded = CGImageSourceCreateThumbnailAtIndex(src, 0, fastOpts as CFDictionary) {
            return UIImage(cgImage: embedded)
        }
        let decodeOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 160
        ]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(src, 0, decodeOpts as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: decoded)
    }

    private static func makeImportedPhotoItem(
        url: URL,
        displayName: String,
        isStagedTemp: Bool,
        includeThumbnail: Bool
    ) -> ImportedPhotoItem? {
        guard let readableURL = ensureUbiquitousFileAvailable(url) else { return nil }

        let ext = readableURL.pathExtension.lowercased()
        let isRaw = rawExtensions.contains(ext) || (UTType(filenameExtension: ext)?.conforms(to: .rawImage) == true)
        guard let src = CGImageSourceCreateWithURL(readableURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }

        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let exif = props?[kCGImagePropertyExifDictionary] as? [CFString: Any]
        var w = props?[kCGImagePropertyPixelWidth] as? Int
            ?? exif?[kCGImagePropertyExifPixelXDimension] as? Int
            ?? 0
        var h = props?[kCGImagePropertyPixelHeight] as? Int
            ?? exif?[kCGImagePropertyExifPixelYDimension] as? Int
            ?? 0
        let orient = props?[kCGImagePropertyOrientation] as? UInt32 ?? 1
        if orient >= 5 && orient <= 8 {
            swap(&w, &h)
        }
        if (w <= 0 || h <= 0), isRaw, let rf = CIRAWFilter(imageURL: readableURL) {
            let ns = rf.nativeSize
            if ns.width > 0, ns.height > 0 {
                w = Int(round(ns.width))
                h = Int(round(ns.height))
                if orient >= 5 && orient <= 8 {
                    swap(&w, &h)
                }
            }
        }

        let focalText: String = {
            if let f35 = exif?[kCGImagePropertyExifFocalLenIn35mmFilm] as? Double, f35 > 0 {
                return "\(Int(round(f35)))mm"
            }
            if let f = exif?[kCGImagePropertyExifFocalLength] as? Double, f > 0 {
                return "\(Int(round(f)))mm"
            }
            return "—"
        }()

        let shutterText: String = {
            guard let t = exif?[kCGImagePropertyExifExposureTime] as? Double, t > 0 else { return "—" }
            if t < 0.4 {
                return "1/\(max(Int(round(1.0 / t)), 1))"
            }
            return String(format: "%.1fs", t)
        }()

        let isoText: String = {
            if let arr = exif?[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber], let first = arr.first {
                return "\(first.intValue)"
            }
            return "—"
        }()

        let thumbImg = includeThumbnail ? loadThumbnailImage(from: src) : nil
        let badge = ext.isEmpty ? (isRaw ? "RAW" : "IMG") : ext.uppercased()

        return ImportedPhotoItem(
            id: UUID(),
            url: readableURL,
            displayName: displayName,
            formatBadge: badge,
            isRaw: isRaw,
            isStagedTemp: isStagedTemp,
            pixelWidth: w,
            pixelHeight: h,
            exifFocalText: focalText,
            exifShutterText: shutterText,
            exifISOText: isoText,
            thumbnail: thumbImg,
            asShotKelvin: 5200,
            rawBaselineLiftEV: 0.0,
            isCalibrated: !isRaw
        )
    }

    func scheduleImportPreviewRender(reloadSource: Bool) {
        importStateLock.lock()
        if reloadSource { importNeedsSourceReload = true }
        importNeedsPreviewRender = true
        let shouldLaunch = !importWorkerRunning
        if shouldLaunch { importWorkerRunning = true }
        importStateLock.unlock()

        guard shouldLaunch else { return }
        importRenderQueue.async { [weak self] in
            self?.runImportPreviewLoop()
        }
    }

    private func runImportPreviewLoop() {
        while true {
            importStateLock.lock()
            let doReload = importNeedsSourceReload
            let doRender = importNeedsPreviewRender
            let gen = importSessionGen
            importNeedsSourceReload = false
            importNeedsPreviewRender = false
            if !doReload && !doRender {
                importWorkerRunning = false
                importStateLock.unlock()
                return
            }
            importStateLock.unlock()

            var snapshotItem: ImportedPhotoItem?
            var snapshotIndex: Int = 0
            var snapshotWB: Float = 0
            var snapshotEV: Float = 0
            var snapshotParams = SpectralFilmParameters()
            var stillImporting = false

            DispatchQueue.main.sync {
                stillImporting = self.isImportMode
                snapshotIndex = self.selectedImportedIndex
                if stillImporting, snapshotIndex >= 0, snapshotIndex < self.importedItems.count {
                    snapshotItem = self.importedItems[snapshotIndex]
                }
                snapshotWB = self.wbKelvin
                snapshotEV = self.evBias
                snapshotParams = self.params
            }

            guard stillImporting, var activeItem = snapshotItem, let engine = self.engine else {
                continue
            }

            if doReload {
                var reloadSuccess = false
                autoreleasepool {
                    if let decoded = self.decodeImportedImages(
                        for: activeItem,
                        wbKelvin: snapshotWB,
                        preserveHDR: true,
                        previewMaxEdge: 2400
                    ) {
                        let linExt = decoded.linearImage.extent
                        let fullW = activeItem.pixelWidth > 0 ? activeItem.pixelWidth : Int(round(linExt.width))
                        let fullH = activeItem.pixelHeight > 0 ? activeItem.pixelHeight : Int(round(linExt.height))
                        if !activeItem.isCalibrated || activeItem.pixelWidth <= 0 || activeItem.pixelHeight <= 0 {
                            activeItem.asShotKelvin = decoded.asShotKelvin
                            activeItem.rawBaselineLiftEV = decoded.rawBaselineLiftEV
                            activeItem.isCalibrated = true
                            let updatedItem = ImportedPhotoItem(
                                id: activeItem.id,
                                url: activeItem.url,
                                displayName: activeItem.displayName,
                                formatBadge: activeItem.formatBadge,
                                isRaw: activeItem.isRaw,
                                isStagedTemp: activeItem.isStagedTemp,
                                pixelWidth: fullW,
                                pixelHeight: fullH,
                                exifFocalText: activeItem.exifFocalText,
                                exifShutterText: activeItem.exifShutterText,
                                exifISOText: activeItem.exifISOText,
                                thumbnail: activeItem.thumbnail,
                                asShotKelvin: decoded.asShotKelvin,
                                rawBaselineLiftEV: decoded.rawBaselineLiftEV,
                                isCalibrated: true
                            )
                            activeItem = updatedItem
                            let capturedIdx = snapshotIndex
                            DispatchQueue.main.async {
                                guard self.isImportMode,
                                      capturedIdx < self.importedItems.count,
                                      self.importedItems[capturedIdx].id == updatedItem.id else { return }
                                self.importedItems[capturedIdx] = updatedItem
                                if self.wbKelvin == 0 && self.selectedImportedIndex == capturedIdx {
                                    self.telemetry.liveKelvin = Int(round(updatedItem.asShotKelvin / 50.0)) * 50
                                }
                            }
                        }
                        reloadSuccess = engine.prepareImportedPreviewTextures(
                            linearImage: decoded.linearImage,
                            displayImage: decoded.displayImage,
                            maxLongEdge: 2400
                        )
                    }
                }
                if !reloadSuccess {
                    engine.clearImportedPreviewTextures()
                    self.canvasCoordinator?.clear()
                    self.showToast(String(localized: "Could not load the photo."))
                    continue
                }
            }

            var effectiveParams = snapshotParams
            effectiveParams.filmExposureEV += snapshotEV + activeItem.rawBaselineLiftEV

            let sema = DispatchSemaphore(value: 0)
            var renderedTex: MTLTexture?
            engine.renderImportedPreview(params: effectiveParams) { tex in
                renderedTex = tex
                sema.signal()
            }
            sema.wait()

            importStateLock.lock()
            let currentGen = importSessionGen
            importStateLock.unlock()

            if currentGen == gen, let outTex = renderedTex {
                canvasCoordinator?.present(texture: outTex)
            }
        }
    }

    private func decodeImportedImages(
        for item: ImportedPhotoItem,
        wbKelvin: Float,
        preserveHDR: Bool,
        previewMaxEdge: CGFloat?
    ) -> (linearImage: CIImage, displayImage: CIImage, asShotKelvin: Float, rawBaselineLiftEV: Float)? {
        guard let readableURL = Self.ensureUbiquitousFileAvailable(item.url) else {
            return nil
        }

        if item.isRaw, let linearFilter = CIRAWFilter(imageURL: readableURL) {
            let asShotTemp = linearFilter.neutralTemperature.isFinite && linearFilter.neutralTemperature > 1500
                ? min(max(linearFilter.neutralTemperature, 2000), 12000)
                : 5200

            let lensCorr = linearFilter.isLensCorrectionSupported
            linearFilter.isLensCorrectionEnabled = lensCorr
            linearFilter.isDraftModeEnabled = false
            linearFilter.boostAmount = 0
            linearFilter.boostShadowAmount = 0
            linearFilter.localToneMapAmount = 0
            linearFilter.isGamutMappingEnabled = false
            linearFilter.extendedDynamicRangeAmount = preserveHDR ? 1.0 : 0.0

            if let maxEdge = previewMaxEdge {
                let nativeMax = max(linearFilter.nativeSize.width, linearFilter.nativeSize.height)
                if nativeMax > maxEdge && nativeMax > 0 {
                    linearFilter.scaleFactor = Float(min(max(maxEdge / nativeMax, 0.125), 1.0))
                }
            }
            if wbKelvin > 0 {
                linearFilter.neutralTemperature = wbKelvin
            }

            guard let linearCI = linearFilter.outputImage else { return nil }

            var displayCI = linearCI
            let calibrationScale: Float = previewMaxEdge != nil ? linearFilter.scaleFactor : 0.125
            if previewMaxEdge != nil || !item.isCalibrated, let dispFilter = CIRAWFilter(imageURL: readableURL) {
                dispFilter.isLensCorrectionEnabled = lensCorr
                dispFilter.isDraftModeEnabled = false
                dispFilter.scaleFactor = calibrationScale
                if let outDisp = dispFilter.outputImage {
                    displayCI = outDisp
                }
            }

            let liftEV: Float
            if item.isCalibrated {
                liftEV = item.rawBaselineLiftEV
            } else if wbKelvin > 0, let asShotLinFilter = CIRAWFilter(imageURL: readableURL) {
                asShotLinFilter.isLensCorrectionEnabled = lensCorr
                asShotLinFilter.isDraftModeEnabled = false
                asShotLinFilter.boostAmount = 0
                asShotLinFilter.boostShadowAmount = 0
                asShotLinFilter.localToneMapAmount = 0
                asShotLinFilter.isGamutMappingEnabled = false
                asShotLinFilter.extendedDynamicRangeAmount = preserveHDR ? 1.0 : 0.0
                asShotLinFilter.scaleFactor = calibrationScale
                let refLin = asShotLinFilter.outputImage ?? linearCI
                liftEV = measureRawBaselineLiftEV(linearImage: refLin, displayImage: displayCI)
            } else {
                liftEV = measureRawBaselineLiftEV(linearImage: linearCI, displayImage: displayCI)
            }
            return (linearCI, displayCI, asShotTemp, liftEV)
        }

        let opts: [CIImageOption: Any] = [
            .applyOrientationProperty: true,
            .expandToHDR: preserveHDR
        ]
        guard var baseCI = CIImage(contentsOf: readableURL, options: opts) else {
            return nil
        }

        if baseCI.colorSpace == nil,
           let src = CGImageSourceCreateWithURL(readableURL as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            let isFloat = props[kCGImagePropertyIsFloat] as? Bool ?? false
            let depth = props[kCGImagePropertyDepth] as? Int ?? 8
            if (isFloat || depth >= 16), let lp = Self.linearProPhotoSpace {
                baseCI = baseCI.matchedToWorkingSpace(from: lp) ?? baseCI
            }
        }

        let displayCI = baseCI
        var linearCI = baseCI
        if wbKelvin > 0 {
            let tt = CIFilter.temperatureAndTint()
            tt.inputImage = linearCI
            tt.neutral = CIVector(x: CGFloat(wbKelvin), y: 0)
            tt.targetNeutral = CIVector(x: 5200, y: 0)
            if let adapted = tt.outputImage {
                linearCI = adapted
            }
        }
        return (linearCI, displayCI, 5200, 0.0)
    }

    private func measureRawBaselineLiftEV(linearImage: CIImage, displayImage: CIImage) -> Float {
        guard let linearP3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) else { return 0.0 }
        let side = 24
        let linExt = linearImage.extent
        let dispExt = displayImage.extent
        guard linExt.width > 1, linExt.height > 1, dispExt.width > 1, dispExt.height > 1 else { return 0.0 }

        let linSmall = linearImage
            .transformed(by: CGAffineTransform(translationX: -linExt.minX, y: -linExt.minY))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(side) / linExt.width, y: CGFloat(side) / linExt.height))
        let dispSmall = displayImage
            .transformed(by: CGAffineTransform(translationX: -dispExt.minX, y: -dispExt.minY))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(side) / dispExt.width, y: CGFloat(side) / dispExt.height))

        var linBuf = [Float](repeating: 0, count: side * side * 4)
        var dispBuf = [Float](repeating: 0, count: side * side * 4)
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        photoCIContext.render(linSmall, toBitmap: &linBuf, rowBytes: side * 16, bounds: rect, format: .RGBAf, colorSpace: linearP3)
        photoCIContext.render(dispSmall, toBitmap: &dispBuf, rowBytes: side * 16, bounds: rect, format: .RGBAf, colorSpace: linearP3)

        var ratios: [Float] = []
        ratios.reserveCapacity(side * side)
        for i in 0..<(side * side) {
            let yL = 0.2126 * linBuf[4 * i] + 0.7152 * linBuf[4 * i + 1] + 0.0722 * linBuf[4 * i + 2]
            let yD = 0.2126 * dispBuf[4 * i] + 0.7152 * dispBuf[4 * i + 1] + 0.0722 * dispBuf[4 * i + 2]
            if yL > 0.004 && yD > 0.008 && yD < 0.82 && yL.isFinite && yD.isFinite {
                ratios.append(yD / yL)
            }
        }
        guard !ratios.isEmpty else { return 0.0 }
        ratios.sort()
        let medianRatio = ratios[ratios.count / 2]
        guard medianRatio > 0.1, medianRatio.isFinite else { return 0.0 }
        return min(max(log2(medianRatio), -0.8), 2.0)
    }

    // MARK: - 导入照片 / RAW 全尺寸冲印导出（单张与批量）

    @MainActor
    func saveCurrentImportedPhoto() {
        guard isImportMode,
              !isDevelopingImport,
              selectedImportedIndex >= 0,
              selectedImportedIndex < importedItems.count else {
            return
        }
        let item = importedItems[selectedImportedIndex]
        developAndSaveImportedBatch([item])
    }

    @MainActor
    func saveAllImportedPhotos() {
        guard isImportMode, !isDevelopingImport, !importedItems.isEmpty else { return }
        developAndSaveImportedBatch(importedItems)
    }

    @MainActor
    private func developAndSaveImportedBatch(_ items: [ImportedPhotoItem]) {
        guard !items.isEmpty else { return }
        isDevelopingImport = true
        importDevelopProgress = items.count > 1 ? "1/\(items.count)" : nil
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        let baseParams = params
        let currentEV = evBias
        let currentWB = wbKelvin
        let fileFormat = exportFileFormat
        let colorGamut = exportColorGamut
        let dimLimit = exportDimensionLimit
        let hdrEnabled = exportHDREnabled
        let rebateStyle = activePhotoRebateStyle
        let rebateOrientation = filmRebateOrientation
        let safeFilmIdx = min(max(baseParams.filmIndex, 0), SpectralCatalog.films.count - 1)
        let activeFilm = SpectralCatalog.films[safeFilmIdx]
        let rebateText = resolvedRebateImprint(for: activeFilm)
        let singleRebateFrame = previewRebateFrameNumber
        let isMonochromeFilm = activeFilm.category == .blackAndWhite
        let basePresetLabel = selectedExportPreset?.name ?? "\(fileFormat.label) · \(colorGamut.shortLabel)"
        let presetLabel = rebateStyle == .none ? basePresetLabel : "\(rebateStyle.shortTag) · \(basePresetLabel)"

        ensurePhotosAddAuthorization { [weak self] authorized in
            guard let self else { return }
            guard authorized else {
                DispatchQueue.main.async {
                    self.isDevelopingImport = false
                    self.importDevelopProgress = nil
                    self.showToast(String(localized: "Could not save. Check Photos access in Settings."))
                }
                return
            }

            self.photoQueue.async {
                var savedCount = 0
                var lastWidth = 0
                var lastHeight = 0

                for (idx, item) in items.enumerated() {
                    if items.count > 1 {
                        let progressText = "\(idx + 1)/\(items.count)"
                        DispatchQueue.main.async {
                            self.importDevelopProgress = progressText
                        }
                    }

                    var encodedPayload: Data?
                    autoreleasepool {
                        guard let decoded = self.decodeImportedImages(
                            for: item,
                            wbKelvin: currentWB,
                            preserveHDR: hdrEnabled,
                            previewMaxEdge: nil
                        ),
                        let photoEngine = self.photoEngine else {
                            return
                        }

                        if !item.isCalibrated {
                            let itemID = item.id
                            let measuredKelvin = decoded.asShotKelvin
                            let measuredLift = decoded.rawBaselineLiftEV
                            DispatchQueue.main.async {
                                guard self.isImportMode,
                                      let foundIdx = self.importedItems.firstIndex(where: { $0.id == itemID }) else { return }
                                self.importedItems[foundIdx].asShotKelvin = measuredKelvin
                                self.importedItems[foundIdx].rawBaselineLiftEV = measuredLift
                                self.importedItems[foundIdx].isCalibrated = true
                            }
                        }

                        var itemParams = baseParams
                        itemParams.filmExposureEV += currentEV + decoded.rawBaselineLiftEV

                        guard var developed = photoEngine.renderStillPhoto(
                            inputCIImage: decoded.linearImage,
                            params: itemParams,
                            outputDisplayP3: colorGamut == .displayP3,
                            preserveHDR: hdrEnabled
                        ) else {
                            return
                        }

                        let itemFrameNumber = items.count > 1 ? (idx + 1) : singleRebateFrame
                        developed = FilmRebatePhotoCompositor.composeAndScale(
                            developedPhoto: developed,
                            dimensionLimit: dimLimit,
                            style: rebateStyle,
                            orientation: rebateOrientation,
                            filmName: rebateText,
                            frameNumber: itemFrameNumber,
                            isMonochrome: isMonochromeFilm
                        )

                        guard let outColorSpace = CGColorSpace(
                            name: colorGamut == .displayP3 ? CGColorSpace.displayP3 : CGColorSpace.sRGB
                        ) else {
                            return
                        }

                        let sdrImage = developed.applyingFilter("CIColorClamp", parameters: [
                            "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                            "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1)
                        ])

                        var repOptions: [CIImageRepresentationOption: Any] = [
                            CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.96
                        ]
                        if hdrEnabled && fileFormat != .tiff16 {
                            repOptions[.hdrImage] = developed
                        }

                        switch fileFormat {
                        case .heif:
                            encodedPayload = self.photoCIContext.heifRepresentation(
                                of: sdrImage,
                                format: .RGBA8,
                                colorSpace: outColorSpace,
                                options: repOptions
                            )
                        case .jpeg:
                            encodedPayload = self.photoCIContext.jpegRepresentation(
                                of: sdrImage,
                                colorSpace: outColorSpace,
                                options: repOptions
                            )
                        case .tiff16:
                            let tiffSpace = hdrEnabled
                                ? CGColorSpace(name: colorGamut == .displayP3 ? CGColorSpace.extendedLinearDisplayP3 : CGColorSpace.extendedLinearSRGB)!
                                : outColorSpace
                            encodedPayload = self.photoCIContext.tiffRepresentation(
                                of: hdrEnabled ? developed : sdrImage,
                                format: hdrEnabled ? .RGBAh : .RGBA16,
                                colorSpace: tiffSpace,
                                options: [:]
                            )
                        }

                        lastWidth = Int(round(developed.extent.width))
                        lastHeight = Int(round(developed.extent.height))
                    }

                    if let data = encodedPayload {
                        let saveSema = DispatchSemaphore(value: 0)
                        var saveOK = false
                        let ext = fileFormat.fileType.preferredFilenameExtension ?? "heic"
                        let cleanStem = item.displayName.isEmpty ? "SpektraPrint" : item.displayName
                        PHPhotoLibrary.shared().performChanges({
                            let opts = PHAssetResourceCreationOptions()
                            opts.uniformTypeIdentifier = fileFormat.fileType.identifier
                            opts.originalFilename = "\(cleanStem)_Spektra.\(ext)"
                            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: opts)
                        }, completionHandler: { success, _ in
                            saveOK = success
                            saveSema.signal()
                        })
                        saveSema.wait()
                        if saveOK { savedCount += 1 }
                    }
                }

                DispatchQueue.main.async {
                    self.isDevelopingImport = false
                    self.importDevelopProgress = nil
                    if savedCount > 0 && items.count == 1 && rebateStyle != .none && self.importedItems.count <= 1 {
                        self.rebateFrameNumber = (self.rebateFrameNumber % 36) + 1
                    }
                    let failedCount = items.count - savedCount
                    if savedCount == 0 {
                        self.showToast(String(localized: "Could not process the film look. Try again."))
                    } else if items.count == 1 {
                        let msg = String(
                            format: NSLocalizedString("Saved %@×%@ · %@", comment: ""),
                            String(lastWidth),
                            String(lastHeight),
                            presetLabel
                        )
                        self.showToast(msg)
                    } else if failedCount > 0 {
                        let msg = String(
                            format: NSLocalizedString("Saved %@ photos (%@ failed)", comment: ""),
                            String(savedCount),
                            String(failedCount)
                        )
                        self.showToast(msg)
                    } else {
                        let msg = String(
                            format: NSLocalizedString("Saved %@ photos · %@", comment: ""),
                            String(savedCount),
                            presetLabel
                        )
                        self.showToast(msg)
                    }
                }
            }
        }
    }

    private func ensurePhotosAddAuthorization(completion: @escaping (Bool) -> Void) {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        switch status {
        case .authorized, .limited:
            completion(true)
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { newStatus in
                completion(newStatus == .authorized || newStatus == .limited)
            }
        default:
            completion(false)
        }
    }
}
