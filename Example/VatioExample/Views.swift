import AVFoundation
import PhotosUI
import SwiftUI
import Vatio

struct HomeView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("Tu app") {
                    Label("Pedidos", systemImage: "shippingbox")
                    Label("Pagos", systemImage: "creditcard")
                    Label("Perfil", systemImage: "person")
                }
                Section {
                    Text("Escribe una pregunta abajo: la app pasa a la pestaña Asistente y el agente responde ahí.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Inicio")
        }
    }
}

struct AskBar: View {
    var placeholder = "Pregúntale al asistente"
    var onSubmit: (String) -> Void
    @State private var text = ""

    var body: some View {
        HStack(spacing: 8) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.send)
                .onSubmit(submit)
            Button(action: submit) {
                Image(systemName: "arrow.up.circle.fill").font(.title2)
            }
            .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func submit() {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        text = ""
        onSubmit(question)
    }
}

struct ConversationView: View {
    @ObservedObject var store: ChatStore
    @ObservedObject var chat: VatioChat

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if chat.messages.isEmpty {
                            Text(store.isConfigured ? "Todavía no hay conversación." : "Configura workspace y token en Ajustes.")
                                .foregroundStyle(.secondary)
                                .padding(.top, 40)
                        }
                        ForEach(chat.messages) { message in
                            Bubble(
                                message: message,
                                paints: message.role == .assistant && !store.settled.contains(message.id),
                                onProgress: { proxy.scrollTo(message.id, anchor: .bottom) },
                                onFinish: { store.settle([message]) }
                            )
                            .id(message.id)
                            // The options and cards under a reply take a tap
                            // only while it is the last message: a tap is a
                            // message of its own, so it closes them too.
                            let isLast = message.id == chat.messages.last?.id
                            let options = message.buttons.filter(\.isOption)
                            if !options.isEmpty {
                                OptionChips(options: options, isOpen: isLast) { store.tap($0) }
                            }
                            if !message.cards.isEmpty {
                                CardRow(cards: message.cards, isOpen: isLast) { store.tap($0) }
                            }
                            if let confirmation = message.confirmation {
                                ConfirmationCard(chat: chat, confirmation: confirmation)
                            }
                        }
                        if let feedback = chat.feedback, feedback.isOpen || feedback.rating != nil {
                            FeedbackCard(chat: chat, feedback: feedback)
                                .id("feedback")
                                .onAppear { withAnimation { proxy.scrollTo("feedback", anchor: .bottom) } }
                        }
                        if chat.isTyping {
                            HStack {
                                ProgressView()
                                Text("Escribiendo…").font(.footnote).foregroundStyle(.secondary)
                                Spacer()
                            }
                            .id("typing")
                        }
                        if let error = store.sendError ?? chat.lastError?.message {
                            Text(error).font(.footnote).foregroundStyle(.red)
                        }
                    }
                    .padding()
                }
                .onChange(of: chat.messages.last?.id) { id in
                    withAnimation { proxy.scrollTo(id, anchor: .bottom) }
                }
                .onChange(of: chat.isTyping) { typing in
                    if typing { withAnimation { proxy.scrollTo("typing", anchor: .bottom) } }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Composer { text, files in store.send(text, attachments: files) }
            }
            .navigationTitle("Asistente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    StatusDot(status: chat.status)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Nueva") { chat.startOver() }
                        .disabled(chat.messages.isEmpty)
                }
            }
        }
    }
}

struct Bubble: View {
    let message: VatioMessage
    var paints = false
    var onProgress: () -> Void = {}
    var onFinish: () -> Void = {}

    // A link the reply sends as a button is drawn as one under the bubble,
    // and comes out of the text above it.
    private var buttons: [(title: String, url: URL)] {
        message.buttons.compactMap { button in
            guard button.type == "url", let url = button.url else { return nil }
            return (button.title, url)
        }
    }

