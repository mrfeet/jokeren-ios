import AVFoundation
import SwiftUI

/// Choosing the voice of Voice assistance, for the current language of the app. Tapping a voice lets you hear it.
struct VoicePickerView: View {
    private let language: Language
    @AppStorage private var chosen: String
    /// Nil until the list has been loaded.
    @State private var voices: [VoiceChoice]?
    @Environment(\.scenePhase) private var scenePhase

    init(language: Language = .current) {
        self.language = language
        _chosen = AppStorage(wrappedValue: "", VoiceChoice.settingKey(language))
    }

    /// A chosen voice that is no longer on the device counts as automatic.
    private var selected: String {
        guard let voices else { return chosen }
        return voices.contains { $0.id == chosen } ? chosen : ""
    }

    var body: some View {
        Form {
            Section {
                row(id: "", name: L.automaticVoice, detail: nil)
            } footer: {
                // Above the voices: the English list is long.
                Text(L.voiceFooter)
            }
            Section {
                ForEach(voices ?? []) { row(id: $0.id, name: $0.name, detail: L.voiceDetail($0)) }
            }
        }
        .navigationTitle(L.voice)
        .navigationBarTitleDisplayMode(.inline)
        // Back from the Settings app there may be new voices.
        .task(id: scenePhase) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)
            .receive(on: DispatchQueue.main)) { _ in Task { await load() } }
        .onDisappear { SystemSpeech.shared.stopPreview() }
    }

    private func load() async {
        let language = language
        voices = await Task.detached { VoiceChoice.installed(for: language) }.value
    }

    private func row(id: String, name: String, detail: String?) -> some View {
        Button {
            chosen = id
            SystemSpeech.shared.preview(L.spokenTurn(seat: 0), in: language)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if selected == id { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected == id ? .isSelected : [])
    }
}
