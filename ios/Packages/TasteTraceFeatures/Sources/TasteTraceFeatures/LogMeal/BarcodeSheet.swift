#if canImport(UIKit)
import AVFoundation
import SwiftUI
import TasteTraceUI
import UIKit
import Vision
import VisionKit

/// Scans a package's barcode, or takes the number typed by hand, and hands it to
/// the view model. Typing is always offered: a crumpled bag won't scan, and the
/// simulator has no camera.
struct BarcodeSheet: View {
    @Bindable var model: LogMealViewModel
    @Environment(\.dismiss) private var dismiss

    private enum CameraAccess { case asking, ready, denied, unsupported }

    @State private var camera: CameraAccess = .asking
    @State private var typedNumber = ""

    private var canLookUpTyped: Bool {
        typedNumber.filter(\.isNumber).count >= 8 && !model.isLookingUpBarcode
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                scanner
                    .frame(maxWidth: .infinity)
                    .frame(height: 280)
                    .background(TTColor.neutralTint)
                    .clipShape(RoundedRectangle(cornerRadius: TTRadius.card, style: .continuous))

                if model.isLookingUpBarcode {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Looking it up…").font(TTFont.body).foregroundStyle(TTColor.textSecondary)
                    }
                } else if let message = model.barcodeError {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(message).font(TTFont.body).foregroundStyle(TTColor.danger)
                        if camera == .ready {
                            SecondaryButton("Scan again", systemImage: "barcode.viewfinder") {
                                model.barcodeState = .idle
                            }
                        }
                    }
                } else if camera == .ready {
                    Text("Point the camera at the barcode on the package.")
                        .font(TTFont.body).foregroundStyle(TTColor.textSecondary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Or type the number under the bars")
                        .font(TTFont.caption).foregroundStyle(TTColor.textSecondary)
                    HStack(spacing: 10) {
                        TextField("028400589864", text: $typedNumber)
                            .keyboardType(.numberPad)
                            .font(TTFont.body).foregroundStyle(TTColor.inputText)
                            .accessibilityLabel("Barcode number")
                        Button("Look up") {
                            Task { await model.lookUp(barcode: typedNumber) }
                        }
                        .font(TTFont.bodySemibold).foregroundStyle(TTColor.primary).buttonStyle(.plain)
                        .disabled(!canLookUpTyped)
                        .opacity(canLookUpTyped ? 1 : 0.5)
                    }
                    .padding(12)
                    .background(TTColor.card, in: RoundedRectangle(cornerRadius: TTRadius.tile, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: TTRadius.tile, style: .continuous).stroke(TTColor.cardBorder, lineWidth: 1))
                }

                Spacer()
            }
            .padding(20)
            .background(TTColor.background)
            .navigationTitle("Scan a barcode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task { await askForCamera() }
        }
    }

    @ViewBuilder
    private var scanner: some View {
        switch camera {
        case .asking:
            ProgressView()
        case .ready:
            // Paused while looking up and after a miss, so one package in view
            // isn't sent over and over.
            BarcodeScanner(isScanning: model.barcodeState == .idle) { code in
                Task { await model.lookUp(barcode: code) }
            }
        case .denied:
            VStack(spacing: 10) {
                Text("TasteTrace can't use the camera. Turn it on in Settings, or type the number below.")
                    .font(TTFont.body).foregroundStyle(TTColor.textSecondary).multilineTextAlignment(.center)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .font(TTFont.bodySemibold).foregroundStyle(TTColor.primary)
            }
            .padding(20)
        case .unsupported:
            Text("Scanning isn't available on this device. Type the number below.")
                .font(TTFont.body).foregroundStyle(TTColor.textSecondary).multilineTextAlignment(.center)
                .padding(20)
        }
    }

    private func askForCamera() async {
        guard DataScannerViewController.isSupported else { camera = .unsupported; return }
        guard await AVCaptureDevice.requestAccess(for: .video) else { camera = .denied; return }
        // Still false when Screen Time restricts the camera.
        camera = DataScannerViewController.isAvailable ? .ready : .denied
    }
}

/// The system's live scanner, limited to the barcodes printed on food. Frames
/// are read on the phone and never leave it. UPC-A arrives as EAN-13 with a
/// leading zero, which the server expects.
private struct BarcodeScanner: UIViewControllerRepresentable {
    let isScanning: Bool
    let onScan: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        context.coordinator.onScan = onScan
        if isScanning {
            if !controller.isScanning { try? controller.startScanning() }
        } else if controller.isScanning {
            controller.stopScanning()
        }
    }

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onScan: (String) -> Void
        init(onScan: @escaping (String) -> Void) { self.onScan = onScan }

        func dataScanner(
            _ dataScanner: DataScannerViewController,
            didAdd addedItems: [RecognizedItem],
            allItems: [RecognizedItem]
        ) {
            for case let .barcode(barcode) in addedItems {
                if let code = barcode.payloadStringValue {
                    onScan(code)
                    return
                }
            }
        }
    }
}
#endif
