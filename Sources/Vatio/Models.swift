import Foundation
import UniformTypeIdentifiers

/// One message in a conversation, as the visitor sees it.
public struct VatioMessage: Identifiable, Hashable, Sendable {
    public enum Role: Hashable, Sendable {
        case user
        case assistant
        /// A role this SDK version does not know yet, passed through as sent.
        case other(String)

        init(_ raw: String) {
            switch raw {
            case "user": self = .user
            case "assistant": self = .assistant
            default: self = .other(raw)
            }
        }
    }

    /// Server id. Negative while `isPending`, because the server has not
    /// assigned one yet.
    public let id: Int
    public let role: Role
    /// Markdown, as the agent wrote it. Render it as untrusted text.
    public let content: String
    public let createdAt: Date?
    /// True for a message the visitor just sent that the server has not
    /// acknowledged yet. It is shown straight away so the question is on
    /// screen before the network answers.
    public let isPending: Bool
    /// The visitor's own files. While `isPending` their `url` is nil.
    public let attachments: [VatioAttachment]
    /// `content` is only a stand-in ("Image", "Audio") for a message that was
    /// just a file: draw the attachment, not the word.
    public let isMediaLabel: Bool
    /// What the agent's reply puts under its text: one link (`url`), or up to
    /// ten options to tap (`reply`). `content` still names each one as the
    /// agent wrote it, for a client that draws none: to draw them, show
    /// `textWithoutButtons` and a button per entry under it, and send an
    /// option's tap with `VatioChat.tap`.
    public let buttons: [VatioButton]
    /// Cards the reply shows, two to ten, each with a picture, a title, a text
    /// and a button (a link or an option); empty on every other message. Each
    /// card's title is still a line of `content`, which `textWithoutButtons`
    /// leaves out.
    public let cards: [VatioCard]
    /// On the visitor's own message that was a tap: the option's id. Nil on
    /// every other message.
    public let buttonID: String?
    /// A card asking the visitor to confirm what the agent is about to do
    /// for them, on the reply that asked for it; nil on every other message.
    /// Only their tap answers it: `VatioChat.answerConfirmation`.
    public let confirmation: VatioConfirmation?

    public var isFromVisitor: Bool { role == .user }

    /// `content` without what its buttons and cards draw, for the text above
    /// them: a button's link (a link on a line of its own takes the line with
    /// it, one inside a sentence leaves its words), and the lines that name an
    /// option or a card. How Vatio takes them out of a WhatsApp message.
    public var textWithoutButtons: String {
        let linked = buttons.filter(\.isLink).reduce(content) { text, button in withoutLink(text, button.link ?? "") }
        let titles = Set((buttons.filter(\.isOption).map(\.title) + cards.map(\.title)).map(plainLine).filter { !$0.isEmpty })
        guard !titles.isEmpty else { return linked }
        return linked.components(separatedBy: "\n")
            .filter { line in
                let plain = plainLine(line)
                return plain.isEmpty || !titles.contains(plain)
            }
            .joined(separator: "\n")
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public init(
        id: Int, role: Role, content: String, createdAt: Date? = nil, isPending: Bool = false,
        attachments: [VatioAttachment] = [], isMediaLabel: Bool = false, buttons: [VatioButton] = [],
        cards: [VatioCard] = [], buttonID: String? = nil, confirmation: VatioConfirmation? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.createdAt = createdAt
        self.isPending = isPending
        self.attachments = attachments
        self.isMediaLabel = isMediaLabel
        self.buttons = buttons
        self.cards = cards
        self.buttonID = buttonID
        self.confirmation = confirmation
    }

    func with(confirmation: VatioConfirmation?) -> VatioMessage {
        VatioMessage(
            id: id, role: role, content: content, createdAt: createdAt, isPending: isPending,
            attachments: attachments, isMediaLabel: isMediaLabel, buttons: buttons, cards: cards,
            buttonID: buttonID, confirmation: confirmation
        )
    }
}

/// What a button under a reply says and does:
/// - `url`: a link, which opens `url`.
/// - `reply`: an option a tool returned. `VatioChat.tap` sends it, as the
///   visitor saying `title`, and the agent gets its `id` with it.
///
/// Skip a button whose type you do not know.
public struct VatioButton: Hashable, Sendable {
    /// `url` or `reply`.
    public let type: String
    /// What the button says, in the visitor's language.
    public let title: String
    /// Where it goes, for a `url` button.
    public var url: URL? { link.flatMap(URL.init(string:)) }
    /// What the agent gets when it is tapped, for a `reply` button.
    public let id: String?
    /// An optional line under the title, for a `reply` button.
    public let description: String?

