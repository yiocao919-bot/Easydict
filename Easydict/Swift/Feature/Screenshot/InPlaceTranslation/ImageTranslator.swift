//
//  ImageTranslator.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import Foundation

// MARK: - ImageTranslator

/// Recognizes text in an image, translates it and draws the result in place.
struct ImageTranslator {
    // MARK: Internal

    func translate(_ image: CGImage) async throws -> CGImage {
        let blocks = try await ImageTextBlock.group(recognizeLines(in: image))
        let indices = blocks.indices.filter { blocks[$0].text.contains(where: \.isLetter) }
        guard !indices.isEmpty else {
            throw QueryError.error(type: .noResult, message: String(localized: "ocr_result_is_empty"))
        }

        let translated = try await translate(indices.map { blocks[$0].text })
        var translations = [String?](repeating: nil, count: blocks.count)
        for (index, text) in zip(indices, translated) { translations[index] = text }
        try Task.checkCancellation()

        guard let result = TranslatedImageRenderer.render(image, blocks: blocks, translations: translations) else {
            throw QueryError.error(type: .parameter, message: "Failed to render translated image")
        }
        return result
    }

    // MARK: Private

    /// Vision downsizes tall images until small text is lost, so they are read in tiles.
    private let tileHeight = 2400
    private let tileOverlap = 160
    /// Keeps each request within the length limits of common services.
    private let maximumRequestLength = 1500
    private let maximumStreamRequestLength = 6000

    private func recognizeLines(in image: CGImage) async throws -> [ImageTextLine] {
        let engine = AppleOCREngine()
        // The window shows progress, so waiting for the models beats an empty result.
        engine.recognitionTimeout = 45
        var lines: [ImageTextLine] = []
        var top = 0
        while top < image.height {
            try Task.checkCancellation()
            let bottom = min(image.height, top + tileHeight)
            guard let tile = image.cropping(to: CGRect(
                x: 0, y: top, width: image.width, height: bottom - top
            )) else { break }
            // Lines near a seam are complete in one of the two tiles; each tile owns half the overlap.
            let ownedTop = top == 0 ? 0 : top + tileOverlap / 2
            let ownedBottom = bottom == image.height ? bottom : bottom - tileOverlap / 2
            lines += try await engine.recognizeLines(in: tile)
                .map { ImageTextLine(text: $0.text, rect: $0.rect.offsetBy(dx: 0, dy: CGFloat(top))) }
                .filter { $0.rect.midY >= CGFloat(ownedTop) && $0.rect.midY < CGFloat(ownedBottom) }
            if bottom == image.height { break }
            top = bottom - tileOverlap
        }
        return lines
    }

    /// Tries the services of the mini window first, then those of the fixed window.
    private func translate(_ texts: [String]) async throws -> [String?] {
        let sample = String(texts.joined(separator: "\n").prefix(1000))
        let model = try await DetectManager().detectText(sample)
        let storage = LocalStorage.shared()
        var seen: Set<String> = []
        let services = (storage.enabledServices(.mini) + storage.enabledServices(.fixed)).filter {
            !($0 is AIToolService) && $0.supportedQueryType().contains(.translation)
                && seen.insert($0.serviceTypeWithUniqueIdentifier()).inserted
        }

        var lastError: Error?
        for service in services {
            do {
                return try await translate(texts, model: model, service: service)
            } catch {
                try Task.checkCancellation()
                logError("\(service.name()) failed to translate image text: \(error)")
                lastError = error
            }
        }
        throw lastError ?? QueryError.error(
            type: .parameter, message: String(localized: "image_translation.no_service")
        )
    }

    /// Sends many blocks per request, because free plans limit the number of requests.
    private func translate(
        _ texts: [String], model: QueryModel, service: QueryService
    ) async throws
        -> [String?] {
        let limit = service is StreamService ? maximumStreamRequestLength : maximumRequestLength
        var results = [String?](repeating: nil, count: texts.count)
        // Ask once more for blocks the service left out; those still missing keep the original.
        for _ in 0 ..< 2 {
            let missing = texts.indices.filter { results[$0] == nil }
            for batch in NumberedText.batches(of: missing, texts: texts, limit: limit) {
                let input = NumberedText.join(batch.map { texts[$0] })
                let output = try await request(input, model: model, service: service)
                for (index, text) in zip(batch, NumberedText.split(output, count: batch.count)) {
                    results[index] = text
                }
            }
            if !results.contains(where: { $0 == nil }) { break }
        }
        guard results.contains(where: { $0 != nil }) else { throw QueryError(type: .noResult) }
        return results
    }

    private func request(
        _ text: String, model: QueryModel, service: QueryService
    ) async throws
        -> String {
        try Task.checkCancellation()
        let from = model.queryFromLanguage, to = model.queryTargetLanguage
        service.queryModel = model
        service.result = QueryResult()
        let (handled, prepared) = try await service.prehandleQueryText(text, from: from, to: to)
        let result = handled ? prepared : try await service.translate(text, from: from, to: to)
        if let error = result.error { throw error }
        guard let output = result.translatedText, !output.isEmpty else {
            throw QueryError(type: .noResult)
        }
        return output
    }
}
