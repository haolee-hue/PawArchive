import SwiftUI
import PhotosUI
import UIKit
import AVFoundation

@main
@MainActor
struct PawArchiveApp: App {
    @StateObject private var store = PetStore()

    var body: some Scene {
        WindowGroup {
            PetList()
                .environmentObject(store)
                .tint(Color(red: 0.13, green: 0.40, blue: 0.34))
        }
    }
}

@MainActor
struct PetList: View {
    @EnvironmentObject private var store: PetStore
    @State private var editing: Pet?
    @State private var query = ""

    private var results: [Pet] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.pets.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .filter { needle.isEmpty || ($0.name + " " + $0.subtitle).localizedCaseInsensitiveContains(needle) }
    }

    var body: some View {
        NavigationStack {
            List {
                if let error = store.loadError {
                    Text(error)
                    Button("Try Again") { store.reload() }
                } else if store.pets.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Image(systemName: "pawprint.fill").font(.largeTitle).foregroundStyle(Color.accentColor)
                        Text("Your pet’s story starts here.").font(.title2.bold())
                        Text("Keep the little moments, care notes, and vet visits together.").foregroundStyle(.secondary)
                        Button("Add Your First Pet") { editing = Pet() }.buttonStyle(.borderedProminent)
                    }.padding(.vertical, 20)
                } else if results.isEmpty {
                    Text("No matching pets.").foregroundStyle(.secondary)
                } else {
                    ForEach(results) { pet in
                        NavigationLink(value: pet.id) {
                            HStack(spacing: 12) {
                                PhotoTile(image: store.image(pet.photoID), symbol: "pawprint.fill", side: 54)
                                VStack(alignment: .leading) {
                                    Text(pet.name).font(.headline)
                                    if !pet.subtitle.isEmpty {
                                        Text(pet.subtitle).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                }
                            }.padding(.vertical, 3)
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Search pets")
            .navigationTitle("Paw Archive")
            .navigationDestination(for: UUID.self) { PetDetail(id: $0) }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { editing = Pet() } label: { Label("Add Pet", systemImage: "plus") }
                        .disabled(store.loadError != nil)
                }
            }
        }
        .sheet(item: $editing) { PetEditor(pet: $0) }
        .alert("Paw Archive", isPresented: Binding(
            get: { store.notice != nil },
            set: { if !$0 { store.notice = nil } }
        )) {
            Button("OK", role: .cancel) { store.notice = nil }
        } message: { Text(store.notice ?? "") }
    }
}

@MainActor
struct PetDetail: View {
    let id: UUID
    @EnvironmentObject private var store: PetStore
    @Environment(\.dismiss) private var dismiss
    @State private var editPet: Pet?
    @State private var editRecord: PetRecord?
    @State private var deletePet = false
    @State private var kindFilter: RecordKind?

