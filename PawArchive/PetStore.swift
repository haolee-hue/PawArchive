import SwiftUI
import UserNotifications
import UIKit
import ImageIO

@MainActor
final class PetStore: ObservableObject {
    @Published private(set) var pets: [Pet] = []
    @Published private(set) var loadError: String?
    @Published var notice: String?
    private let disk = PetDisk(folder: .applicationSupportDirectory.appendingPathComponent("PawArchive", isDirectory: true))

    init() { reload() }

    func reload() {
        do {
            pets = try disk.load()
            loadError = nil
        } catch {
            loadError = "The archive couldn’t be opened. Your files haven’t been changed. Try again before adding or editing anything."
        }
    }

    func pet(_ id: UUID) -> Pet? { pets.first { $0.id == id } }

    func image(_ id: UUID?) -> UIImage? {
        guard let id else { return nil }
        return UIImage(contentsOfFile: disk.photoURL(id).path)
    }

    func savePet(_ pet: Pet, newPhoto: Data?) throws {
        try checkWritable()
        var next = pets
        var updated = pet
        let old = self.pet(pet.id)
        if let old { updated.records = old.records }
        let photo = try newPhoto.map { try disk.writePhoto($0) }
        if let photo { updated.photoID = photo }
        if let index = next.firstIndex(where: { $0.id == pet.id }) {
            next[index] = updated
        } else {
            next.append(updated)
        }
        try commit(next, newPhoto: photo)
    }

    func saveRecord(_ record: PetRecord, for petID: UUID, newPhoto: Data?) throws {
        try checkWritable()
        var next = pets
        guard let i = next.firstIndex(where: { $0.id == petID }) else { throw ArchiveError.missingPet }
        var updated = record
        let photo = try newPhoto.map { try disk.writePhoto($0) }
        if let photo { updated.photoID = photo }
        if let j = next[i].records.firstIndex(where: { $0.id == record.id }) {
            next[i].records[j] = updated
        } else {
            next[i].records.append(updated)
        }
        try commit(next, newPhoto: photo)
    }

    func removePet(_ id: UUID) throws {
        try checkWritable()
        try commit(pets.filter { $0.id != id })
        Self.cancelBirthday(id)
    }

    func removeRecord(_ id: UUID, for petID: UUID) throws {
        try checkWritable()
        var next = pets
        guard let i = next.firstIndex(where: { $0.id == petID }) else { throw ArchiveError.missingPet }
        next[i].records.removeAll { $0.id == id }
        try commit(next)
    }

    func updateBirthday(_ id: UUID) async throws {
        guard let pet = pet(id), pet.birthdayReminder, let day = pet.birthday else {
            Self.cancelBirthday(id)
            return
        }
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
            throw ArchiveError.notificationsDenied
        }
        let content = UNMutableNotificationContent()
        content.title = "Happy birthday, \(pet.name)!"
        content.body = "Today is \(pet.name)’s birthday."
        content.sound = .default
        let month = day.month
        let date = month == 2 && day.day == 29 ? 28 : day.day
        let parts = DateComponents(calendar: PetDay.calendar, month: month, day: date, hour: 9, minute: 0)
        let request = UNNotificationRequest(identifier: Self.birthdayID(id), content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: true))
        try await center.add(request)
    }

    private func checkWritable() throws {
        if loadError != nil { throw ArchiveError.unavailable }
    }

    private func commit(_ next: [Pet], newPhoto: UUID? = nil) throws {
        let before = photoIDs(pets)
        do {
            try disk.save(next)
        } catch {
            if let newPhoto { disk.removePhoto(newPhoto) }
            throw error
        }
        pets = next
        for id in before.subtracting(photoIDs(next)) { disk.removePhoto(id) }
    }

    private func photoIDs(_ list: [Pet]) -> Set<UUID> {
        Set(list.flatMap { pet in
            ([pet.photoID] + pet.records.map(\.photoID)).compactMap { $0 }
        })
    }

    private static func birthdayID(_ id: UUID) -> String { "pawarchive.birthday." + id.uuidString }

    private static func cancelBirthday(_ id: UUID) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [birthdayID(id)])
        center.removeDeliveredNotifications(withIdentifiers: [birthdayID(id)])
    }
}

enum ArchiveError: LocalizedError {
    case unavailable, missingPet, invalidPhoto, notificationsDenied

    var errorDescription: String? {
        switch self {
        case .unavailable: return "The archive is not writable until it opens successfully."
        case .missingPet: return "This pet no longer exists."
        case .invalidPhoto: return "This image could not be opened. Try another photo."
        case .notificationsDenied: return "The profile was saved, but the reminder is off in iPhone Settings. Allow notifications, then save the profile again."
        }
    }
}

func resizedJPEG(_ data: Data, maxPixels: Int = 1500) throws -> Data {
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixels
    ]
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
          let jpeg = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.86) else {
        throw ArchiveError.invalidPhoto
    }
    return jpeg
}
