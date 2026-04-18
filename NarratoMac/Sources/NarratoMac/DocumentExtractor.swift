import AppKit
import Foundation
import PDFKit
import UniformTypeIdentifiers

enum DocumentExtractor {
    @MainActor
    static func openDocument() throws -> (title: String, text: String)? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [
            .plainText,
            .text,
            .html,
            .pdf,
            UTType(filenameExtension: "md") ?? .plainText,
            UTType(filenameExtension: "markdown") ?? .plainText,
            UTType(filenameExtension: "docx") ?? .data
        ]

        let response = panel.runModal()
        guard response == .OK, let url = panel.url else {
            return nil
        }

        let text = try extractText(from: url)
        let title = url.deletingPathExtension().lastPathComponent
        return (title, text)
    }

    static func extractText(from url: URL) throws -> String {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "txt":
            return try String(contentsOf: url, encoding: .utf8)
        case "md", "markdown":
            return stripMarkdown(try String(contentsOf: url, encoding: .utf8))
        case "html", "htm":
            return stripHTML(try String(contentsOf: url, encoding: .utf8))
        case "pdf":
            return extractPDF(from: url)
        case "docx":
            return try extractDOCX(from: url)
        default:
            throw ExtractionError.unsupportedType(ext)
        }
    }

    static func extractArticle(from url: URL) async throws -> (title: String, text: String) {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
            throw ExtractionError.invalidURL
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("Narrato/1.0", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let httpResponse = response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            throw ExtractionError.urlFetchFailed(httpResponse.statusCode)
        }

        let contentType = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        if contentType.localizedCaseInsensitiveContains("text/plain") {
            return (url.host ?? "Imported URL", html.normalizedWhitespace)
        }

        let title = extractTitle(from: html) ?? url.host ?? "Imported article"
        let articleHTML = bestReadableBlock(from: html)
        let readableText = stripHTML(articleHTML)
        guard readableText.count > 80 else {
            throw ExtractionError.noReadableContent
        }
        return (title, readableText)
    }

    private static func extractPDF(from url: URL) -> String {
        guard let document = PDFDocument(url: url) else {
            return ""
        }
        var pages: [String] = []
        for index in 0..<document.pageCount {
            if let text = document.page(at: index)?.string, !text.isEmpty {
                pages.append(text)
            }
        }
        return pages.joined(separator: "\n\n")
    }

    private static func extractDOCX(from url: URL) throws -> String {
        let process = Process()
        let output = Pipe()
        let error = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", url.path, "word/document.xml"]
        process.standardOutput = output
        process.standardError = error

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            throw ExtractionError.couldNotReadDOCX
        }

        let data = output.fileHandleForReading.readDataToEndOfFile()
        guard let xml = String(data: data, encoding: .utf8) else {
            throw ExtractionError.couldNotReadDOCX
        }

        let withParagraphs = xml
            .replacingOccurrences(of: "</w:p>", with: "\n\n")
            .replacingOccurrences(of: "</w:tab>", with: "\t")
        return stripXML(withParagraphs)
    }

    private static func stripMarkdown(_ value: String) -> String {
        var text = value
        text = text.replacingOccurrences(of: #"(?s)^---.*?---"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?s)```.*?```"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"`([^`]+)`"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\!\[([^\]]*)\]\([^\)]*\)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\[([^\]]+)\]\([^\)]*\)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?m)^\s{0,3}#{1,6}\s*"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?m)^\s{0,3}>\s?"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"[*_~]{1,3}"#, with: "", options: .regularExpression)
        return text.normalizedWhitespace
    }

    private static func stripHTML(_ value: String) -> String {
        var text = value
        text = text.replacingOccurrences(of: #"(?is)<script.*?</script>"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?is)<style.*?</style>"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?is)<noscript.*?</noscript>"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?is)<svg.*?</svg>"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?is)<(nav|header|footer|aside|form|button)[^>]*>.*?</\1>"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)</(h[1-6]|li|div|section|article|blockquote)>"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)</p>"#, with: "\n\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        return decodeEntities(text).normalizedWhitespace
    }

    private static func stripXML(_ value: String) -> String {
        let stripped = value.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        return decodeEntities(stripped).normalizedWhitespace
    }

    private static func decodeEntities(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    private static func extractTitle(from html: String) -> String? {
        guard let match = firstCapture(in: html, pattern: #"(?is)<title[^>]*>(.*?)</title>"#) else {
            return nil
        }
        return stripHTML(match).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func bestReadableBlock(from html: String) -> String {
        let candidates = [
            #"(?is)<article[^>]*>(.*?)</article>"#,
            #"(?is)<main[^>]*>(.*?)</main>"#,
            #"(?is)<[^>]+role=["']main["'][^>]*>(.*?)</[^>]+>"#,
            #"(?is)<body[^>]*>(.*?)</body>"#
        ]

        return candidates
            .compactMap { firstCapture(in: html, pattern: $0) }
            .max { stripHTML($0).count < stripHTML($1).count }
            ?? html
    }

    private static func firstCapture(in value: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        guard let match = regex.firstMatch(in: value, range: range),
              match.numberOfRanges > 1,
              let captureRange = Range(match.range(at: 1), in: value) else {
            return nil
        }
        return String(value[captureRange])
    }
}

enum ExtractionError: LocalizedError {
    case unsupportedType(String)
    case couldNotReadDOCX
    case invalidURL
    case urlFetchFailed(Int)
    case noReadableContent

    var errorDescription: String? {
        switch self {
        case .unsupportedType(let ext):
            return "Unsupported file type: \(ext)"
        case .couldNotReadDOCX:
            return "Could not read DOCX document text."
        case .invalidURL:
            return "Paste a valid http or https URL."
        case .urlFetchFailed(let statusCode):
            return "Could not fetch URL. Server returned HTTP \(statusCode)."
        case .noReadableContent:
            return "Could not extract readable article text from this URL."
        }
    }
}

private extension String {
    var normalizedWhitespace: String {
        let trimmedLines = split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return trimmedLines
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }
}