    var body: some View {
        Group {
            if let pet = store.pet(id) {
                List {
                    Section {
                        HStack(spacing: 15) {
                            PhotoTile(image: store.image(pet.photoID), symbol: "pawprint.fill", side: 76)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(pet.name).font(.title2.bold())
                                if !pet.subtitle.isEmpty { Text(pet.subtitle).foregroundStyle(.secondary) }
                            }
                        }.padding(.vertical, 6)
                        if let birthday = pet.birthday {
                            LabeledContent("Birthday", value: birthday.formatted)
                        }
                        if let adoption = pet.adoptionDay {
                            LabeledContent("Adopted", value: adoption.formatted)
                        }
                    }
                    if !pet.care.isEmpty {
                        Section("Care Notes") { Text(pet.care) }
                    }
                    Section("Timeline") {
                        Button {
                            var record = PetRecord()
                            record.kind = .vaccine
                            record.vaccine = VaccineDetails()
                            editRecord = record
                        } label: { Label("Add Vaccination", systemImage: "camera") }
                        Button { editRecord = PetRecord() } label: { Label("Add Record", systemImage: "plus.circle") }
                        if !pet.records.isEmpty {
                            Picker("Type", selection: $kindFilter) {
                                Text("All Records").tag(nil as RecordKind?)
                                ForEach(RecordKind.allCases) { Text($0.rawValue).tag(Optional($0)) }
                            }
                        }
                        let visible = pet.records
                            .filter { kindFilter == nil || $0.kind == kindFilter }
                            .sorted { ($0.day, $0.id.uuidString) > ($1.day, $1.id.uuidString) }
                        if visible.isEmpty {
                            Text(kindFilter == nil ? "No records yet." : "No records of this type.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(visible) { record in
                            NavigationLink {
                                RecordDetail(petID: id, recordID: record.id)
                            } label: {
                                HStack(spacing: 12) {
                                    PhotoTile(image: store.image(record.photoID), symbol: record.kind.symbol, side: 48)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(record.title).font(.headline)
                                        Text(record.kind.rawValue + " · " + record.displayDay)
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
                .navigationTitle(pet.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button { editPet = pet } label: { Label("Edit Profile", systemImage: "pencil") }
                            Button(role: .destructive) { deletePet = true } label: { Label("Delete Pet", systemImage: "trash") }
                        } label: { Label("Pet Options", systemImage: "ellipsis.circle") }
                    }
                }
            } else {
                Text("This pet is no longer in the archive.").foregroundStyle(.secondary)
            }
        }
        .sheet(item: $editPet) { PetEditor(pet: $0) }
        .sheet(item: $editRecord) { RecordEditor(petID: id, record: $0) }
        .confirmationDialog("Delete this pet?", isPresented: $deletePet, titleVisibility: .visible) {
            Button("Delete Pet and Records", role: .destructive) {
                do { try store.removePet(id); dismiss() }
                catch { store.notice = error.localizedDescription }
            }
        } message: { Text("This also removes the pet’s timeline and photos from this archive.") }
    }
}

@MainActor
struct RecordDetail: View {
    let petID: UUID
    let recordID: UUID
    @EnvironmentObject private var store: PetStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing: PetRecord?
    @State private var deleting = false

    var body: some View {
        Group {
            if let record = store.pet(petID)?.records.first(where: { $0.id == recordID }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        Label(record.kind.rawValue, systemImage: record.kind.symbol)
                            .font(.subheadline).foregroundStyle(Color.accentColor)
                        Text(record.title).font(.largeTitle.bold())
                        Text(record.displayDay).foregroundStyle(.secondary)
                        if record.kind == .vaccine, let vaccine = record.vaccine, !vaccine.lot.isEmpty {
                            LabeledContent("Lot Number", value: vaccine.lot)
                        }
                        if let photo = store.image(record.photoID) {
                            Image(uiImage: photo).resizable().scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                                .accessibilityLabel("Record photo")
                        }
                        if record.kind == .vaccine, let vaccine = record.vaccine, !vaccine.scannedText.isEmpty {
                            DisclosureGroup("Text From Photo") { Text(vaccine.scannedText).textSelection(.enabled) }
                        }
                        if !record.notes.isEmpty { Text(record.notes) }
                    }.frame(maxWidth: 620, alignment: .leading).padding(20)
                        .frame(maxWidth: .infinity)
                }
                .navigationTitle("Record")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button { editing = record } label: { Label("Edit Record", systemImage: "pencil") }
                            Button(role: .destructive) { deleting = true } label: { Label("Delete Record", systemImage: "trash") }
                        } label: { Label("Record Options", systemImage: "ellipsis.circle") }
                    }
                }
            } else {
                Text("This record is no longer in the archive.").foregroundStyle(.secondary)
            }
        }
        .sheet(item: $editing) { RecordEditor(petID: petID, record: $0) }
        .confirmationDialog("Delete this record?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete Record", role: .destructive) {
                do { try store.removeRecord(recordID, for: petID); dismiss() }
                catch { store.notice = error.localizedDescription }
            }
        }
    }
}

@MainActor
struct PetEditor: View {
    @State private var pet: Pet
    @State private var photo: Data?
    @State private var loadingPhoto = false
    @State private var errorText: String?
    @EnvironmentObject private var store: PetStore
    @Environment(\.dismiss) private var dismiss

    init(pet: Pet) { _pet = State(initialValue: pet) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Profile") {
                    TextField("Name", text: $pet.name)
                    TextField("Species", text: $pet.species, prompt: Text("Dog, cat, rabbit…"))
                    TextField("Breed (optional)", text: $pet.breed)
                    PhotoEditor(data: $photo, id: $pet.photoID, loading: $loadingPhoto, symbol: "pawprint.fill")
                }
                Section("Dates") {
                    OptionalDay(label: "Birthday", day: $pet.birthday)
                    if pet.birthday != nil {
                        Toggle("Yearly Birthday Reminder", isOn: $pet.birthdayReminder)
                        if pet.birthdayReminder {
                            Text("9:00 AM on the birthday. February 29 birthdays use February 28.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    OptionalDay(label: "Adoption Day", day: $pet.adoptionDay)
                }
                Section("Care Notes") {
                    TextField("Feeding, routine, or other care notes", text: $pet.care, axis: .vertical)
                        .lineLimit(3...8)
                }
            }
            .navigationTitle(pet.name.isEmpty ? "New Pet" : "Pet Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(pet.name.trimmed.isEmpty || loadingPhoto)
                }
            }
            .archiveError($errorText)
        }
    }

    private func save() {
        pet.name = pet.name.trimmed
        pet.species = pet.species.trimmed
        pet.breed = pet.breed.trimmed
        pet.care = pet.care.trimmed
        if pet.birthday == nil { pet.birthdayReminder = false }
        do {
            try store.savePet(pet, newPhoto: photo)
            let id = pet.id
            dismiss()
            Task {
                do { try await store.updateBirthday(id) }
                catch { store.notice = "Profile saved. " + error.localizedDescription }
            }
        } catch { errorText = error.localizedDescription }
    }
}

