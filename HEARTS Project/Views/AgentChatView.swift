import SwiftUI
import Pow
import Shimmer

// One message in the chat (from the patient, the agent, an error, or a safety warning)
struct ChatMessage: Identifiable {
    enum Role { case user, agent, error, redFlag }

    let id = UUID()
    let role: Role
    let text: String
    var sources: [AgentSource] = []
    var twinLevel: String? = nil   // the twin's risk level when this answer was written
}

// "Ask HEARTS" - the chatbot.
// Every question goes to our RAG agent with the patient's exposome right now and their
// digital twin, so answers are about THEIR day. Warning signs skip the AI (see RedFlag below).
struct AgentChatView: View {
    let environment: [String: Double]
    var patient: PatientProfile = .demo
    @Binding var pendingQuestion: String?   // set by the Today tab ("What should I do today?")
    var showsClose = true

    @AppStorage("twinPatientId") private var patientId = "demo-a"
    @AppStorage("voiceMode") private var voiceMode = false

    @Environment(\.dismiss) private var dismiss
    @State private var messages: [ChatMessage] = []
    @State private var draft = ""
    @State private var isSending = false
    @State private var answers = 0
    @FocusState private var typing: Bool

    private let client = HeartsAgentClient()

    init(environment: [String: Double], patient: PatientProfile = .demo,
         pendingQuestion: Binding<String?> = .constant(nil), showsClose: Bool = true) {
        self.environment = environment
        self.patient = patient
        self._pendingQuestion = pendingQuestion
        self.showsClose = showsClose
    }

