import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CupcakeModels
import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
import PDFKit
#endif

enum QRCodeImageRenderer {
    private static let ciContext = CIContext()

    static func renderCGImage(payload: String, dimension: Int = 256) -> CGImage? {
        guard let data = payload.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let outputImage = filter.outputImage else { return nil }

        let extent = outputImage.extent
        guard extent.width > 0, extent.height > 0 else { return nil }
        let scale = max(1, floor(CGFloat(dimension) / max(extent.width, extent.height)))
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return ciContext.createCGImage(scaled, from: scaled.extent)
    }

    static func renderSwiftUIImage(payload: String, dimension: Int = 256) -> Image? {
        guard let cgImage = renderCGImage(payload: payload, dimension: dimension) else { return nil }
        #if os(iOS)
        return Image(uiImage: UIImage(cgImage: cgImage))
        #elseif os(macOS)
        return Image(nsImage: NSImage(cgImage: cgImage, size: NSSize(width: dimension, height: dimension)))
        #endif
    }
}

struct QRLabelPageLayout {
    static let pageWidth: CGFloat = 612
    static let pageHeight: CGFloat = 792
    static let marginX: CGFloat = 36
    static let marginTop: CGFloat = 58
    static let marginBottom: CGFloat = 36
    static let columns = 2
    static let rows = 4
    static let gapX: CGFloat = 16
    static let gapY: CGFloat = 14

    static var cardsPerPage: Int { columns * rows }

    static func cardRect(indexOnPage: Int) -> CGRect {
        let usableWidth = pageWidth - (marginX * 2) - (gapX * CGFloat(columns - 1))
        let usableHeight = pageHeight - marginTop - marginBottom - (gapY * CGFloat(rows - 1))
        let cardWidth = usableWidth / CGFloat(columns)
        let cardHeight = usableHeight / CGFloat(rows)
        let col = indexOnPage % columns
        let row = indexOnPage / columns
        let x = marginX + CGFloat(col) * (cardWidth + gapX)
        let y = marginTop + CGFloat(row) * (cardHeight + gapY)
        return CGRect(x: x, y: y, width: cardWidth, height: cardHeight)
    }
}

enum QRLabelPDFGenerator {
    static func generatePDFData(specs: [CupcakeQRLabelSpec], documentTitle: String) -> Data {
        let items = specs.isEmpty ? CupcakeQRLabelSpec.benchActionDeck() : specs
        let pageCount = max(1, Int(ceil(Double(items.count) / Double(QRLabelPageLayout.cardsPerPage))))
        let pageBounds = CGRect(x: 0, y: 0, width: QRLabelPageLayout.pageWidth, height: QRLabelPageLayout.pageHeight)

        #if os(iOS)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: documentTitle,
            kCGPDFContextCreator as String: "Cupcake",
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds, format: format)
        return renderer.pdfData { ctx in
            for pageIndex in 0..<pageCount {
                ctx.beginPage()
                let start = pageIndex * QRLabelPageLayout.cardsPerPage
                let end = min(items.count, start + QRLabelPageLayout.cardsPerPage)
                let slice = Array(items[start..<end])
                drawPage(
                    in: ctx.cgContext,
                    specs: slice,
                    documentTitle: documentTitle,
                    pageNumber: pageIndex + 1,
                    totalPages: pageCount
                )
            }
        }
        #elseif os(macOS)
        let data = NSMutableData()
        var mediaBox = pageBounds
        let auxInfo: CFDictionary = [
            kCGPDFContextTitle: documentTitle,
            kCGPDFContextCreator: "Cupcake",
        ] as CFDictionary
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let cgContext = CGContext(consumer: consumer, mediaBox: &mediaBox, auxInfo) else {
            return Data()
        }
        for pageIndex in 0..<pageCount {
            cgContext.beginPDFPage(nil)
            cgContext.saveGState()
            cgContext.translateBy(x: 0, y: pageBounds.height)
            cgContext.scaleBy(x: 1, y: -1)
            let nsContext = NSGraphicsContext(cgContext: cgContext, flipped: true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsContext
            let start = pageIndex * QRLabelPageLayout.cardsPerPage
            let end = min(items.count, start + QRLabelPageLayout.cardsPerPage)
            let slice = Array(items[start..<end])
            drawPage(
                in: cgContext,
                specs: slice,
                documentTitle: documentTitle,
                pageNumber: pageIndex + 1,
                totalPages: pageCount
            )
            NSGraphicsContext.restoreGraphicsState()
            cgContext.restoreGState()
            cgContext.endPDFPage()
        }
        cgContext.closePDF()
        return data as Data
        #endif
    }