    var body: some View {
        HStack {
            if message.isFromVisitor { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(message.attachments) { AttachmentView(attachment: $0, onVisitorSide: message.isFromVisitor) }
                    // A file-only message carries a stand-in ("Image"); the file
                    // above already says it.
                    if !message.isMediaLabel && !message.content.isEmpty {
                        TypewriterText(text: message.textWithoutButtons, paints: paints, onProgress: onProgress, onFinish: onFinish)
                    }
                }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(message.isFromVisitor ? Color.accentColor : Color(.secondarySystemBackground))
                    .foregroundStyle(message.isFromVisitor ? .white : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .opacity(message.isPending ? 0.6 : 1)
                ForEach(buttons, id: \.url) { button in
                    Link(destination: button.url) {
                        Label(button.title, systemImage: "arrow.up.right")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            if !message.isFromVisitor { Spacer(minLength: 40) }
        }
    }
}

/// The options a tool returned, under the reply that offers them: a chip
/// each, with its description under the title when it has one. Their titles
/// come out of the text above (`textWithoutButtons`), and a tap goes out with
/// `chat.tap`.
struct OptionChips: View {
    let options: [VatioButton]
    let isOpen: Bool
    var onTap: (VatioButton) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { option in
                    Button { onTap(option) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.title).font(.subheadline)
                            if let description = option.description {
                                Text(description).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .disabled(!isOpen)
    }
}

/// The cards a reply shows, side by side: picture, title, text and button. A
/// link opens its url, an option goes out with `chat.tap`.
struct CardRow: View {
    let cards: [VatioCard]
    let isOpen: Bool
    var onTap: (VatioButton) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(Array(cards.enumerated()), id: \.offset) { _, card in
                    VStack(alignment: .leading, spacing: 6) {
                        if let image = card.image {
                            AsyncImage(url: image) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                Color(.tertiarySystemFill)
                            }
                            .frame(width: 200, height: 120)
                            .clipped()
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(card.title).font(.subheadline.weight(.semibold))
                            if let text = card.text {
                                Text(text).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                            }
                            Spacer(minLength: 0)
                            if let button = card.button {
                                CardButton(button: button, isOpen: isOpen, onTap: onTap)
                            }
                        }
                        .padding([.horizontal, .bottom], 10)
                        .padding(.top, card.image == nil ? 10 : 0)
                    }
                    .frame(width: 200, alignment: .leading)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
            // Every card as tall as the tallest, so the buttons line up.
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct CardButton: View {
    let button: VatioButton
    let isOpen: Bool
    var onTap: (VatioButton) -> Void

    var body: some View {
        if button.isOption {
            Button { onTap(button) } label: { Text(button.title).frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .disabled(!isOpen)
        } else if button.type == "url", let url = button.url {
            Link(destination: url) {
                Label(button.title, systemImage: "arrow.up.right").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }
}

struct StatusDot: View {
    let status: VatioChat.Status

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .fixedSize()
    }

    private var color: Color {
        switch status {
        case .connected: return .green
        case .connecting, .reconnecting: return .orange
        case .idle, .closed: return .gray
        }
    }

    private var label: String {
        switch status {
        case .idle: return "sin conversación"
        case .connecting: return "conectando"
        case .connected: return "en vivo"
        case .reconnecting: return "reconectando"
        case .closed: return "cerrado"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: ChatStore
    @State private var workspace = ""
    @State private var token = ""
    @State private var baseURL = ""
    @State private var agent: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("workspace (slug)", text: $workspace)
                    TextField("vatpub_…", text: $token)
                    TextField("https://vatio.ai", text: $baseURL)
                        .keyboardType(.URL)
                } header: {
                    Text("Workspace")
                } footer: {
                    Text("Agrega ios-app://\(Bundle.main.bundleIdentifier ?? "") a los orígenes del token: vatio keys origins.")
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                Section {
                    Button("Guardar y conectar") { apply() }
                    if let agent { Text(agent).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Ajustes")
            .onAppear {
                workspace = store.workspace
                token = store.token
                baseURL = store.baseURL
            }
        }
    }

    private func apply() {
        store.workspace = workspace.trimmingCharacters(in: .whitespaces)
        store.token = token.trimmingCharacters(in: .whitespaces)
        store.baseURL = baseURL.trimmingCharacters(in: .whitespaces)
        store.rebuild()
        agent = "Verificando…"
        Task {
            do {
                let config = try await store.chat.vatio.config()
                agent = "Conectado a \(config.agentName) (\(config.environment))"
            } catch let error as VatioError {
                agent = "\(error.code): \(error.message)"
            } catch {
                agent = error.localizedDescription
            }
        }
    }
}

/// Shows a reply that arrived whole as if it were being written, the way the
/// web widget does: the SDK delivers the complete message, and the effect is
/// purely on screen. Faster the more text is left, so a long answer never
/// keeps the reader waiting. Tap to show it all at once.
struct TypewriterText: View {
    let text: String
    let paints: Bool
    var onProgress: () -> Void = {}
    var onFinish: () -> Void = {}

    @State private var shown: Int

    init(text: String, paints: Bool, onProgress: @escaping () -> Void = {}, onFinish: @escaping () -> Void = {}) {
        self.text = text
        self.paints = paints
        self.onProgress = onProgress
        self.onFinish = onFinish
        _shown = State(initialValue: paints ? 0 : text.count)
    }

    var body: some View {
        Text(LocalizedStringKey(String(text.prefix(shown))))
            .onTapGesture { finish() }
            .onChange(of: paints) { paints in
                if !paints { shown = text.count }
            }
            .task(id: text) { await paint() }
    }

    private func paint() async {
        // A reply that stopped needing the effect before this view appeared
        // -- history loaded by resume() is settled right after -- missed the
        // onChange above, so show it whole here.
        guard paints else {
            shown = text.count
            return
        }
        var last = Date()
        while shown < text.count {
            try? await Task.sleep(nanoseconds: 16_000_000)
            if Task.isCancelled || !paints { return }

            let now = Date()
            let elapsed = now.timeIntervalSince(last)
            last = now
            // Characters per second, as in the widget: behind / 0.4s, 170...900.
            let rate = min(900, max(170, Double(text.count - shown) / 0.4))
            shown = min(text.count, shown + max(1, Int((rate * elapsed).rounded())))
            onProgress()
        }
        onFinish()
    }

    private func finish() {
        guard shown < text.count else { return }
        shown = text.count
        onFinish()
    }
}

/// What Vatio's feedback moment looks like in this app. The SDK only says
/// when to ask (`chat.feedback`) and takes the answer (`rate`,
/// `dismissFeedback`); the card is yours to design.
/// A confirmation card, under the reply that asked for it. The SDK says what
/// it says and where it stands (`message.confirmation`) and takes the tap
/// (`answerConfirmation`); the card is yours to design.
struct ConfirmationCard: View {
    @ObservedObject var chat: VatioChat
    let confirmation: VatioConfirmation

    @State private var sending = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(confirmation.text).font(.subheadline.weight(.semibold))
            if confirmation.isOpen {
                HStack(spacing: 8) {
                    Button { answer(confirm: false) } label: { Text("Cancelar").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                    Button { answer(confirm: true) } label: { Text("Confirmar").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                Text(status).font(.footnote).foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .disabled(sending)
    }

    private var status: String {
        switch confirmation.status {
        case .confirming: return "Confirmando…"
        case .confirmed: return confirmation.message ?? "Listo"
        case .failed: return "No se pudo hacer"
        case .cancelled: return "Cancelado"
        case .pending, .expired: return "Se venció sin respuesta"
        case .other: return "Ya no está abierta"
        }
    }

    private func answer(confirm: Bool) {
        sending = true
        error = nil
        Task {
            do {
                try await chat.answerConfirmation(confirmation.id, confirm: confirm)
            } catch {
                self.error = (error as? VatioError)?.message ?? error.localizedDescription
            }
            sending = false
        }
    }
}

struct FeedbackCard: View {
    @ObservedObject var chat: VatioChat
    let feedback: VatioFeedback

    @State private var picked: VatioFeedback.Rating?
    @State private var comment = ""
    @State private var sending = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if feedback.rating != nil {
                Label("¡Gracias por tu opinión!", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                HStack {
                    Text(feedback.question ?? "¿Cómo lo hizo \(feedback.agentName)?").font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("Omitir") { answer { try await chat.dismissFeedback() } }
                        .font(.footnote)
                }
                HStack(spacing: 8) {
                    ForEach(VatioFeedback.Rating.allCases, id: \.self) { rating in
                        Button { choose(rating) } label: {
                            Text(label(rating)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(picked == rating ? .accentColor : .secondary)
                    }
                }
                if let picked, picked != .good {
                    TextField("¿Qué pudo salir mejor? (opcional)", text: $comment, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...4)
                    Button("Enviar") {
                        answer { try await chat.rate(picked, comment: comment.isEmpty ? nil : comment) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .disabled(sending)
    }

    private func label(_ rating: VatioFeedback.Rating) -> String {
        switch rating {
        case .good: return "Bien"
        case .neutral: return "Más o menos"
        case .bad: return "Mal"
        }
    }

    // "Bien" needs no explanation, so it goes straight out.
    private func choose(_ rating: VatioFeedback.Rating) {
        picked = rating
        if rating == .good { answer { try await chat.rate(.good) } }
    }

    private func answer(_ call: @escaping () async throws -> Void) {
        sending = true
        error = nil
        Task {
            do { try await call() } catch { self.error = (error as? VatioError)?.message ?? error.localizedDescription }
            sending = false
        }
    }
}

/// The conversation's input: text, a photo from the library, or a voice note.
struct Composer: View {
    var onSend: (String, [VatioUpload]) -> Void

    @State private var text = ""
    @State private var photo: PhotosPickerItem?
    @StateObject private var recorder = VoiceRecorder()

    var body: some View {
        HStack(spacing: 8) {
            PhotosPicker(selection: $photo, matching: .images) {
                Image(systemName: "paperclip").font(.title3)
            }
            if recorder.isRecording {
                Label("Grabando… toca para enviar", systemImage: "waveform")
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField("Escribe un mensaje", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.send)
                    .onSubmit(sendText)
            }
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                Button(action: toggleRecording) {
                    Image(systemName: recorder.isRecording ? "stop.circle.fill" : "mic.circle.fill").font(.title2)
                }
                .tint(recorder.isRecording ? .red : .accentColor)
            } else {
                Button(action: sendText) { Image(systemName: "arrow.up.circle.fill").font(.title2) }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
        .onChange(of: photo) { item in
            guard let item else { return }
            photo = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                let type = item.supportedContentTypes.first
                let ext = type?.preferredFilenameExtension ?? "jpg"
                onSend("", [VatioUpload(data: data, filename: "foto.\(ext)", contentType: type?.preferredMIMEType ?? "image/jpeg")])
            }
        }
    }

    private func sendText() {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        text = ""
        onSend(message, [])
    }

    private func toggleRecording() {
        if recorder.isRecording {
            if let note = recorder.stop() { onSend("", [note]) }
        } else {
            Task { await recorder.start() }
        }
    }
}

/// Records an AAC .m4a, one of the formats Vatio transcribes.
@MainActor
final class VoiceRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    private var recorder: AVAudioRecorder?
    private let url = FileManager.default.temporaryDirectory.appendingPathComponent("nota.m4a")

    func start() async {
        guard await Self.permission() else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try? session.setActive(true)
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
        ]
        recorder = try? AVAudioRecorder(url: url, settings: settings)
        isRecording = recorder?.record() ?? false
    }

    func stop() -> VatioUpload? {
        recorder?.stop()
        recorder = nil
        isRecording = false
        return try? VatioUpload(fileURL: url)
    }

    private static func permission() async -> Bool {
        await withCheckedContinuation { continuation in
            if #available(iOS 17, *) {
                AVAudioApplication.requestRecordPermission { continuation.resume(returning: $0) }
            } else {
                AVAudioSession.sharedInstance().requestRecordPermission { continuation.resume(returning: $0) }
            }
        }
    }
}

/// How this app draws a file on a message: the image, a player for a voice
/// note, a link for anything else. While pending there is no URL yet.
struct AttachmentView: View {
    let attachment: VatioAttachment
    let onVisitorSide: Bool
    @State private var player: AVPlayer?

    var body: some View {
        switch attachment.kind {
        case .image:
            AsyncImage(url: attachment.url) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                ProgressView().frame(width: 160, height: 120)
            }
            .frame(maxWidth: 220, maxHeight: 220)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        case .audio:
            Button {
                guard let url = attachment.url else { return }
                player = AVPlayer(url: url)
                player?.play()
            } label: {
                Label("Nota de voz", systemImage: "play.circle.fill")
            }
            .foregroundStyle(onVisitorSide ? .white : .accentColor)
        case .video, .file:
            if let url = attachment.url {
                Link(destination: url) { Label(attachment.filename, systemImage: "doc") }
                    .foregroundStyle(onVisitorSide ? .white : .accentColor)
            } else {
                Label(attachment.filename, systemImage: "doc")
            }
        }
    }
}