    // Big buttons shown before the patient asks anything
    private let suggestions = [
        ("figure.walk", "Is it safe to go for a walk today?"),
        ("aqi.medium", "What should I do about the air today?"),
        ("thermometer.sun", "How do I handle the heat or cold?"),
        ("heart.text.square", "What signs should I watch for?")
    ]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if messages.isEmpty { welcome }
                    ForEach(messages) { message in
                        MessageBubble(message: message)
                            .id(message.id)
                            .transition(.movingParts.boing(edge: .bottom).combined(with: .opacity))
                    }
                    if isSending { thinking.id("thinking") }
                }
                .padding(16)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.count) { _, _ in
                if let lastID = messages.last?.id {
                    withAnimation { proxy.scrollTo(lastID, anchor: .bottom) }
                }
            }
            .onChange(of: isSending) { _, sending in
                if sending { withAnimation { proxy.scrollTo("thinking", anchor: .bottom) } }
            }
        }
        .safeAreaInset(edge: .top) { topBar }
        .safeAreaInset(edge: .bottom) { inputBar }
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.white)
        .onDisappear { VoiceReader.shared.stop() }
        .task(id: pendingQuestion) {
            if let question = pendingQuestion {
                pendingQuestion = nil
                send(question)
            }
        }
    }

    // Our own top bar: close, HEARTS, voice on/off, new chat
    private var topBar: some View {
        HStack(spacing: 12) {
            if showsClose {
                circleButton("xmark") { dismiss() }
                    .accessibilityLabel("Close")
            }
            HeartsAvatar(size: 42)
                .changeEffect(.spray(origin: .center) {
                    Image(systemName: "heart.fill").foregroundStyle(heartsRed)
                }, value: answers)
            VStack(alignment: .leading, spacing: 0) {
                Text("HEARTS")
                    .font(.hearts(.title3, .black))
                Text(conditionsLine)
                    .font(.hearts(.subheadline))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            circleButton(voiceMode ? "speaker.wave.2.fill" : "speaker.slash.fill", tint: voiceMode ? heartsRed : nil) {
                voiceMode.toggle()
                if !voiceMode { VoiceReader.shared.stop() }
            }
            .accessibilityLabel(voiceMode ? "Voice on" : "Voice off")
            if !messages.isEmpty {
                circleButton("square.and.pencil") {
                    withAnimation { messages.removeAll() }
                }
                .accessibilityLabel("New chat")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.92))
    }

    private func circleButton(_ icon: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 50, height: 50)
                .background(tint ?? Color(white: 0.18), in: Circle())
        }
        .buttonStyle(PressableStyle())
    }

    // MARK: - Pieces

    private var conditionsLine: String {
        var parts: [String] = []
        if let aqi = environment["aqi"] { parts.append("Air: " + airWords(aqi)) }
        if let feels = environment["heatIndexF"] ?? environment["temperatureF"] {
            parts.append("Feels \(Int(feels.rounded()))°F")
        }
        return parts.isEmpty ? "Your heart helper" : parts.joined(separator: " · ")
    }

    private var welcome: some View {
        VStack(spacing: 18) {
            HeartsAvatar(size: 96)
                .padding(.top, 20)
            Text("Hi, I'm HEARTS")
                .font(.hearts(.largeTitle, .heavy))
                            Text("Ask me anything about today's air, weather, or your heart. I use your exposome and your last week to answer.")
                .font(.hearts(.title3))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 12) {
                ForEach(suggestions, id: \.1) { icon, question in
                    Button {
                        send(question)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: icon)
                                .font(.hearts(.title2))
                                .foregroundStyle(heartsRed)
                                .frame(width: 34)
                            Text(question)
                                .font(.hearts(.title3, .medium))
                                .multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.hearts(.title2))
                                .foregroundStyle(heartsRed)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(cardColor, in: RoundedRectangle(cornerRadius: 20))
                    }
                    .buttonStyle(PressableStyle())
                }
            }

            Text("HEARTS gives general tips from heart failure guidelines. It is not your doctor. For chest pain or severe trouble breathing, call 911.")
                .font(.hearts(.callout))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var thinking: some View {
        HStack(spacing: 12) {
            HeartsAvatar(size: 40)
            Text("HEARTS is thinking...")
                .font(.hearts(.title3, .medium))
                .shimmering()
        }
        .padding(14)
        .background(cardColor, in: RoundedRectangle(cornerRadius: 22))
    }

    private var inputBar: some View {
        HStack(spacing: 12) {
            TextField("Type your question...", text: $draft, axis: .vertical)
                .font(.hearts(.title3))
                .lineLimit(1...5)
                .focused($typing)
                .submitLabel(.send)
                .onSubmit { send(draft) }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(cardColor, in: RoundedRectangle(cornerRadius: 26))

            Button {
                send(draft)
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background((canSend ? heartsRed : Color.gray).gradient, in: Circle())
            }
            .disabled(!canSend)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    private var canSend: Bool {
        !isSending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Sending

    // Adds the question to the chat, asks the agent, then adds the answer
    private func send(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isSending else { return }
        draft = ""
        withAnimation { messages.append(ChatMessage(role: .user, text: question)) }

        // Safety guardrail: warning signs go straight to the care team / 911, not to the AI
        if let warning = RedFlag.check(question) {
            withAnimation { messages.append(ChatMessage(role: .redFlag, text: warning)) }
            if voiceMode { VoiceReader.shared.speak(warning) }
            return
        }

        isSending = true
        Task {
            do {
                let reply = try await client.ask(question: question,
                                                 patient: patient,
                                                 environment: environment,
                                                 patientId: patientId)
                withAnimation {
                    messages.append(ChatMessage(role: .agent, text: reply.answer,
                                                sources: reply.sources, twinLevel: reply.twin?.level))
                }
                answers += 1
                if voiceMode { VoiceReader.shared.speak(reply.answer) }
            } catch {
                withAnimation {
                    messages.append(ChatMessage(role: .error,
                                                text: "Couldn't reach HEARTS. Check your internet and try again."))
                }
            }
            isSending = false
        }
    }
}

// The HEARTS "face": our logo in a dark circle
struct HeartsAvatar: View {
    var size: CGFloat = 44

    var body: some View {
        // The official HEARTS logo mark (heart + leaf)
        HeartsMark()
            .padding(size * 0.2)
            .frame(width: size, height: size)
            .background(cardColor, in: Circle())
    }
}

// How each message looks. Agent answers list the guidelines they used (tap to open the source).
private struct MessageBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            if message.role == .user {
                Spacer(minLength: 50)
            } else {
                HeartsAvatar(size: 40)
            }

            VStack(alignment: .leading, spacing: 10) {
                if message.role == .redFlag {
                    Label("This could be serious", systemImage: "exclamationmark.triangle.fill")
                        .font(.hearts(.title3, .heavy))
                }

                // Shows the answer used the patient's twin
                if let level = message.twinLevel {
                    Label("Knows your week: \(level) risk", systemImage: "person.crop.circle.badge.checkmark")
                        .font(.hearts(.footnote, .semibold))
                        .foregroundStyle(riskColor(level))
                }

                Text(formatted(message.text))
                    .font(.hearts(.title3))
                    .fixedSize(horizontal: false, vertical: true)

                if message.role == .agent || message.role == .redFlag {
                    Button {
                        VoiceReader.shared.speak(message.text)
                    } label: {
                        Label("Read out loud", systemImage: "speaker.wave.2.fill")
                            .font(.hearts(.subheadline, .bold))
                            .foregroundStyle(message.role == .redFlag ? Color.white : heartsRed)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background((message.role == .redFlag ? Color.white : heartsRed).opacity(0.18), in: Capsule())
                    }
                    .buttonStyle(PressableStyle())
                }

                if message.role == .agent && !message.sources.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Based on:")
                            .font(.hearts(.footnote, .bold))
                            .foregroundStyle(.secondary)
                        ForEach(message.sources) { source in
                            if let link = source.link, let url = URL(string: link) {
                                Link(destination: url) {
                                    Label(source.title + " (" + source.source + ")", systemImage: "link")
                                        .font(.hearts(.footnote))
                                }
                            } else {
                                Text("• " + source.title + " (" + source.source + ")")
                                    .font(.hearts(.footnote))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .foregroundStyle(message.role == .user || message.role == .redFlag ? Color.white : Color.primary)
            .padding(16)
            .background(bubbleBackground, in: RoundedRectangle(cornerRadius: 22))

            if message.role != .user { Spacer(minLength: 30) }
        }
    }

    private var bubbleBackground: AnyShapeStyle {
        switch message.role {
        case .user: return AnyShapeStyle(LinearGradient(colors: [Color(red: 1, green: 0.45, blue: 0.5), heartsRed], startPoint: .topLeading, endPoint: .bottomTrailing))
        case .redFlag: return AnyShapeStyle(LinearGradient(colors: [.red, Color(red: 0.7, green: 0, blue: 0.1)], startPoint: .top, endPoint: .bottom))
        case .error: return AnyShapeStyle(Color.red.opacity(0.15))
        case .agent: return AnyShapeStyle(cardColor)
        }
    }

    // Turns **bold** from Gemini into real bold text
    private func formatted(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

// Hard safety guardrail from our research plan (Aim 1, Step 6):
// if a patient mentions a heart failure warning sign, HEARTS does NOT give AI advice.
// It tells them to call 911 or their care team right away.
enum RedFlag {
    static func check(_ text: String) -> String? {
        let t = text.lowercased()
        let emergency = ["chest pain", "chest hurts", "chest pressure", "faint", "passed out", "pass out",
                         "can't breathe", "cant breathe", "cannot breathe", "can not breathe", "struggling to breathe",
                         "severe shortness of breath", "severely short of breath", "very short of breath",
                         // chest tightness, squeezing and heart attack wording
                         "chest feels tight", "chest is tight", "chest tightness", "tightness in my chest", "tight chest",
                         "squeezing my chest", "chest is squeezing", "pressure in my chest", "pressure on my chest",
                         "sitting on my chest", "crushing", "having a heart attack", "is this a heart attack",
                         "think it's a heart attack", "think its a heart attack", "heart attack right now",
                         "pain in my left arm", "left arm hurts", "left arm pain", "down my left arm", "cold sweat",
                         "heart is going to stop", "heart stopped", "heart stopping",
                         // can't get air in
                         "gasping", "gasp for air", "suffocat", "can't catch my breath", "cant catch my breath",
                         "cannot catch my breath", "can't talk", "can't speak", "full sentence",
                         // collapse, unresponsive, blue lips, pink foam
                         "collapsed", "blacked out", "black out", "unconscious", "unresponsive", "isn't responding",
                         "not responding", "can't wake", "cannot wake", "won't wake", "blue lips", "lips are blue",
                         "lips turning blue", "turning blue", "pink foam", "pink frothy"]
        let callCareTeam = ["short of breath", "shortness of breath", "trouble breathing", "hard to breathe",
                            "swollen", "swelling", "gained weight", "weight gain", "gained 2", "gained 3", "gained 5",
                            "dizzy", "light headed", "lightheaded", "racing heart", "heart is racing", "pounding heart"]

        if emergency.contains(where: { t.contains($0) }) {
            return "Please call 911 now or have someone take you to the emergency room. Chest pain, fainting, or severe shortness of breath needs help right away. HEARTS can't help with this."
        }
        if callCareTeam.contains(where: { t.contains($0) }) {
            return "Please call your heart care team today. Shortness of breath, swelling, sudden weight gain (2 to 3 pounds in a day or 5 in a week), or dizziness can mean your heart failure is getting worse. If it gets bad or you have chest pain, call 911."
        }
        return nil
    }
}

#Preview {
    AgentChatView(environment: ["aqi": 120, "temperatureF": 88])
}