@MainActor
struct RecordEditor: View {
    let petID: UUID
    @State private var record: PetRecord
    @State private var photo: Data?
    @State private var loadingPhoto = false
    @State private var errorText: String?
    @State private var scanMessage: String?
    @State private var scanning = false
    @State private var camera = false
    @EnvironmentObject private var store: PetStore
    @Environment(\.dismiss) private var dismiss

    init(petID: UUID, record: PetRecord) {
        self.petID = petID
        var initial = record
        if initial.kind == .vaccine && initial.vaccine == nil {
            initial.vaccine = VaccineDetails(dateKnown: true)
        }
        _record = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField(record.kind == .vaccine ? "Vaccine Name" : "Title", text: $record.title)
                Picker("Type", selection: $record.kind) {
                    ForEach(RecordKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .disabled(scanning || loadingPhoto)
                .onChange(of: record.kind) { value in
                    if value == .vaccine && record.vaccine == nil { record.vaccine = VaccineDetails() }
                }
                if record.kind == .vaccine {
                    Section {
                        Button(action: openCamera) { Label("Take Vaccine Photo", systemImage: "camera") }
                            .disabled(scanning || loadingPhoto)
                        PhotoEditor(data: $photo, id: $record.photoID, loading: $loadingPhoto,
                                    symbol: record.kind.symbol, onPhoto: recognize)
                            .disabled(scanning)
                        if scanning { ProgressView("Reading vaccine photo…") }
                        if let scanMessage {
                            Text(scanMessage).font(.footnote).foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Vaccination Photo")
                    } footer: {
                        Text("Photograph one dose or row at a time. Text is read on this iPhone. Check the fields before saving.")
                    }
                    Section("Vaccine Details") {
                        Toggle("Vaccination Date Known", isOn: Binding(
                            get: { record.vaccine?.dateKnown ?? false },
                            set: { value in updateVaccine { $0.dateKnown = value } }
                        ))
                        if record.vaccine?.dateKnown == true {
                            DatePicker("Date Given", selection: dayBinding, in: ...Date.now.endOfLocalDay,
                                       displayedComponents: .date)
                        }
                        TextField("Lot Number (optional)", text: Binding(
                            get: { record.vaccine?.lot ?? "" },
                            set: { value in updateVaccine { $0.lot = value } }
                        ))
                        if let scanned = record.vaccine?.scannedText, !scanned.isEmpty {
                            DisclosureGroup("Text From Photo") { Text(scanned).textSelection(.enabled) }
                        }
                    }
                } else {
                    DatePicker("Date", selection: dayBinding, displayedComponents: .date)
                    PhotoEditor(data: $photo, id: $record.photoID, loading: $loadingPhoto, symbol: record.kind.symbol)
                }
                TextField("Notes (optional)", text: $record.notes, axis: .vertical).lineLimit(3...8)
            }
            .navigationTitle(record.title.isEmpty ? "New Record" : "Edit Record")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled((record.title.trimmed.isEmpty && (record.kind != .vaccine || (record.photoID == nil && photo == nil))) || loadingPhoto || scanning)
                }
            }
            .archiveError($errorText)
            .fullScreenCover(isPresented: $camera) {
                VaccineCamera { image in
                    camera = false
                    if let image { recognize(image) }
                }.ignoresSafeArea()
            }
        }
    }

    private var dayBinding: Binding<Date> {
        Binding(get: { record.day.date }, set: { record.day = PetDay($0) })
    }

    private func updateVaccine(_ change: (inout VaccineDetails) -> Void) {
        var details = record.vaccine ?? VaccineDetails()
        change(&details)
        record.vaccine = details
    }

    private func openCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            errorText = "No camera is available on this device. Choose a photo to scan instead."
            return
        }
        Task {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                camera = true
            case .notDetermined:
                if await AVCaptureDevice.requestAccess(for: .video) { camera = true }
                else { errorText = "Camera access is off. Allow it in Settings or choose a photo." }
            default:
                errorText = "Camera access is off. Allow it in Settings or choose a photo."
            }
        }
    }

    private func recognize(_ data: Data) {
        do { photo = try resizedJPEG(data, maxPixels: 2600) }
        catch { errorText = error.localizedDescription; return }
        scanning = true
        scanMessage = nil
        Task {
            defer { scanning = false }
            do {
                let scan = try await VaccineOCR.scan(data)
                updateVaccine {
                    $0.scannedText = scan.text
                    if $0.lot.trimmed.isEmpty, let lot = scan.lot { $0.lot = lot }
                    if !$0.dateKnown, let date = scan.administered {
                        record.day = date
                        $0.dateKnown = true
                    }
                }
                if (record.title.trimmed.isEmpty || record.title == "Vaccination"), let name = scan.name {
                    record.title = name
                }
                scanMessage = scan.text.isEmpty
                    ? "No text found. You can still save the photo and enter details yourself."
                    : "Scan complete. Check the suggested fields against the photo."
            } catch {
                updateVaccine { $0.scannedText = "" }
                scanMessage = "Text could not be read. You can still save the photo."
            }
        }
    }

    private func save() {
        record.title = record.title.trimmed
        if record.kind == .vaccine {
            if record.title.isEmpty { record.title = "Vaccination" }
            updateVaccine { $0.lot = $0.lot.trimmed }
        } else {
            record.vaccine = nil
        }
        record.notes = record.notes.trimmed
        do {
            try store.saveRecord(record, for: petID, newPhoto: photo)
            dismiss()
        } catch { errorText = error.localizedDescription }
    }
}

