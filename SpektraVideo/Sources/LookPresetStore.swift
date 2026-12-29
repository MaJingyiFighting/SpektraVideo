import Foundation

/// 胶片风格参数快照（仅保存胶片、相纸、反差、柔光、光晕、颗粒与暗房影调；不含 135/120 边框及硬件曝光参数）
struct FilmLookSnapshot: Codable, Equatable {
    var filmId: String
    var paperId: String
    var bwGradeIndex: Int
    var filmExposureEV: Float
    var printExposureEV: Float
    var magentaFilterShift: Float
    var yellowFilterShift: Float
    var halationAmount: Float
    var grainAmount: Float
    var diffusionFamilyRaw: Int
    var diffusionStrength: Float

    init(from params: SpectralFilmParameters) {
        let safeFilmIdx = min(max(params.filmIndex, 0), max(SpectralCatalog.films.count - 1, 0))
        let film = SpectralCatalog.films[safeFilmIdx]
        let safePaperIdx = min(max(params.paperIndex, 0), max(SpectralCatalog.papers.count - 1, 0))
        let paper = SpectralCatalog.papers[safePaperIdx]

        self.filmId = film.id
        self.paperId = paper.id
        self.bwGradeIndex = min(max(params.bwGradeIndex, 0), max(SpectralCatalog.bwGrades.count - 1, 0))
        self.filmExposureEV = Self.clamp(params.filmExposureEV, min: -2.5, max: 2.5)
        self.printExposureEV = Self.clamp(params.printExposureEV, min: -1.5, max: 1.5)
        self.magentaFilterShift = Self.clamp(params.magentaFilterShift, min: -25.0, max: 25.0)
        self.yellowFilterShift = Self.clamp(params.yellowFilterShift, min: -25.0, max: 25.0)
        self.halationAmount = Self.clamp(params.halationAmount, min: 0.0, max: 2.0)
        self.grainAmount = Self.clamp(params.grainAmount, min: 0.0, max: 2.0)
        self.diffusionFamilyRaw = params.diffusionFamily.rawValue
        self.diffusionStrength = Self.clamp(params.diffusionStrength, min: 0.125, max: 2.0)
    }

    func applying(to base: SpectralFilmParameters) -> SpectralFilmParameters {
        var next = base
        let resolvedFilmIdx = SpectralCatalog.filmIndex(for: filmId) ?? 0
        let film = SpectralCatalog.films[resolvedFilmIdx]
        next.filmIndex = resolvedFilmIdx

        if film.category == .blackAndWhite {
            next.paperIndex = SpectralCatalog.paperIndex(for: film.defaultPaperId) ?? base.paperIndex
        } else if let resolvedPaperIdx = SpectralCatalog.paperIndex(for: paperId),
                  !SpectralCatalog.papers[resolvedPaperIdx].isMonochrome {
            next.paperIndex = resolvedPaperIdx
        } else if let defaultPaperIdx = SpectralCatalog.paperIndex(for: film.defaultPaperId) {
            next.paperIndex = defaultPaperIdx
        }

        next.bwGradeIndex = min(max(bwGradeIndex, 0), max(SpectralCatalog.bwGrades.count - 1, 0))
        next.filmExposureEV = Self.clamp(filmExposureEV, min: -2.5, max: 2.5)
        next.printExposureEV = Self.clamp(printExposureEV, min: -1.5, max: 1.5)
        next.magentaFilterShift = Self.clamp(magentaFilterShift, min: -25.0, max: 25.0)
        next.yellowFilterShift = Self.clamp(yellowFilterShift, min: -25.0, max: 25.0)
        next.halationAmount = Self.clamp(halationAmount, min: 0.0, max: 2.0)
        next.grainAmount = Self.clamp(grainAmount, min: 0.0, max: 2.0)
        next.diffusionFamily = DiffusionFilterFamily(rawValue: diffusionFamilyRaw) ?? .off
        next.diffusionStrength = Self.clamp(diffusionStrength, min: 0.125, max: 2.0)
        return next
    }

    func matches(_ params: SpectralFilmParameters) -> Bool {
        let current = FilmLookSnapshot(from: params)
        guard filmId == current.filmId else { return false }

        let film = SpectralCatalog.film(for: filmId)
        let cat = film?.category ?? .colorNegative

        switch cat {
        case .blackAndWhite:
            guard bwGradeIndex == current.bwGradeIndex else { return false }
        case .colorNegative, .cinemaNegative:
            guard paperId == current.paperId else { return false }
            guard Self.approxEqual(magentaFilterShift, current.magentaFilterShift, eps: 0.05),
                  Self.approxEqual(yellowFilterShift, current.yellowFilterShift, eps: 0.05) else {
                return false
            }
        case .slidePositive:
            break
        }

        guard Self.approxEqual(filmExposureEV, current.filmExposureEV, eps: 0.01),
              Self.approxEqual(printExposureEV, current.printExposureEV, eps: 0.01),
              Self.approxEqual(halationAmount, current.halationAmount, eps: 0.01),
              Self.approxEqual(grainAmount, current.grainAmount, eps: 0.01),
              diffusionFamilyRaw == current.diffusionFamilyRaw else {
            return false
        }

        if diffusionFamilyRaw != DiffusionFilterFamily.off.rawValue {
            guard Self.approxEqual(diffusionStrength, current.diffusionStrength, eps: 0.01) else {
                return false
            }
        }
        return true
    }

    var filmItem: FilmStockItem? {
        SpectralCatalog.film(for: filmId)
    }