    static func writeTempPDF(specs: [CupcakeQRLabelSpec], documentTitle: String, filenameBase: String) throws -> URL {
        let data = generatePDFData(specs: specs, documentTitle: documentTitle)
        let safeName = filenameBase
            .replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        let filename = (safeName.isEmpty ? "cupcake_qr_labels" : safeName) + ".pdf"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake_qr_pdfs", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func drawPage(
        in context: CGContext,
        specs: [CupcakeQRLabelSpec],
        documentTitle: String,
        pageNumber: Int,
        totalPages: Int
    ) {
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: QRLabelPageLayout.pageWidth, height: QRLabelPageLayout.pageHeight))

        drawText(
            documentTitle,
            in: CGRect(x: QRLabelPageLayout.marginX, y: 20, width: QRLabelPageLayout.pageWidth - 180, height: 24),
            fontSize: 15,
            bold: true,
            colorGray: 0.1
        )
        drawText(
            "Page \(pageNumber) of \(totalPages)",
            in: CGRect(x: QRLabelPageLayout.pageWidth - QRLabelPageLayout.marginX - 110, y: 22, width: 110, height: 20),
            fontSize: 10,
            bold: false,
            colorGray: 0.45,
            alignment: .right
        )

        context.setStrokeColor(CGColor(gray: 0.85, alpha: 1))
        context.setLineWidth(0.75)
        context.move(to: CGPoint(x: QRLabelPageLayout.marginX, y: 46))
        context.addLine(to: CGPoint(x: QRLabelPageLayout.pageWidth - QRLabelPageLayout.marginX, y: 46))
        context.strokePath()

        for (index, spec) in specs.enumerated() {
            let rect = QRLabelPageLayout.cardRect(indexOnPage: index)
            drawCard(in: context, rect: rect, spec: spec)
        }
    }

    private static func drawCard(in context: CGContext, rect: CGRect, spec: CupcakeQRLabelSpec) {
        context.saveGState()
        let borderPath = CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        context.setFillColor(CGColor(gray: 0.99, alpha: 1))
        context.addPath(borderPath)
        context.fillPath()

        context.setStrokeColor(CGColor(gray: 0.65, alpha: 1))
        context.setLineWidth(1.0)
        context.setLineDash(phase: 0, lengths: [4, 3])
        context.addPath(borderPath)
        context.strokePath()
        context.restoreGState()

        let padding: CGFloat = 12
        let qrSize: CGFloat = min(104, rect.height - (padding * 2))
        let qrRect = CGRect(
            x: rect.minX + padding,
            y: rect.midY - (qrSize / 2),
            width: qrSize,
            height: qrSize
        )

        if let qrImage = QRCodeImageRenderer.renderCGImage(payload: spec.payload, dimension: 320) {
            context.saveGState()
            context.interpolationQuality = .none
            context.translateBy(x: qrRect.minX, y: qrRect.maxY)
            context.scaleBy(x: 1, y: -1)
            context.draw(qrImage, in: CGRect(x: 0, y: 0, width: qrRect.width, height: qrRect.height))
            context.restoreGState()
        }

        let textX = qrRect.maxX + 12
        let textWidth = rect.maxX - padding - textX

        let badgeRect = CGRect(x: textX, y: rect.minY + padding, width: min(textWidth, 96), height: 16)
        let badgePath = CGPath(roundedRect: badgeRect, cornerWidth: 4, cornerHeight: 4, transform: nil)
        context.setFillColor(CGColor(gray: 0.15, alpha: 1))
        context.addPath(badgePath)
        context.fillPath()
        drawText(
            spec.badge,
            in: CGRect(x: badgeRect.minX + 6, y: badgeRect.minY + 2.5, width: badgeRect.width - 12, height: 12),
            fontSize: 8,
            bold: true,
            colorGray: 1.0
        )

        let titleY = badgeRect.maxY + 6
        drawText(
            spec.title,
            in: CGRect(x: textX, y: titleY, width: textWidth, height: 38),
            fontSize: 13,
            bold: true,
            colorGray: 0.08
        )

        if let subtitle = spec.subtitle, !subtitle.isEmpty {
            drawText(
                subtitle,
                in: CGRect(x: textX, y: titleY + 40, width: textWidth, height: 34),
                fontSize: 9.5,
                bold: false,
                colorGray: 0.3
            )
        }

        let footerText = spec.footer ?? spec.payload
        drawText(
            footerText,
            in: CGRect(x: textX, y: rect.maxY - padding - 22, width: textWidth, height: 22),
            fontSize: 7.5,
            bold: false,
            colorGray: 0.45,
            monospaced: true
        )
    }

    private static func drawText(
        _ text: String,
        in rect: CGRect,
        fontSize: CGFloat,
        bold: Bool,
        colorGray: CGFloat,
        alignment: NSTextAlignment = .left,
        monospaced: Bool = false
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail

        #if os(iOS)
        let font: UIFont
        if monospaced {
            font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: bold ? .bold : .regular)
        } else {
            font = bold ? UIFont.boldSystemFont(ofSize: fontSize) : UIFont.systemFont(ofSize: fontSize)
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor(white: colorGray, alpha: 1),
            .paragraphStyle: paragraph,
        ]
        #elseif os(macOS)
        let font: NSFont
        if monospaced {
            font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: bold ? .bold : .regular)
        } else {
            font = bold ? NSFont.boldSystemFont(ofSize: fontSize) : NSFont.systemFont(ofSize: fontSize)
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(white: colorGray, alpha: 1),
            .paragraphStyle: paragraph,
        ]
        #endif

        NSAttributedString(string: text, attributes: attributes).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            context: nil
        )
    }
}