struct OptionalDay: View {
    let label: String
    @Binding var day: PetDay?

    var body: some View {
        Toggle("Set " + label, isOn: Binding(
            get: { day != nil }, set: { day = $0 ? PetDay(.now) : nil }
        ))
        if day != nil {
            DatePicker(label, selection: Binding(
                get: { day?.date ?? .now }, set: { day = PetDay($0) }
            ), in: ...PetDay(.now).date.addingTimeInterval(43_199), displayedComponents: .date)
        }
    }
}

@MainActor
struct PhotoEditor: View {
    @Binding var data: Data?
    @Binding var id: UUID?
    @Binding var loading: Bool
    let symbol: String
    let onPhoto: ((Data) -> Void)?
    @State private var selection: PhotosPickerItem?
    @State private var errorText: String?
    @EnvironmentObject private var store: PetStore

    init(data: Binding<Data?>, id: Binding<UUID?>, loading: Binding<Bool>,
         symbol: String, onPhoto: ((Data) -> Void)? = nil) {
        _data = data
        _id = id
        _loading = loading
        self.symbol = symbol
        self.onPhoto = onPhoto
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                PhotoTile(image: data.flatMap { UIImage(data: $0) } ?? store.image(id), symbol: symbol, side: 60)
                PhotosPicker(selection: $selection, matching: .images) {
                    Text(data != nil || id != nil ? "Replace Photo" : "Choose Photo")
                }.buttonStyle(.borderless)
                if loading { ProgressView().accessibilityLabel("Loading photo") }
            }
            if !loading && (data != nil || id != nil) {
                Button("Remove Photo", role: .destructive) { data = nil; id = nil; selection = nil }
                    .buttonStyle(.borderless)
            }
        }
        .onChange(of: selection) { value in if value != nil { loading = true } }
        .task(id: selection) {
            guard let item = selection else { return }
            loading = true
            defer {
                if selection == item {
                    loading = false
                    selection = nil
                }
            }
            do {
                guard let original = try await item.loadTransferable(type: Data.self) else {
                    throw ArchiveError.invalidPhoto
                }
                try Task.checkCancellation()
                guard selection == item else { return }
                if let onPhoto { onPhoto(original) }
                else { data = try resizedJPEG(original) }
            } catch is CancellationError {
            } catch {
                if selection == item { errorText = error.localizedDescription }
            }
        }
        .archiveError($errorText)
    }
}

struct PhotoTile: View {
    let image: UIImage?
    let symbol: String
    let side: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 13).fill(Color.accentColor.opacity(0.12))
            if let image {
                Image(uiImage: image).resizable().scaledToFill().frame(width: side, height: side)
            } else {
                Image(systemName: symbol).font(.system(size: side * 0.37)).foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .accessibilityHidden(true)
    }
}

extension View {
    func archiveError(_ message: Binding<String?>) -> some View {
        alert("Couldn’t Complete the Action", isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button("OK", role: .cancel) { message.wrappedValue = nil }
        } message: { Text(message.wrappedValue ?? "") }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Date {
    fileprivate var endOfLocalDay: Date {
        (Calendar.current.dateInterval(of: .day, for: self)?.end ?? self).addingTimeInterval(-1)
    }
}
