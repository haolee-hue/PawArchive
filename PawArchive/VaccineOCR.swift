import SwiftUI
import Vision
import UIKit
import ImageIO

struct VaccineScan: Sendable {
    var text: String
    var name: String?
    var lot: String?
    var administered: PetDay?
}

enum VaccineOCR {
    static func scan(_ data: Data) async throws -> VaccineScan {
        try await Task.detached(priority: .userInitiated) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3000
            ]
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                throw ArchiveError.invalidPhoto
            }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            if let supported = try? request.supportedRecognitionLanguages() {
                let languages = ["en-US", "zh-Hans", "zh-Hant"].filter { supported.contains($0) }
                if !languages.isEmpty { request.recognitionLanguages = languages }
            }
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return parse(lines)
        }.value
    }

    static func parse(_ source: [String]) -> VaccineScan {
        let lines = source.map {
            $0.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        let raw = source.joined(separator: "\n")
        let names = values(lines, after: #"^(?:vaccine(?:\s+(?:name|product))?|product\s+name|疫苗(?:名称|名稱)?|品名)\s*(?:[:：]\s*|\s+|$)(.*)$"#)
            .filter { candidate in
                candidate.count <= 80 &&
                capture(candidate, #"^(?:date|record|certificate|lot|batch|expir\w*|接种|接種|批号|批號|有效期)\b"#) == nil &&
                capture(candidate, #"\p{L}"#) != nil &&
                capture(candidate, #"(?:\b(?:lot|batch|expiry|expires)\b\s*[:#]|批号|批號|有效期)"#) == nil
            }
        let lots = values(lines, after: #"^(?:lot(?:\s*(?:number|no\.?))?|batch(?:\s*(?:number|no\.?))?|serial(?:\s*(?:number|no\.?))?|(?:疫苗)?(?:生产|生產)?批[号號])\s*(?:[:：#]\s*|\s+|$)(.*)$"#)
            .filter { capture($0, #"^(?=[A-Z0-9./-]{2,32}$)(?=.*[0-9])[A-Z0-9]+(?:[./-][A-Z0-9]+)*$"#) != nil }
        let dates = values(lines, after: #"^(?:date\s+(?:given|administered|of\s+(?:vaccination|administration))|vaccination\s+date|administered(?:\s+on)?|(?:疫苗)?接[种種](?:日期|时间|時間)|注射(?:日期|时间|時間))\s*(?:[:：]\s*|\s+|$)(.*)$"#)
            .compactMap(parseDay)
        let name = unique(names) ?? (names.isEmpty ? recognizableName(lines) : nil)
        let distinctDates = Set(dates)
        return VaccineScan(text: raw, name: name, lot: unique(lots), administered: distinctDates.count == 1 ? distinctDates.first : nil)
    }

    private static func values(_ lines: [String], after pattern: String) -> [String] {
        lines.indices.compactMap { i in
            guard let match = capture(lines[i], pattern, group: 1) else { return nil }
            if !match.isEmpty { return match }
            guard i + 1 < lines.count else { return nil }
            return lines[i + 1]
        }
    }

    private static func unique(_ values: [String]) -> String? {
        guard let first = values.first else { return nil }
        return values.allSatisfy { $0.caseInsensitiveCompare(first) == .orderedSame } ? first : nil
    }

    private static func recognizableName(_ lines: [String]) -> String? {
        let patterns = [
            #"\b(?:DAPP|DHPP|DA2PP|FVRCP|FeLV|Leptospirosis|Bordetella|Rabies)\b"#,
            #"狂犬(?:病)?疫苗|犬[二三四五六七八]联|犬[二三四五六七八]聯|猫三联|貓三聯"#
        ]
        return unique(lines.filter { row in
            capture(row, #"(?:certificate|(?:vaccination|vaccine)\s+record|clinic|证明|證明|接种记录|接種記錄|批号|批號|有效期|\bdate\b|\blot\b|\bbatch\b)"#) == nil
        }.flatMap { row in
            patterns.compactMap { capture(row, $0) }
        })
    }

    private static func parseDay(_ value: String) -> PetDay? {
        if let year = number(value, #"^(\d{4})\s*[./年-]\s*\d{1,2}\s*[./月-]\s*\d{1,2}\s*日?$"#, 1),
           let month = number(value, #"^\d{4}\s*[./年-]\s*(\d{1,2})\s*[./月-]\s*\d{1,2}\s*日?$"#, 1),
           let day = number(value, #"^\d{4}\s*[./年-]\s*\d{1,2}\s*[./月-]\s*(\d{1,2})\s*日?$"#, 1) {
            return checkedDay(year: year, month: month, day: day)
        }
        let numeric = #"^(\d{1,2})[./-](\d{1,2})[./-](\d{4})$"#
        if let a = number(value, numeric, 1), let b = number(value, numeric, 2), let year = number(value, numeric, 3) {
            if a > 12 { return checkedDay(year: year, month: b, day: a) }
            if b > 12 || a == b { return checkedDay(year: year, month: a, day: b) }
            return nil
        }
        let formats = ["MMM d, yyyy", "MMMM d, yyyy", "MMM d yyyy", "MMMM d yyyy", "d MMM yyyy", "d MMMM yyyy", "d-MMM-yyyy"]
        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = PetDay.calendar
            formatter.dateFormat = format
            formatter.isLenient = false
            if let date = formatter.date(from: value) {
                let day = PetDay(date)
                return checkedDay(year: day.year, month: day.month, day: day.day)
            }
        }
        return nil
    }

    private static func checkedDay(year: Int, month: Int, day: Int) -> PetDay? {
        let now = PetDay(.now)
        guard (1980...now.year).contains(year),
              let date = PetDay.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) else {
            return nil
        }
        let candidate = PetDay(date)
        return candidate.year == year && candidate.month == month && candidate.day == day && candidate <= now ? candidate : nil
    }

    private static func number(_ text: String, _ pattern: String, _ group: Int) -> Int? {
        capture(text, pattern, group: group).flatMap { Int($0) }
    }

    private static func capture(_ text: String, _ pattern: String, group: Int = 0) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: group), in: text) else { return nil }
        return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@MainActor
struct VaccineCamera: UIViewControllerRepresentable {
    let finish: (Data?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let finish: (Data?) -> Void

        init(finish: @escaping (Data?) -> Void) { self.finish = finish }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finish((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.95))
        }
    }
}