    // As sent, which is how it is written in `content` too.
    let link: String?

    /// A link.
    public init(type: String = "url", title: String, url: String) {
        self.init(type: type, title: title, link: url, id: nil, description: nil)
    }

    /// An option, for `VatioChat.tap` when all you kept is its id.
    public init(id: String, title: String, description: String? = nil) {
        self.init(type: "reply", title: title, link: nil, id: id, description: description)
    }

    init(type: String, title: String, link: String?, id: String?, description: String?) {
        self.type = type
        self.title = title
        self.link = link
        self.id = id
        self.description = description
    }

    /// An option `VatioChat.tap` takes: a `reply` button with its id.
    public var isOption: Bool { type == "reply" && id != nil }

    var isLink: Bool {
        guard type == "url", let link = link?.lowercased() else { return false }
        return link.hasPrefix("https://") || link.hasPrefix("http://")
    }
}

/// A card the reply shows: draw them side by side, each with its picture,
/// title, text and button. A card without a picture is still a card.
public struct VatioCard: Hashable, Sendable {
    public let title: String
    /// A short text under the title; nil when there is none.
    public let text: String?
    /// The picture, https; nil when there is none.
    public let image: URL?
    /// A link that opens its `url`, or an option `VatioChat.tap` sends; nil
    /// when the card has none.
    public let button: VatioButton?

    public init(title: String, text: String? = nil, image: URL? = nil, button: VatioButton? = nil) {
        self.title = title
        self.text = text
        self.image = image
        self.button = button
    }
}

/// A card asking the visitor to confirm something the agent is about to do
/// for them (book, pay, cancel), from a tool that waits for their own yes.
/// Draw `text` with Confirm and Cancel while `isOpen`, and its status
/// otherwise. Only the visitor's tap answers it, with
/// `VatioChat.answerConfirmation`: the agent cannot, and a "yes" typed in
/// the chat does not.
public struct VatioConfirmation: Identifiable, Hashable, Sendable {
    public enum Status: Hashable, Sendable {
        /// Waiting for the tap: draw Confirm and Cancel while `expiresAt` is ahead.
        case pending
        /// Confirm was tapped and the call is out.
        case confirming
        /// Done. `message` has the business's own words, when it gave any.
        case confirmed
        /// Confirm was tapped and it could not be done.
        case failed
        /// Cancel was tapped, or the agent called it off.
        case cancelled
        /// Nobody tapped it in time.
        case expired
        /// A status this SDK version does not know yet, passed through as
        /// sent. Treat it as closed.
        case other(String)

        init(_ raw: String) {
            switch raw {
            case "pending": self = .pending
            case "confirming": self = .confirming
            case "confirmed": self = .confirmed
            case "failed": self = .failed
            case "cancelled": self = .cancelled
            case "expired": self = .expired
            default: self = .other(raw)
            }
        }
    }

    public let id: String
    public let status: Status
    /// What it will do, in the business's own words or the tool's.
    public let text: String
    /// When it lapses unanswered; nil when it does not.
    public let expiresAt: Date?
    public let answeredAt: Date?
    /// What came of it, in the business's own words, once `confirmed`; nil
    /// otherwise. The agent's reply about it arrives as a message either way.
    public let message: String?

    /// Still takes a tap: pending, and not past `expiresAt`.
    public var isOpen: Bool {
        status == .pending && (expiresAt.map { $0 > Date() } ?? true)
    }