    var paperItem: PrintMediumItem? {
        SpectralCatalog.paper(for: paperId)
    }

    var hasToneOrOpticsTweaks: Bool {
        abs(filmExposureEV) > 0.02
            || abs(printExposureEV) > 0.02
            || abs(magentaFilterShift) > 0.2
            || abs(yellowFilterShift) > 0.2
            || abs(halationAmount - 1.0) > 0.02
            || abs(grainAmount - 1.0) > 0.02
            || diffusionFamilyRaw != DiffusionFilterFamily.off.rawValue
    }

    var compactSummary: String {
        guard let film = filmItem else { return filmId }
        switch film.category {
        case .blackAndWhite:
            let safeGrade = min(max(bwGradeIndex, 0), max(SpectralCatalog.bwGrades.count - 1, 0))
            let gradeStr = String(format: NSLocalizedString("Grade %@", comment: ""), SpectralCatalog.bwGrades[safeGrade])
            return "\(film.shortName) · \(gradeStr)"
        case .slidePositive:
            return film.shortName
        case .colorNegative, .cinemaNegative:
            let paperName = paperItem?.shortName ?? ""
            return paperName.isEmpty ? film.shortName : "\(film.shortName) · \(paperName)"
        }
    }

    private static func clamp(_ value: Float, min lo: Float, max hi: Float) -> Float {
        guard value.isFinite else { return lo }
        return Swift.min(Swift.max(value, lo), hi)
    }

    private static func approxEqual(_ a: Float, _ b: Float, eps: Float) -> Bool {
        abs(a - b) <= eps
    }
}

struct FilmLookPreset: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var look: FilmLookSnapshot
    let createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        look: FilmLookSnapshot,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.look = look
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var isCinema: Bool {
        look.filmItem?.isCinema ?? false
    }
}

private struct StoredLookLibrary: Codable {
    var schemaVersion: Int = 1
    var presets: [FilmLookPreset] = []
    var lastLook: FilmLookSnapshot? = nil
    var lastActivePresetId: UUID? = nil
}

/// 纯本机风格预设与上次拍摄参数持久化管理器（零联网，原子写入 Application Support）
final class LookPresetStore: ObservableObject {
    @Published private(set) var presets: [FilmLookPreset] = []

    private(set) var lastLook: FilmLookSnapshot?
    private(set) var lastActivePresetId: UUID?

    private let fileURL: URL
    private let ioQueue = DispatchQueue(label: "app.spektravideo.lookPresets.io", qos: .utility)
    private var pendingSaveWork: DispatchWorkItem?

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL()
        loadFromDisk()
    }

    static func defaultFileURL() -> URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        return appSupport
            .appendingPathComponent("SpektraVideo", isDirectory: true)
            .appendingPathComponent("look_presets.json")
    }

    func suggestedName(for params: SpectralFilmParameters) -> String {
        FilmLookSnapshot(from: params).compactSummary
    }

    func preset(withId id: UUID?) -> FilmLookPreset? {
        guard let id else { return nil }
        return presets.first(where: { $0.id == id })
    }

    @discardableResult
    func saveNewPreset(name rawName: String, from params: SpectralFilmParameters) -> FilmLookPreset {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? suggestedName(for: params) : trimmed
        let snapshot = FilmLookSnapshot(from: params)
        let preset = FilmLookPreset(name: finalName, look: snapshot)
        presets.insert(preset, at: 0)
        lastLook = snapshot
        lastActivePresetId = preset.id
        persistNow()
        return preset
    }

    func updatePreset(id: UUID, from params: SpectralFilmParameters) {
        guard let idx = presets.firstIndex(where: { $0.id == id }) else { return }
        let snapshot = FilmLookSnapshot(from: params)
        presets[idx].look = snapshot
        presets[idx].updatedAt = Date()
        lastLook = snapshot
        lastActivePresetId = id
        persistNow()
    }

    func renamePreset(id: UUID, to rawName: String) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = presets.firstIndex(where: { $0.id == id }) else { return }
        presets[idx].name = trimmed
        presets[idx].updatedAt = Date()
        persistNow()
    }

    func deletePreset(id: UUID) {
        presets.removeAll(where: { $0.id == id })
        if lastActivePresetId == id {
            lastActivePresetId = nil
        }
        persistNow()
    }

    func scheduleSaveLastLook(_ params: SpectralFilmParameters, activePresetId: UUID?) {
        let snapshot = FilmLookSnapshot(from: params)
        lastLook = snapshot
        lastActivePresetId = activePresetId
        let library = StoredLookLibrary(
            schemaVersion: 1,
            presets: presets,
            lastLook: lastLook,
            lastActivePresetId: lastActivePresetId
        )

        pendingSaveWork?.cancel()
        let work = DispatchWorkItem { [fileURL] in
            Self.writeLibrary(library, to: fileURL)
        }
        pendingSaveWork = work
        ioQueue.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func persistNow() {
        pendingSaveWork?.cancel()
        let library = StoredLookLibrary(
            schemaVersion: 1,
            presets: presets,
            lastLook: lastLook,
            lastActivePresetId: lastActivePresetId
        )
        let targetURL = fileURL
        ioQueue.async {
            Self.writeLibrary(library, to: targetURL)
        }
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let library = try? decoder.decode(StoredLookLibrary.self, from: data) else { return }
        self.presets = library.presets
        self.lastLook = library.lastLook
        self.lastActivePresetId = library.lastActivePresetId
    }

    private static func writeLibrary(_ library: StoredLookLibrary, to url: URL) {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(library) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
