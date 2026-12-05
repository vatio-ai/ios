# Vatio for iOS

Talk to a [Vatio](https://vatio.ai) agent from your own iOS app. A Swift
package with no dependencies and no UI: it gives you the conversation as
observable state, and you draw it however your app looks.

- iOS 15+ (macOS 12+ also works)
- Swift Package Manager
- Foundation and Combine only

## The quickest way

Let your coding agent do all of this. Add the Vatio MCP to it, in Claude Code:

```bash
claude mcp add --transport http vatio https://vatio.ai/mcp
```

or run `npx @vatio-ai/skills` in your project for the `vatio` skill, or add
`https://vatio.ai/mcp` to any MCP client. Then ask it to build the agent and
add this package and a SwiftUI chat screen in your app's style. See
<https://vatio.ai/docs/sdk/ios>.

## Setup

**1. Get the key.** The app needs the workspace's publishable key
(`vatpub_…`): the Vatio MCP's `get_status` returns it as
`put_in_the_app.publishable_key`, and the inbox lists the workspace's keys
under **Settings → API keys**. One key works for debug and release builds and
from any app or site: there is no list of allowed origins to set. A debug
build (run from Xcode) talks to the newest version of the agent, the one your
team has, and its conversations are your team's; a release build talks to the
version everyone has. See <https://vatio.ai/docs/sdk/ios>.

**2. Add the package** `https://github.com/vatio-ai/ios` in Xcode
(File → Add Package Dependencies…) or in `Package.swift`, and import `Vatio`:

```swift
.package(url: "https://github.com/vatio-ai/ios", from: "0.9.0")
```

**3. Create a client** with the `vatpub_` token. It is meant to ship inside
the app. A secret key (`vsk_…`) must never be in an app.

```swift
import Vatio

let vatio = Vatio(workspace: "acme", token: "vatpub_...")
```

## The whole API

```swift
let chat = VatioChat(vatio)          // no network yet

chat.messages                        // [VatioMessage], oldest first
chat.isTyping                        // the agent is writing
chat.status                          // .idle .connecting .connected .reconnecting .closed
chat.lastError                       // background failures; send() throws instead
chat.feedback                        // a feedback moment on offer, or nil

try await chat.send("hola")          // starts the conversation on first call
try await chat.send(attachments: [upload])   // images, PDFs, text, audio (8 MB)
await chat.resume()                  // reopen the stored conversation, if any
chat.startOver()                     // forget it; next send starts a new one
chat.close()                         // disconnect

try await chat.rate(.good)           // answer it: .good .neutral .bad (+ comment:)
try await chat.dismissFeedback()     // or decline it
try await chat.tap(option)           // the tap on an option: a "reply" button, under a reply or on a card
try await chat.answerConfirmation(card.id, confirm: true)   // the tap on a message.confirmation card

try await vatio.config()             // agent name, avatar, accent, greeting, suggestions
try await vatio.conversations()      // this visitor's past conversations
try await chat.open(conversation)    // switch to one of them
try await chat.open(conversationID: id) // or to one by id, e.g. a push notification's chat_id
```

A `VatioMessage` has `id`, `role` (`.user`, `.assistant`), `content` (markdown,
untrusted), `createdAt` and `isPending`. The visitor's message appears in
`messages` the moment `send` is called, with `isPending == true` until the
server acknowledges it; the reply follows on its own.

## Example: a text bar that opens the conversation

A bar at the bottom of any screen. When the user asks something, the app moves
to a Conversation tab where the agent is answering.

```swift
import SwiftUI
import Vatio

@main
struct AcmeApp: App {
    @StateObject private var chat = VatioChat(Vatio(workspace: "acme", token: "vatpub_..."))
    @State private var tab = Tab.home

    enum Tab { case home, conversation }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                HomeView()
                    .safeAreaInset(edge: .bottom) {
                        AskBar { question in
                            tab = .conversation
                            Task { try? await chat.send(question) }
                        }
                    }
                    .tabItem { Label("Home", systemImage: "house") }
                    .tag(Tab.home)

                ConversationView(chat: chat)
                    .tabItem { Label("Assistant", systemImage: "bubble.left.and.bubble.right") }
                    .tag(Tab.conversation)
            }
            .task { await chat.resume() }
        }
    }
}

struct AskBar: View {
    var onSubmit: (String) -> Void
    @State private var text = ""

    var body: some View {
        HStack {
            TextField("Ask anything", text: $text)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.send)
                .onSubmit(submit)
            Button(action: submit) { Image(systemName: "arrow.up.circle.fill") }
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding()
        .background(.bar)
    }

    private func submit() {
        let question = text
        text = ""
        onSubmit(question)
    }
}

struct ConversationView: View {
    @ObservedObject var chat: VatioChat

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(chat.messages) { message in
                        Text(LocalizedStringKey(message.content))   // renders basic markdown
                            .padding(10)
                            .background(message.isFromVisitor ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .frame(maxWidth: .infinity, alignment: message.isFromVisitor ? .trailing : .leading)
                            .opacity(message.isPending ? 0.6 : 1)
                            .id(message.id)
                    }
                    if chat.isTyping {
                        ProgressView().id("typing")
                    }
                }
                .padding()
            }
            .onChange(of: chat.messages.last?.id) { id in
                withAnimation { proxy.scrollTo(id, anchor: .bottom) }
            }
        }
        .safeAreaInset(edge: .bottom) {
            AskBar { question in Task { try? await chat.send(question) } }
        }
    }
}
```

Handle the error from `send` to put the text back in the field: on failure the
pending message is removed from `messages`.

### Try it: the example app

`Example/` is a runnable version of this, with a settings tab for the workspace,
token and base URL. It also paints each new reply progressively, as the web
widget does (`TypewriterText` in `Views.swift`): the SDK delivers the reply
whole, and the effect is purely on screen, so copy it if you want it. Put the workspace's publishable key in its settings tab, then:

```bash
open Example/VatioExample.xcodeproj    # ⌘R on a simulator
```

Or launch it already configured from the command line, with a question:

```bash
xcrun simctl launch booted ai.vatio.example \
  -workspace acme -token vatpub_... -baseURL http://localhost:3000 -ask "hola"
```

`project.yml` regenerates the project with `xcodegen generate`.

For a whole app on the SDK, with the conversation list, voice notes, the
feedback card and settings, see [Vatio Chat for iOS](https://github.com/vatio-ai/vatio-chat-ios).

## Files and voice notes

`send(_:attachments:)` takes up to four `VatioUpload`s — an image (JPEG, PNG,
WebP, GIF, HEIC), a PDF, a text file, or audio (M4A, MP3, OGG, WAV, AAC, FLAC),
up to 8 MB each. With files, the text may be empty:

```swift
let photo = VatioUpload(data: jpegData, filename: "photo.jpg", contentType: "image/jpeg")
try await chat.send("Is this the right part?", attachments: [photo])

// An AVAudioRecorder recording (AAC in .m4a) -- the type comes from the extension.
try await chat.send(attachments: [try VatioUpload(fileURL: recordingURL)])
```

The pending message shows the files at once, with `url == nil`; when the
server answers it is replaced by the stored message, whose `VatioAttachment`s
each have a signed, absolute `url`. A voice note is transcribed in the
background: the message reads "Audio" at first and its `content` becomes the
transcript a few seconds later, in place. The agent waits for it. When `isMediaLabel` is true, `content` is only a stand-in
("Image", "Audio") for a file-only message: draw the attachment instead.

The server reads a file's type from its bytes and refuses one the agent cannot
read (`unsupported_file_type`). `Example/` has a composer with a photo picker
and a voice recorder (`Composer`, `VoiceRecorder`, `AttachmentView` in
`Views.swift`); recording needs `NSMicrophoneUsageDescription` in your
Info.plist.

## Visitor feedback

Vatio offers a feedback moment at most once per conversation, when a request
looks resolved and the visitor closed the topic. `chat.feedback` holds it —
pushed the moment it exists, and fetched on connect for a conversation that
was resumed. Show your own prompt while `feedback.isOpen` and answer with
`rate(_:comment:)` (a comment of up to 2,000 characters, meant for `.neutral`
and `.bad`) or `dismissFeedback()`. It goes back to nil when the visitor writes
again without answering. `Example/` has a card for it (`FeedbackCard`).

## Buttons, options and cards

What a reply puts under its text is in `message.buttons`: one link
(`type == "url"`, open its `url`) or up to ten options a tool returned
(`type == "reply"`, `isOption`, with an `id` and an optional `description`),
never both. `message.cards` lists two to ten `VatioCard`s to draw side by
side, each with a `title`, and an optional `text`, `image` and `button` (a
link or an option). `chat.tap(option)` sends an option as the visitor's
message, like `send`, and the stored message has the option's id as
`buttonID`; it throws `unknown_button` for an option the latest replies no
longer offer. `content` still names every link, option and card; draw
`textWithoutButtons` above them. `Example/` has both (`OptionChips`,
`CardRow`). See <https://vatio.ai/docs/buttons#in-your-app>.

## Confirmation cards

A tool the agent may not run on its own word (`approval: {by: contact}`, see
<https://vatio.ai/docs/approvals>) puts a card on the reply that asked
for it: `message.confirmation`, a `VatioConfirmation` with `text` (what it will
do), `status` (`.pending`, `.confirming`, `.confirmed`, `.failed`,
`.cancelled`, `.expired`), `expiresAt` and, once confirmed, the business's own
`message`. Draw `text` with Confirm and Cancel while `isOpen`, and the status
otherwise. `answerConfirmation(id, confirm:)` is the visitor's tap: it returns
the card as it now is and updates the message, and the agent's reply follows as
a new message. Only that tap confirms: the agent cannot, and a "yes" typed in
the chat does not. `Example/` has a card for it (`ConfirmationCard`).

## Signed-in users

When your app knows who the user is, have your backend sign a visitor token
and pass it, so the agent can use protected tools and the conversation lands on
the right contact:

```swift
let chat = VatioChat(vatio, visitorToken: tokenFromYourBackend)
```

Pass the same token to `vatio.conversations(visitorToken:)`. A different token
subject is a different person, with its own conversation and history, so
signing out of your app signs out of the chat too. An anonymous conversation is
kept when the user signs in. See
[Sessions and channels](https://vatio.ai/docs/authentication/sessions).

## Options

```swift
Vatio(
    workspace: "acme",
    token: "vatpub_...",
    baseURL: URL(string: "https://vatio.ai")!,   // default
    appID: nil,               // defaults to Bundle.main.bundleIdentifier
    storageSuite: nil,        // UserDefaults suite; standard when nil
    session: .shared          // URLSession
)

VatioChat(vatio, visitorToken: nil, replyStyle: .stream)   // .stream, .paced, .instant
```

`replyStyle` is fixed when a conversation starts. `.stream` sends one complete
reply as soon as it is ready; `.paced` sends two or three short messages with a
typing indicator before each, like a person texting.

## Delivery and storage

Replies arrive over a WebSocket. When it drops (the app went to the
background, the network changed), the SDK reconnects with backoff, polls in the
meantime, and fetches whatever was said while it was away. Messages are
deduplicated by id.

The current conversation and the visitor id are stored in `UserDefaults`, per
workspace and per signed-in user. Chat credentials last 12 hours; after that,
`resume()` finds nothing and the next `send` starts a new conversation.

Limits are the same as on the web: 4,000 characters per message, and per IP
and workspace, per minute, 10 conversations started, 30 messages, 60
configuration reads or conversation lists, and 30 conversations opened by id.

## Errors

Every failure is a `VatioError` with a `code`, a `message` and the HTTP
`status` when there was one:

| `code` | Meaning |
|---|---|
| `origin_not_allowed` | The request named no origin (neither an `Origin` nor a `Referer` header); the SDK sends `ios-app://` plus the bundle id on every request |
| `wrong_token_kind` | The token is not a `vatpub_` publishable token |
| `no_agent_deployed` | The workspace has no agent yet |
| `blank_content`, `content_too_long` | The message is empty or over 4,000 characters |
| `too_many_files`, `file_too_large`, `unsupported_file_type` | More than four files, one over 8 MB, or a type the agent cannot read |
| `invalid_button`, `unknown_button` | `tap` got a link instead of an option, or an option the conversation's latest replies no longer offer |
| `rate_limited` | Too many requests; back off |
| `subscription_rejected` | The chat credential expired; the next `send` starts a new conversation |
| `network_error` | The request never got an answer |

## Versions

Tags follow semver, and `Vatio.version` matches the tag. A breaking change to
the public API is a new major version, so `from: "0.1.0"` never moves you to
one by surprise.

## Issues

Bugs and questions go to [issues](https://github.com/vatio-ai/ios/issues). This repository is a read-only mirror of the SDK
as it ships inside Vatio, so a pull request cannot be merged here: open an
issue describing the change instead.