    public init(
        id: String, status: Status, text: String, expiresAt: Date? = nil, answeredAt: Date? = nil,
        message: String? = nil
    ) {
        self.id = id
        self.status = status
        self.text = text
        self.expiresAt = expiresAt
        self.answeredAt = answeredAt
        self.message = message
    }
}

private let leftover = try! NSRegularExpression(pattern: "^[\\s\\p{P}\\p{S}]*$")

private func withoutLink(_ text: String, _ url: String) -> String {
    let escaped = NSRegularExpression.escapedPattern(for: url)
    guard let markdown = try? NSRegularExpression(pattern: "\\[([^\\]\\n]*)\\]\\(" + escaped + "\\)"),
          let bare = try? NSRegularExpression(pattern: escaped + "\\.?") else { return text }
    var lines = text.components(separatedBy: "\n")
    guard let index = lines.firstIndex(where: { firstMatch(markdown, in: $0) != nil || $0.contains(url) }) else {
        return text
    }

    let line = lines[index] as NSString
    let kept: String?
    if let match = firstMatch(markdown, in: lines[index]) {
        let label = line.substring(with: match.range(at: 1))
        let rest = line.replacingCharacters(in: match.range, with: "")
        kept = isLeftover(rest) ? nil : line.replacingCharacters(in: match.range, with: label)
    } else if let match = firstMatch(bare, in: lines[index]) {
        let rest = line.replacingCharacters(in: match.range, with: "")
        kept = isLeftover(rest) ? nil : rest
    } else {
        kept = lines[index]
    }
    if let kept { lines[index] = kept } else { lines.remove(at: index) }
    return lines.joined(separator: "\n")
        .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        .replacingOccurrences(of: "[ \t]{2,}", with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

// A list's mark at the start of a line: "1.", "-", "•", "a)", or a run of
// emoji. `[0-9]`, not `\d`: ICU's `\d` takes any script's digits, and the
// web SDK's (JavaScript's) only these.
private let listMark = try! NSRegularExpression(
    pattern: "^\\s*(?:(?:[-*•·–—]|[0-9]{1,2}[.)]|[a-z][.)])\\s+|[\\p{So}\\uFE0F\\u200D]+\\s*)",
    options: [.caseInsensitive]
)

// A line as Vatio compares it with an option's or a card's title: without a
// list's mark, bold or a closing period, in lower case.
private func plainLine(_ text: String) -> String {
    let line = text.precomposedStringWithCompatibilityMapping
        .replacingOccurrences(of: "\\*\\*|__|`", with: "", options: .regularExpression)
    return listMark
        .stringByReplacingMatches(in: line, range: NSRange(line.startIndex..., in: line), withTemplate: "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "[\\s.,;!]+$", with: "", options: .regularExpression)
        .replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression)
        .lowercased()
}

private func firstMatch(_ regex: NSRegularExpression, in string: String) -> NSTextCheckingResult? {
    regex.firstMatch(in: string, range: NSRange(string.startIndex..., in: string))
}

private func isLeftover(_ string: String) -> Bool {
    firstMatch(leftover, in: string) != nil
}

/// A file on a message.
public struct VatioAttachment: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case image, audio, video, file
    }

    public let id: Int
    public let filename: String
    public let contentType: String
    public let byteSize: Int
    public let kind: Kind
    /// Absolute and signed; loads without the chat credential. Nil while the
    /// message is pending.
    public let url: URL?
}

/// A file to attach to `send`: an image (JPEG, PNG, WebP, GIF, HEIC), a PDF,
/// a text file, or audio (M4A, MP3, OGG, WAV, AAC, FLAC), up to 8 MB. A voice
/// note is transcribed, and the transcript becomes the message's content.
public struct VatioUpload: Sendable {
    public static let maxBytes = 8 * 1024 * 1024

    public let data: Data
    public let filename: String
    public let contentType: String

    public init(data: Data, filename: String, contentType: String) {
        self.data = data
        self.filename = filename
        self.contentType = contentType
    }

    /// Reads a local file, taking its type from the extension -- an
    /// `AVAudioRecorder` .m4a, a photo exported to disk, a picked PDF.
    public init(fileURL: URL) throws {
        let type = UTType(filenameExtension: fileURL.pathExtension)
        self.init(
            data: try Data(contentsOf: fileURL),
            filename: fileURL.lastPathComponent,
            contentType: type?.preferredMIMEType ?? "application/octet-stream"
        )
    }

