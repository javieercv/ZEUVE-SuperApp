import Foundation
import ZEUVECore

public enum ConverterExecutionKind: String, Codable, Sendable, Equatable, Hashable {
    case copy
    case nativeImage
    case ffmpeg
    case nativePDFToImages
    case nativePDFToText
    case nativeImagesToPDF
    case pandoc

    public var displayName: String {
        switch self {
        case .copy: return "Copia directa"
        case .nativeImage: return "Imagen con macOS"
        case .ffmpeg: return "FFmpeg"
        case .nativePDFToImages: return "PDF a imágenes"
        case .nativePDFToText: return "Texto del PDF"
        case .nativeImagesToPDF: return "Imágenes a PDF"
        case .pandoc: return "Pandoc"
        }
    }
}

public struct ConversionPlanItem: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let sources: [ConverterInputItem]
    public let operation: ConversionOperation
    public let targetFormat: ConverterFormat
    public let executionKind: ConverterExecutionKind
    public let destinationRelativePath: String
    public let estimatedOutputBytes: Int64?
    public let warnings: [String]

    public init(
        id: UUID = UUID(),
        sources: [ConverterInputItem],
        operation: ConversionOperation,
        targetFormat: ConverterFormat,
        executionKind: ConverterExecutionKind,
        destinationRelativePath: String,
        estimatedOutputBytes: Int64?,
        warnings: [String] = []
    ) {
        self.id = id
        self.sources = sources
        self.operation = operation
        self.targetFormat = targetFormat
        self.executionKind = executionKind
        self.destinationRelativePath = destinationRelativePath
        self.estimatedOutputBytes = estimatedOutputBytes
        self.warnings = warnings
    }
}

public struct ConversionPlan: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let revision: UInt64
    public let createdAt: Date
    public let items: [ConversionPlanItem]
    public let outputFolder: URL
    public let options: ConverterOperationOptions
    public let warnings: [String]
    public let estimatedOutputBytes: Int64?
    public let availableOutputBytes: Int64?
    public let safetyMarginBytes: Int64?
    public let containsArchiveEntries: Bool

    public var estimatedRequiredWithMargin: Int64? {
        guard let estimatedOutputBytes else { return nil }
        return estimatedOutputBytes.addingReportingOverflow(safetyMarginBytes ?? 0).overflow
            ? Int64.max
            : estimatedOutputBytes + (safetyMarginBytes ?? 0)
    }

    public var mayHaveInsufficientSpace: Bool {
        guard let required = estimatedRequiredWithMargin, let availableOutputBytes else { return false }
        return required > availableOutputBytes
    }

    public init(
        id: UUID = UUID(),
        revision: UInt64,
        createdAt: Date = Date(),
        items: [ConversionPlanItem],
        outputFolder: URL,
        options: ConverterOperationOptions,
        warnings: [String],
        estimatedOutputBytes: Int64?,
        availableOutputBytes: Int64? = nil,
        safetyMarginBytes: Int64? = nil,
        containsArchiveEntries: Bool
    ) {
        self.id = id
        self.revision = revision
        self.createdAt = createdAt
        self.items = items
        self.outputFolder = outputFolder.standardizedFileURL
        self.options = options
        self.warnings = warnings
        self.estimatedOutputBytes = estimatedOutputBytes
        self.availableOutputBytes = availableOutputBytes
        self.safetyMarginBytes = safetyMarginBytes
        self.containsArchiveEntries = containsArchiveEntries
    }
}

public extension ConversionPlan {
    /// Lo que se muestra una sola vez, al final: avisos generales, compartidos por varios elementos o de elementos que la vista previa no llega a enseñar.
    var sharedWarnings: [String] {
        let visible = items.prefix(Self.previewItemLimit).flatMap { Set($0.warnings) }
        let counts = Dictionary(grouping: items.flatMap { Set($0.warnings) }, by: { $0 }).mapValues(\.count)
        let specific = Set(visible.filter { counts[$0] == 1 })
        return warnings.filter { !specific.contains($0) }
    }

    static var previewItemLimit: Int { 100 }
}
