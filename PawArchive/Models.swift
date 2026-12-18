import Foundation

struct PetDay: Codable, Hashable, Comparable, Sendable {
    var year: Int
    var month: Int
    var day: Int

    static var calendar: Calendar { Calendar(identifier: .gregorian) }

    init(_ date: Date) {
        let parts = Self.calendar.dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 2000
        month = parts.month ?? 1
        day = parts.day ?? 1
    }

    var date: Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .now
    }

    var formatted: String {
        let formatter = DateFormatter()
        formatter.calendar = Self.calendar
        formatter.dateStyle = .medium
        return formatter.string(from: date)
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

enum RecordKind: String, Codable, CaseIterable, Identifiable {
    case memory = "Memory"
    case growth = "Growth"
    case vaccine = "Vaccination"
    case visit = "Vet Visit"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .memory: return "heart"
        case .growth: return "chart.line.uptrend.xyaxis"
        case .vaccine: return "cross.case"
        case .visit: return "stethoscope"
        }
    }
}

struct VaccineDetails: Codable, Equatable {
    var lot = ""
    var dateKnown = false
    var scannedText = ""
}

struct PetRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var kind: RecordKind = .memory
    var day = PetDay(.now)
    var notes = ""
    var photoID: UUID?
    var vaccine: VaccineDetails?

    var displayDay: String {
        if kind == .vaccine && vaccine?.dateKnown == false { return "Vaccination date unknown" }
        return day.formatted
    }
}

struct Pet: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var species = ""
    var breed = ""
    var care = ""
    var birthday: PetDay?
    var adoptionDay: PetDay?
    var birthdayReminder = false
    var photoID: UUID?
    var records: [PetRecord] = []

    var subtitle: String {
        [species, breed].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct PetDisk {
    let folder: URL

    var archiveURL: URL { folder.appendingPathComponent("pets.json") }

    func photoURL(_ id: UUID) -> URL {
        folder.appendingPathComponent(id.uuidString + ".jpg")
    }

    func load() throws -> [Pet] {
        let data: Data
        do {
            data = try Data(contentsOf: archiveURL)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return []
        }
        return try JSONDecoder().decode([Pet].self, from: data)
    }

    func save(_ pets: [Pet]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(pets).write(to: archiveURL, options: .atomic)
    }

    func writePhoto(_ data: Data) throws -> UUID {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let id = UUID()
        try data.write(to: photoURL(id), options: .atomic)
        return id
    }

    func removePhoto(_ id: UUID) {
        try? FileManager.default.removeItem(at: photoURL(id))
    }
}