    var kind: VatioAttachment.Kind {
        if contentType.hasPrefix("image/") { return .image }
        if contentType.hasPrefix("audio/") { return .audio }
        if contentType.hasPrefix("video/") { return .video }
        return .file
    }
}

/// How a reply is delivered. Fixed when a conversation starts.
public enum ReplyStyle: String, Sendable {
    /// One complete reply, sent the moment it is ready. The default.
    case stream
    /// Two or three short messages, each preceded by a typing indicator.
    case paced
    /// One complete reply and no typing events.
    case instant
}

/// The agent's public branding and the widget copy, set in the inbox's Web chat page.
public struct VatioConfig: Sendable {
    public let workspace: String
    public let environment: String
    public let agentName: String
    public let avatarURL: URL?
    public let about: String?
    /// `#RRGGBB`.
    public let accentColor: String?
    public let title: String?
    public let greeting: String?
    public let suggestions: [String]
    /// `en`, `es` or `pt`: the language for your UI's own labels. The agent
    /// answers in whatever language the visitor writes.
    public let locale: String?
}

/// A past conversation of this visitor, as returned by `Vatio.conversations`.
public struct VatioConversation: Identifiable, Hashable, Sendable {
    public let id: Int
    /// What the visitor opened with.
    public let title: String
    /// The last thing said.
    public let preview: String
    public let startedAt: Date?
    public let updatedAt: Date?

    let chatToken: String
    let expiresAt: Date?
}

/// A moment to ask the visitor how it went, offered by Vatio once per
/// conversation when a request looks resolved.
public struct VatioFeedback: Hashable, Sendable {
    public enum Rating: String, Sendable, CaseIterable {
        case good, neutral, bad
    }

    /// The agent that answered, for "How did <name> do?".
    public let agentName: String
    /// The reply the moment is attached to.
    public let messageID: Int
    /// The agent's own words to ask with, written for this conversation.
    /// nil when there are none; ask in your own words then.
    public let question: String?
    /// Set once the visitor answered.
    public let rating: Rating?
    public let submittedAt: Date?
    public let dismissed: Bool

    /// Still waiting for the visitor: neither rated nor dismissed.
    public var isOpen: Bool { rating == nil && !dismissed }
}

public struct VatioError: LocalizedError, Sendable, Equatable {
    /// Machine-readable: `origin_not_allowed`, `rate_limited`,
    /// `no_agent_deployed`, `blank_content`, `content_too_long`, … or
    /// `network_error` when the request never got an answer.
    public let code: String
    public let message: String
    /// HTTP status, when there was a response.
    public let status: Int?

    public init(code: String, message: String, status: Int? = nil) {
        self.code = code
        self.message = message
        self.status = status
    }

    public var errorDescription: String? { message }
}

// MARK: - Wire shapes

struct WireMessage: Decodable {
    let id: Int
    let role: String
    let content: String?
    let created_at: String?
    let occurred_at: String?
    let attachments: [WireAttachment]?
    let content_is_media_label: Bool?
    let buttons: [WireButton]?
    let cards: [WireCard]?
    let button_id: String?
    let confirmation: WireConfirmation?

    var message: VatioMessage {
        VatioMessage(
            id: id,
            role: .init(role),
            content: content ?? "",
            createdAt: parseDate(occurred_at ?? created_at),
            attachments: (attachments ?? []).map(\.attachment),
            isMediaLabel: content_is_media_label ?? false,
            buttons: (buttons ?? []).compactMap(\.button),
            cards: (cards ?? []).compactMap(\.card),
            buttonID: button_id,
            confirmation: confirmation?.confirmation
        )
    }
}

struct WireConfirmation: Decodable {
    let id: String?
    let status: String?
    let text: String?
    let expires_at: String?
    let answered_at: String?
    let message: String?

    // Nil without an id, so a card of a shape this version cannot read
    // leaves its message alone.
    var confirmation: VatioConfirmation? {
        guard let id else { return nil }
        return VatioConfirmation(
            id: id,
            status: .init(status ?? ""),
            text: text ?? "",
            expiresAt: parseDate(expires_at),
            answeredAt: parseDate(answered_at),
            message: message
        )
    }
}

/// The answer to a tap: the card, and on a 409 also why it was closed.
struct WireConfirmationEnvelope: Decodable {
    let confirmation: WireConfirmation?
    let error: String?
    let error_description: String?
}

struct WireButton: Decodable {
    let type: String?
    let title: String?
    let url: String?
    let id: String?
    let description: String?

