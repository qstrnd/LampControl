import SwiftUI

/// Changes one lamp, or adds one by hand.
struct LampEditor: View {
    let home: LampHome
    /// Nil adds a new lamp.
    let entry: LampHome.Entry?
    var onSave: () -> Void = {}
    @State private var draft: LampDraft
    @State private var failure: String?
    @State private var isConfirmingRemoval = false
    @FocusState private var focus: Field?
    @Environment(\.dismiss) private var dismiss

    private enum Field { case host, key }

    init(home: LampHome, entry: LampHome.Entry?, onSave: @escaping () -> Void = {}) {
        self.home = home
        self.entry = entry
        self.onSave = onSave
        _draft = State(initialValue: LampDraft(entry?.lamp))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name", text: $draft.name)
                    Picker("Room", selection: $draft.room) {
                        Text("None").tag("")
                        ForEach(home.savedRooms) { Text($0.name).tag($0.id) }
                    }
                }
                Section {
                    SecureField(entry == nil ? "16 characters" : "Saved. Enter a new key to replace it.",
                                text: $draft.key)
                        // Not a login password: keeps iOS from offering to save the key to Passwords.
                        .textContentType(.oneTimeCode)
                        .focused($focus, equals: .key)
                        .accessibilityLabel("Local key")
                } header: {
                    Text("Local Key")
                } footer: {
                    footer("Stored in the Keychain on this device only. Pairing the lamp again changes its key.",
                           problem: focus == .key ? nil : draft.keyProblem)
                }
                Section {
                    TextField("Find automatically", text: $draft.host)
                        .keyboardType(.numbersAndPunctuation)
                        .focused($focus, equals: .host)
                        .accessibilityLabel("IP address")
                } header: {
                    Text("IP Address")
                } footer: {
                    footer("Updated by itself when the lamp gets a new address.",
                           problem: focus == .host ? nil : draft.hostProblem)
                }
                Section {
                    TextField("Optional", text: $draft.deviceID).accessibilityLabel("Device ID")
                } header: {
                    Text("Device ID")
                } footer: {
                    Text("Recognizes the lamp when you import again.")
                }
                if let entry {
                    Button("Remove Lamp", role: .destructive) { isConfirmingRemoval = true }
                        .confirmationDialog("Remove this lamp?", isPresented: $isConfirmingRemoval) {
                            Button("Remove Lamp", role: .destructive) { perform { try home.remove(entry) } }
                        } message: {
                            Text("Its local key is deleted from this device.")
                        }
                }
            }
            .autocorrectionDisabled()
            .navigationTitle(entry == nil ? "New Lamp" : "Lamp Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(draft.result == nil)
                }
            }
            .failureAlert($failure)
        }
    }

    private func save() {
        guard let result = draft.result else { return }
        perform {
            try home.update(result.lamp, newKey: result.newKey)
            onSave()
            Task {
                await home.refresh()
                await home.search()
            }
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func footer(_ text: String, problem: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let problem { Text(problem).foregroundStyle(.red) }
            Text(text)
        }
    }
}

extension View {
    func failureAlert(_ message: Binding<String?>) -> some View {
        alert("That Didn't Work", isPresented: Binding(
            get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } }
        )) {} message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