struct QRLabelExportSheet: View {
    let documentTitle: String
    let filenameBase: String
    let allowsEncodingModeChoice: Bool
    let allowsMultipleCopies: Bool
    let specsBuilder: (CupcakeQRLabelEncodingMode) -> [CupcakeQRLabelSpec]

    @Environment(\.dismiss) private var dismiss
    @State private var encodingMode: CupcakeQRLabelEncodingMode = .webShareURL
    @State private var copiesCount = 1
    @State private var generatedPDFURL: URL?
    @State private var exportError: String?

    init(
        documentTitle: String,
        filenameBase: String,
        allowsEncodingModeChoice: Bool = true,
        allowsMultipleCopies: Bool = true,
        specsBuilder: @escaping (CupcakeQRLabelEncodingMode) -> [CupcakeQRLabelSpec]
    ) {
        self.documentTitle = documentTitle
        self.filenameBase = filenameBase
        self.allowsEncodingModeChoice = allowsEncodingModeChoice
        self.allowsMultipleCopies = allowsMultipleCopies
        self.specsBuilder = specsBuilder
    }

    static func benchActionDeck() -> QRLabelExportSheet {
        QRLabelExportSheet(
            documentTitle: "Cupcake Bench Action QR Deck",
            filenameBase: "cupcake_bench_action_qr_deck",
            allowsEncodingModeChoice: false,
            allowsMultipleCopies: false,
            specsBuilder: { _ in CupcakeQRLabelSpec.benchActionDeck() }
        )
    }