    // Nil without what its type needs (a link's url, an option's id), so a
    // button of a shape this version cannot read is left out.
    var button: VatioButton? {
        guard let title else { return nil }
        let type = type ?? "url"
        if type == "reply" {
            guard let id, !id.isEmpty else { return nil }
            return VatioButton(type: type, title: title, link: nil, id: id, description: description)
        }
        guard let url else { return nil }
        return VatioButton(type: type, title: title, link: url, id: id, description: description)
    }
}

struct WireCard: Decodable {
    let title: String?
    let text: String?
    let image: String?
    let button: WireButton?

    private enum CodingKeys: String, CodingKey { case title, text, image, button }

    // Field by field, so a field of a shape this version cannot read is lost
    // instead of the message that carries the card.
    init(from decoder: Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        title = try? container?.decode(String.self, forKey: .title)
        text = try? container?.decode(String.self, forKey: .text)
        image = try? container?.decode(String.self, forKey: .image)
        button = try? container?.decode(WireButton.self, forKey: .button)
    }

    // Nil without a title. Vatio labels every card's button; one that came
    // without a label takes the card's title, which is what tapping it says.
    var card: VatioCard? {
        guard let title, !title.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let labelled = button.map { button in
            WireButton(
                type: button.type, title: button.title ?? title, url: button.url, id: button.id,
                description: button.description
            )
        }
        return VatioCard(
            title: title,
            text: text,
            image: image.flatMap(URL.init(string:)),
            button: labelled?.button
        )
    }
}

struct WireAttachment: Decodable {
    let id: Int
    let filename: String
    let content_type: String?
    let byte_size: Int?
    let kind: String?
    let url: String?

    var attachment: VatioAttachment {
        VatioAttachment(
            id: id,
            filename: filename,
            contentType: content_type ?? "application/octet-stream",
            byteSize: byte_size ?? 0,
            kind: kind.flatMap(VatioAttachment.Kind.init(rawValue:)) ?? .file,
            url: url.flatMap(URL.init(string:))
        )
    }
}

struct WireSendResult: Decodable {
    let user_message_id: Int?
    let message: WireMessage?
}

struct WireFeedback: Decodable {
    let agent_name: String
    let message_id: Int
    let question: String?
    let rating: String?
    let submitted_at: String?
    let dismissed: Bool?

    var feedback: VatioFeedback {
        VatioFeedback(
            agentName: agent_name,
            messageID: message_id,
            question: question,
            rating: rating.flatMap(VatioFeedback.Rating.init(rawValue:)),
            submittedAt: parseDate(submitted_at),
            dismissed: dismissed ?? false
        )
    }
}

struct WireFeedbackEnvelope: Decodable {
    let feedback: WireFeedback?
}

struct WireList<T: Decodable>: Decodable {
    let data: [T]?
}

struct WireChat: Decodable {
    let chat_id: Int
    let chat_token: String
    let chat_token_expires_at: String?
    let visitor_ref: String?
}

struct WireConversation: Decodable {
    let chat_id: Int
    let chat_token: String
    let chat_token_expires_at: String?
    let title: String?
    let preview: String?
    let started_at: String?
    let updated_at: String?

    var conversation: VatioConversation {
        VatioConversation(
            id: chat_id,
            title: title ?? "",
            preview: preview ?? "",
            startedAt: parseDate(started_at),
            updatedAt: parseDate(updated_at),
            chatToken: chat_token,
            expiresAt: parseDate(chat_token_expires_at)
        )
    }
}

struct WireConfig: Decodable {
    struct Agent: Decodable {
        let name: String?
        let avatar_url: String?
        let about: String?
    }
    struct Theme: Decodable { let accent: String? }
    struct UI: Decodable {
        let title: String?
        let greeting: String?
        let suggestions: [String]?
    }

    let workspace: String
    let environment: String
    let agent: Agent
    let theme: Theme?
    let ui: UI?
    let locale: String?

    var config: VatioConfig {
        VatioConfig(
            workspace: workspace,
            environment: environment,
            agentName: agent.name ?? workspace,
            avatarURL: agent.avatar_url.flatMap(URL.init(string:)),
            about: agent.about,
            accentColor: theme?.accent,
            title: ui?.title,
            greeting: ui?.greeting,
            suggestions: ui?.suggestions ?? [],
            locale: locale
        )
    }
}

func parseDate(_ string: String?) -> Date? {
    guard let string else { return nil }
    let formatter = ISO8601DateFormatter()
    if let date = formatter.date(from: string) { return date }
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: string)
}
