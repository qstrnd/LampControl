import AVFoundation
import SwiftUI
import VisionKit

/// Imports lamps from a QR code or the clipboard, or adds one by hand.
struct AddLampsScreen: View {
    let home: LampHome
    @State private var isCameraAllowed = false
    @State private var isAddingByHand = false
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        ConnectGuide()
                    } label: {
                        Label("How to Connect", systemImage: "questionmark.circle")
                    }
                } footer: {
                    Text("Start here if you don't have your lamps' keys yet.")
                }
                Section {
                    if DataScannerViewController.isSupported, isCameraAllowed {
                        CodeScanner(onCode: importCode)
                            .frame(height: 300)
                            .listRowInsets(EdgeInsets())
                    } else if DataScannerViewController.isSupported {
                        Text("Allow camera access in the Settings app to scan the code.")
                    }
                    PasteButton(payloadType: String.self) { texts in
                        Task { @MainActor in importCode(texts.first ?? "") }
                    }
                } header: {
                    Text("Import Code")
                } footer: {
                    Text("For many lamps at once: scan or paste a code that was made on a computer. It contains the keys of your lamps, so don't share it.")
                }
                Section {
                    Button("Add One Lamp by Hand") { isAddingByHand = true }
                }
            }
            .navigationTitle("Add Lamps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .sheet(isPresented: $isAddingByHand) {
                LampEditor(home: home, entry: nil) { dismiss() }
            }
            .failureAlert($failure)
            .task {
                if DataScannerViewController.isSupported {
                    isCameraAllowed = await AVCaptureDevice.requestAccess(for: .video)
                }
            }
        }
    }

    private func importCode(_ code: String) {
        guard failure == nil else { return }
        do {
            try home.add(LampImport(code: code))
            Task { await home.search() }
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}

private struct CodeScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.onCode = onCode
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onCode: (String) -> Void

        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(
            _ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]
        ) {
            for case .barcode(let code) in items {
                if let text = code.payloadStringValue {
                    onCode(text)
                    return
                }
            }
        }
    }
}
