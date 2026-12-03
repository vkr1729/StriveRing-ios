import SwiftUI
import UniformTypeIdentifiers

struct CalibrationView: View {
    @Environment(SessionStore.self) private var store

    @State private var isShowingResetConfirmation = false
    @State private var exportFile: ExportFile?
    @State private var isImporting = false
    @State private var importMessage: String?

    var body: some View {
        ZStack {
            Color.srCanvas.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Profile Tuning")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.srMutedInk)
                        Text("Calibration")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(Color.srInk)
                    }
                    .padding(.top, 4)

                    // Focus Section
                    CalibrationSection(
                        title: "Focus Work Target & Gate",
                        icon: "laptopcomputer",
                        color: .srFocus
                    ) {
                        SettingRow(title: "Daily Focus Requirement", value: "8.0 Hours")
                        SettingRow(title: "Mandatory Minimum Gate", value: "6.0 Hours", subtitle: "Locks in 30/40 points; warns if unfulfilled on weekdays")
                    }

                    // Workout Section
                    CalibrationSection(
                        title: "Workout Turnaround",
                        icon: "figure.run",
                        color: .srWorkout
                    ) {
                        SettingRow(title: "Weekly Consistency Target", value: "5 to 6 Sessions")
                        SettingRow(title: "Qualifying Threshold", value: "≥ 35–40 Mins", subtitle: "Full +20 points awarded for showing up; consistency beats duration")
                    }

                    // Family Section
                    CalibrationSection(
                        title: "Sacred Family & Kid Presence",
                        icon: "figure.2.and.child.holdinghands",
                        color: .srFamily
                    ) {
                        SettingRow(title: "Weekday Evening Window", value: "1.5 to 2.5 Hours", subtitle: "Screen-free dinner, playtime, and bedtime routine")
                        SettingRow(title: "Weekend Target", value: "4.0 Hours", subtitle: "Family presence leads the weekend alignment score (35 pts)")
                    }

                    // Weekend Profile Dynamic Shift
                    CalibrationSection(
                        title: "Weekend Alignment Shift",
                        icon: "sun.max.fill",
                        color: .srBrand
                    ) {
                        SettingRow(title: "Weekend Focus Gate", value: "Deactivated (Optional)", subtitle: "On Saturday & Sunday, focus work is bonus-only so you can rest without guilt")
                        SettingRow(title: "Pillar Priorities", value: "Family + Workout", subtitle: "Weekend alignment is driven by your son's time and hitting 5-6x workouts")
                    }

                    // Drift & Distraction Rules
                    CalibrationSection(
                        title: "Drift & Social Media Rule",
                        icon: "exclamationmark.triangle.fill",
                        color: .srDrift
                    ) {
                        SettingRow(title: "Free Grace Buffer", value: "0 to 30 Mins / Day", subtitle: "Casual decompression during lunch has 0 penalty points")
                        SettingRow(title: "Excess Penalty", value: "-5 / -10 / -20 pts", subtitle: "Up to 60m: -5 · up to 90m: -10 · beyond 90m: -20. Guards against 1–2 hour YouTube & Instagram doomscrolling")
                    }

                    // Data Management
                    VStack(alignment: .leading, spacing: 10) {
                        Text("DATA & BACKUP")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(Color.srMutedInk)
                            .tracking(0.8)

                        Button {
                            exportData()
                        } label: {
                            HStack {
                                Image(systemName: "square.and.arrow.up")
                                Text("Export Sessions JSON (\(store.sessions.count) sessions)")
                                Spacer()
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.srInk)
                            .padding(14)
                            .background(Color.srSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.srLine, lineWidth: 1))
                        }

                        Button {
                            isImporting = true
                        } label: {
                            HStack {
                                Image(systemName: "square.and.arrow.down")
                                Text("Import Sessions JSON File")
                                Spacer()
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.srInk)
                            .padding(14)
                            .background(Color.srSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.srLine, lineWidth: 1))
                        }

                        // Older builds share the export as text: copy it there, paste it here.
                        HStack(spacing: 10) {
                            Text("Exported as text from an older build?")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.srMutedInk)
                            Spacer()
                            PasteButton(payloadType: String.self) { strings in
                                importJSON(Data(strings.joined().utf8))
                            }
                            .labelStyle(.titleAndIcon)
                            .buttonBorderShape(.capsule)
                            .controlSize(.small)
                            .tint(Color.srBrand)
                        }
                        .padding(.horizontal, 4)

                        Button(role: .destructive) {
                            isShowingResetConfirmation = true
                        } label: {
                            HStack {
                                Image(systemName: "trash")
                                Text("Reset All Stored Sessions")
                                Spacer()
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.srDrift)
                            .padding(14)
                            .background(Color.srSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.srLine, lineWidth: 1))
                        }
                    }
                    .padding(.top, 6)
                    .padding(.bottom, 24)
                }
                .padding(.horizontal, 18)
            }
        }
        .navigationTitle("Calibration")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Reset StriveRing Data?", isPresented: $isShowingResetConfirmation) {
            Button("Delete All Sessions", role: .destructive) {
                store.deleteAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to delete all stored time sessions? This cannot be undone.")
        }
        .sheet(item: $exportFile) { file in
            ShareSheet(activityItems: [file.url])
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json, .plainText]) { result in
            switch result {
            case .success(let url):
                let didAccess = url.startAccessingSecurityScopedResource()
                defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
                do {
                    importJSON(try Data(contentsOf: url))
                } catch {
                    importMessage = "Couldn't open the file: \(error.localizedDescription)"
                }
            case .failure(let error):
                importMessage = "Couldn't open the file: \(error.localizedDescription)"
            }
        }
        .alert("Import", isPresented: Binding(
            get: { importMessage != nil },
            set: { if !$0 { importMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importMessage ?? "")
        }
    }

    /// Writes a dated `.json` copy to share, so "Save to Files" yields a file
    /// that Import accepts as-is.
    private func exportData() {
        do {
            let data = try store.exportData()
            let name = "StriveRing-sessions-\(Date.now.formatted(.iso8601.year().month().day())).json"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try data.write(to: url, options: .atomic)
            exportFile = ExportFile(url: url)
        } catch {
            importMessage = "Export failed: \(error.localizedDescription)"
        }
    }

    private func importJSON(_ data: Data) {
        do {
            let result = try store.importData(data)
            importMessage = "Imported \(result.added) session\(result.added == 1 ? "" : "s")"
                + (result.skipped > 0 ? " (\(result.skipped) already present)." : ".")
        } catch {
            importMessage = "That isn't a StriveRing sessions export (\(error.localizedDescription))."
        }
    }
}

private struct ExportFile: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct CalibrationSection<Content: View>: View {
    let title: String
    let icon: String
    let color: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.srInk)
            }

            VStack(spacing: 8) {
                content
            }
        }
        .clearGlass(radius: 18, padding: 14)
    }
}

private struct SettingRow: View {
    let title: String
    let value: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.srMutedInk)
                Spacer()
                Text(value)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.srInk)
            }

            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.srMutedInk.opacity(0.85))
                    .padding(.top, 1)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