    private var previewSpecs: [CupcakeQRLabelSpec] {
        specsBuilder(encodingMode)
    }

    private var expandedSpecs: [CupcakeQRLabelSpec] {
        let base = previewSpecs
        guard allowsMultipleCopies, copiesCount > 1 else { return base }
        return (0..<copiesCount).flatMap { copyIndex in
            base.map { spec in
                CupcakeQRLabelSpec(
                    id: "\(spec.id)-copy-\(copyIndex)",
                    badge: spec.badge,
                    title: spec.title,
                    subtitle: spec.subtitle,
                    payload: spec.payload,
                    footer: spec.footer
                )
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if allowsEncodingModeChoice {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("QR Payload Format")
                                .font(.headline)
                            Picker("QR Payload Format", selection: $encodingMode) {
                                ForEach(CupcakeQRLabelEncodingMode.allCases) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("qrEncodingModePicker")
                            Text(encodingMode.descriptionText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if allowsMultipleCopies {
                        HStack {
                            Text("Labels on Sheet")
                                .font(.headline)
                            Spacer()
                            Picker("Copies", selection: $copiesCount) {
                                Text("1").tag(1)
                                Text("2").tag(2)
                                Text("4").tag(4)
                                Text("8 (Full Sheet)").tag(8)
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 260)
                            .accessibilityIdentifier("qrLabelCopiesPicker")
                        }
                    }

                    if let exportError {
                        Text(exportError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 250), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(previewSpecs) { spec in
                            qrCardPreview(spec)
                        }
                    }

                    HStack(spacing: 12) {
                        if let generatedPDFURL {
                            ShareLink(item: generatedPDFURL) {
                                Label("Share / Save PDF", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("shareQRLabelPDFButton")
                        }

                        Button {
                            printCurrentPDF()
                        } label: {
                            Label("Print", systemImage: "printer")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(generatedPDFURL == nil)
                        .accessibilityIdentifier("printQRLabelPDFButton")
                    }
                    .padding(.top, 4)
                }
                .padding()
            }
            .navigationTitle(documentTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("closeQRLabelExportButton")
                }
            }
            .onAppear { regeneratePDF() }
            .onChange(of: encodingMode) { _, _ in regeneratePDF() }
            .onChange(of: copiesCount) { _, _ in regeneratePDF() }
        }
        #if os(macOS)
        .frame(minWidth: 580, minHeight: 540)
        #endif
    }

    private func qrCardPreview(_ spec: CupcakeQRLabelSpec) -> some View {
        HStack(spacing: 12) {
            if let image = QRCodeImageRenderer.renderSwiftUIImage(payload: spec.payload, dimension: 220) {
                image
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 88, height: 88)
                    .padding(4)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 6))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(spec.badge)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.12), in: Capsule())
                Text(spec.title)
                    .font(.headline)
                    .lineLimit(2)
                if let subtitle = spec.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Text(spec.payload)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
    }

    private func regeneratePDF() {
        do {
            exportError = nil
            generatedPDFURL = try QRLabelPDFGenerator.writeTempPDF(
                specs: expandedSpecs,
                documentTitle: documentTitle,
                filenameBase: filenameBase
            )
        } catch {
            exportError = error.localizedDescription
            generatedPDFURL = nil
        }
    }

    private func printCurrentPDF() {
        guard let url = generatedPDFURL else { return }
        #if os(iOS)
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = documentTitle
        controller.printInfo = info
        controller.printingItem = url
        controller.present(animated: true)
        #elseif os(macOS)
        guard let document = PDFDocument(url: url),
              let operation = document.printOperation(for: NSPrintInfo.shared, scalingMode: .pageScaleToFit, autoRotate: true) else {
            return
        }
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        operation.run()
        #endif
    }
}
