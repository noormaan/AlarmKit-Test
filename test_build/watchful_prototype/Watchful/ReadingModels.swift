import Foundation
import AVFoundation
import SwiftUI

// MARK: - Reading Catalog Models

struct ReadingBook: Identifiable, Hashable, Codable {
    let id: String
    let title: String
    let author: String
    let chapters: [String]
}

enum ReadingPathIconKind: String, Hashable, Codable {
    case zazen
    case advaita
    case tao
    case vipassana
    case sufi
    case dzogchen
}

struct ReadingPath: Identifiable, Hashable {
    let id: String
    let name: String
    let signature: String
    let iconKind: ReadingPathIconKind
    let books: [ReadingBook]
}

struct ReadingMaster: Identifiable, Hashable {
    let id: String
    let name: String
    let initials: String
    let subtitle: String
    let books: [ReadingBook]
}

struct ReadingSelection: Hashable {
    enum Kind: Hashable {
        case path
        case master
        case curated
    }

    let kind: Kind
    let title: String
    let subtitle: String
    let books: [ReadingBook]
    let initialBookIndex: Int
}

struct KeisakuChatMessage: Identifiable, Hashable {
    enum Role: String, Codable {
        case user
        case assistant
    }

    let id: UUID
    let role: Role
    let text: String
    let tag: String?

    init(id: UUID = UUID(), role: Role, text: String, tag: String? = nil) {
        self.id = id
        self.role = role
        self.text = text
        self.tag = tag
    }
}

// MARK: - Initial Reading Catalog (Starter Library)

enum ReadingCatalog {
    static let curatedBooks: [ReadingBook] = [
        ReadingBook(
            id: "shobogenzo",
            title: "Shōbōgenzō",
            author: "Dōgen",
            chapters: ["Genjōkōan", "Bendōwa", "Maka Hannya Haramitsu", "Busshō", "Uji (Being-Time)", "Zazengi", "Sansuikyō"]
        ),
        ReadingBook(
            id: "tao-te-ching",
            title: "Tao Te Ching",
            author: "Laozi",
            chapters: ["The Eternal Way", "Empty Vessel", "Valley Spirit", "Water & Stillness", "Returning to Root", "Effortless Action", "Uncarved Block"]
        ),
        ReadingBook(
            id: "i-am-that",
            title: "I Am That",
            author: "Nisargadatta",
            chapters: ["The Sense of I Am", "Obsession with Body", "Living Present", "Real World Beyond", "What Is Born Must Die", "Meditation", "The Mind"]
        ),
        ReadingBook(
            id: "book-of-secrets",
            title: "The Book of Secrets",
            author: "Osho",
            chapters: ["Gap Between Breaths", "Turning Point", "Centering in Silence", "Watch the Witness", "Dissolving Form", "Pure Awareness", "Open Sky"]
        ),
        ReadingBook(
            id: "gateless-gate",
            title: "The Gateless Gate",
            author: "Wumen Huikai",
            chapters: ["Joshu's Dog", "Hyakujo's Fox", "Gutei's Finger", "Bodhidharma's Beard", "Kyogen Up a Tree", "Buddha Holds a Flower", "Wash Your Bowl"]
        ),
        ReadingBook(
            id: "who-am-i",
            title: "Who Am I?",
            author: "Ramana Maharshi",
            chapters: ["Nature of Mind", "Self-Inquiry", "Source of I-Thought", "Silence as Teaching", "Effortless Being", "Abiding in the Heart"]
        )
    ]

    static let paths: [ReadingPath] = [
        ReadingPath(
            id: "zazen",
            name: "Zazen",
            signature: "14 texts · Just sitting",
            iconKind: .zazen,
            books: [
                curatedBooks[0],
                ReadingBook(id: "beginners-mind", title: "Zen Mind, Beginner's Mind", author: "Shunryu Suzuki", chapters: ["Posture", "Breathing", "Control", "Mind Weeds", "The Marrow of Zen", "No Dualism", "Bowing", "Nothing Special"]),
                curatedBooks[4],
                ReadingBook(id: "fukanzazengi", title: "Fukanzazengi", author: "Dōgen", chapters: ["Why Practice?", "The Quiet Room", "Posture & Breath", "Thinking Non-Thinking", "Arising from Sitting", "The True Gate"]),
                ReadingBook(id: "bloodstream-sermon", title: "Bloodstream Sermon", author: "Bodhidharma", chapters: ["Mind Is Buddha", "Seeing One's Nature", "No Merit in Form", "Delusion & Awareness", "Stillness in Motion", "Direct Transmission"])
            ]
        ),
        ReadingPath(
            id: "advaita",
            name: "Advaita",
            signature: "11 texts · Non-duality",
            iconKind: .advaita,
            books: [
                curatedBooks[2],
                curatedBooks[5],
                ReadingBook(id: "ashtavakra-gita", title: "Ashtavakra Gita", author: "Ashtavakra", chapters: ["Witness of All", "Joy of Self-Realization", "Test of Knowledge", "Glorification of Self", "Four Ways to Dissolution", "Higher Knowledge"]),
                ReadingBook(id: "avadhuta-gita", title: "Avadhuta Gita", author: "Dattatreya", chapters: ["Song of the Free", "I Am Space-Like", "Beyond Virtue & Vice", "No Meditation Needed", "The Unborn Self", "Pure Awareness"]),
                ReadingBook(id: "vivekachudamani", title: "Vivekachudamani", author: "Adi Shankara", chapters: ["Four Qualifications", "Discrimination", "The Five Sheaths", "Witness Consciousness", "Living Liberation", "Final Silence"])
            ]
        ),
        ReadingPath(
            id: "tao",
            name: "Tao",
            signature: "9 texts · Effortless flow",
            iconKind: .tao,
            books: [
                curatedBooks[1],
                ReadingBook(id: "zhuangzi", title: "Zhuangzi", author: "Zhuang Zhou", chapters: ["Free & Easy Wandering", "Equalizing Things", "Nourishing Life", "In the Human World", "Signs of Virtue", "The Great Teacher", "Butterfly Dream"]),
                ReadingBook(id: "liezi", title: "Liezi", author: "Lie Yukou", chapters: ["Gifts of Heaven", "Yellow Emperor", "King Mu of Zhou", "Confucius", "Questions of Tang", "Effort & Destiny"]),
                ReadingBook(id: "huainanzi", title: "Huainanzi", author: "Liu An", chapters: ["Originating in the Way", "Activating the Genuine", "Celestial Patterns", "Essence & Spirit", "Art of Rulership", "Mountain Persuasions"]),
                ReadingBook(id: "wen-tzu", title: "Wen-tzu", author: "Laozi Lineage", chapters: ["The Way of Origin", "Subtle Clarity", "Nine Guards", "Talisman of Words", "Moral Virtue", "Natural Harmony"])
            ]
        ),
        ReadingPath(
            id: "vipassana",
            name: "Vipassana",
            signature: "12 texts · Clear insight",
            iconKind: .vipassana,
            books: [
                ReadingBook(id: "satipatthana", title: "Satipatthana Sutta", author: "Early Pali", chapters: ["Mindfulness of Breathing", "Four Postures", "Clear Comprehension", "Feelings as Feelings", "States of Mind", "Five Hindrances", "Seven Factors"]),
                ReadingBook(id: "dhammapada", title: "Dhammapada", author: "Early Pali", chapters: ["Twin Verses", "Heedfulness", "The Mind", "Flowers", "The Wise", "The Awakened", "Path of Stillness"]),
                ReadingBook(id: "anapanasati", title: "Anapanasati Sutta", author: "Early Pali", chapters: ["Long & Short Breath", "Whole Body Awareness", "Calming Bodily Formation", "Joy & Equanimity", "Impermanence", "Letting Go"]),
                ReadingBook(id: "visuddhimagga", title: "Visuddhimagga", author: "Buddhaghosa", chapters: ["Virtue", "Concentration", "Forty Subjects", "Purification of View", "Insight Knowledges", "Equanimity"]),
                ReadingBook(id: "mindfulness-plain", title: "Mindfulness in Plain English", author: "Bhante Gunaratana", chapters: ["What Meditation Isn't", "Attitude", "The Practice", "What to Do with Mind", "Dealing with Distractions", "Everyday Mindfulness"])
            ]
        ),
        ReadingPath(
            id: "sufi",
            name: "Sufi",
            signature: "8 texts · Heart remembrance",
            iconKind: .sufi,
            books: [
                ReadingBook(id: "masnavi", title: "Masnavi", author: "Rumi", chapters: ["Song of the Reed", "The King & Handmaiden", "The Merchant & Parrot", "Moses & the Shepherd", "The Guest House", "The Elephant in the Dark"]),
                ReadingBook(id: "conference-birds", title: "Conference of the Birds", author: "Attar", chapters: ["Gathering of Birds", "Valley of Quest", "Valley of Love", "Valley of Insight", "Valley of Detachment", "Valley of Unity", "The Simurgh"]),
                ReadingBook(id: "fihi-ma-fihi", title: "Fihi Ma Fihi", author: "Rumi", chapters: ["It Is What It Is", "The Unseen Form", "Mirror of the Heart", "Silence & Speech", "Love's Alchemy", "Returning Home"]),
                ReadingBook(id: "bezels-wisdom", title: "Bezels of Wisdom", author: "Ibn Arabi", chapters: ["Wisdom of Divinity", "The Polished Mirror", "Breath of the Merciful", "Imaginal World", "Unity of Being", "Heart of the Gnostic"]),
                ReadingBook(id: "divan-shams", title: "Divan-e Shams", author: "Rumi", chapters: ["Come, Whoever You Are", "The Tavern of Ruin", "Whirling in Silence", "Beyond Right & Wrong", "Dawn Breeze", "Ocean in a Drop"])
            ]
        ),
        ReadingPath(
            id: "dzogchen",
            name: "Dzogchen",
            signature: "7 texts · Open awareness",
            iconKind: .dzogchen,
            books: [
                ReadingBook(id: "treasury-dharmadhatu", title: "Treasury of Dharmadhatu", author: "Longchenpa", chapters: ["Spontaneous Presence", "Openness of Space", "Self-Arising Wisdom", "Beyond Effort", "Luminosity", "Natural Perfection"]),
                ReadingBook(id: "self-liberation", title: "Self-Liberation", author: "Padmasambhava", chapters: ["Naked Awareness", "Introduction to Rigpa", "Three Times", "Leaving Mind As It Is", "Mirror & Reflections", "Fruitless Path"]),
                ReadingBook(id: "three-words", title: "Three Words Striking the Core", author: "Garab Dorje", chapters: ["Direct Introduction", "Not Remaining in Doubt", "Continuing in Liberation", "Self-Liberating Thought", "Space-Like Mind", "Non-Meditation"]),
                ReadingBook(id: "flight-garuda", title: "Flight of the Garuda", author: "Shabkar", chapters: ["Song of View", "Song of Meditation", "Song of Conduct", "Cutting Through", "Sky-Gazing", "Spontaneous Song"]),
                ReadingBook(id: "natural-liberation", title: "Natural Liberation", author: "Padmasambhava", chapters: ["Six Bardos", "Clear Light", "Dream Yoga", "Illusory Body", "Resting in Stillness", "Great Completeness"])
            ]
        )
    ]

    static let masters: [ReadingMaster] = [
        ReadingMaster(
            id: "osho",
            name: "Osho",
            initials: "OS",
            subtitle: "22 discourses",
            books: [
                curatedBooks[3],
                ReadingBook(id: "mustard-seed", title: "The Mustard Seed", author: "Osho", chapters: ["The Kingdom Within", "Splitting the Wood", "Become Passers-By", "Single Eye", "Silence & Paradox", "Living Water"]),
                ReadingBook(id: "empty-boat", title: "The Empty Boat", author: "Osho", chapters: ["Colliding with Emptiness", "The Useless Tree", "Easy Is Right", "No-Mind", "Effortless Living", "The Art of Disappearing"]),
                ReadingBook(id: "tantra-supreme", title: "Tantra: Supreme Understanding", author: "Osho", chapters: ["Tilopa's Song", "Do Not Recall", "Do Not Imagine", "Do Not Think", "Do Not Examine", "Rest in Natural State"]),
                ReadingBook(id: "zen-paradox", title: "Zen: The Path of Paradox", author: "Osho", chapters: ["Sudden Awakening", "Laughing Buddha", "The Sound of One Hand", "Ordinary Mind", "Drop the Knowledge", "Here & Now"])
            ]
        ),
        ReadingMaster(
            id: "dogen",
            name: "Dōgen",
            initials: "DŌ",
            subtitle: "14 fascicles",
            books: [
                curatedBooks[0],
                ReadingBook(id: "fukanzazengi-m", title: "Fukanzazengi", author: "Dōgen", chapters: ["Why Practice?", "The Quiet Room", "Posture & Breath", "Thinking Non-Thinking", "Arising from Sitting", "The True Gate"]),
                ReadingBook(id: "tenzo-kyokun", title: "Tenzo Kyōkun", author: "Dōgen", chapters: ["Instructions for the Cook", "Washing Rice", "Joyful Mind", "Elder Mind", "Magnanimous Mind", "Everyday Way"]),
                ReadingBook(id: "eihei-koroku", title: "Eihei Kōroku", author: "Dōgen", chapters: ["Dharma Hall Discourses", "Snow in a Silver Bowl", "Autumn Wind", "Pine & Bamboo", "Sitting Upright", "Mountain Stillness"]),
                ReadingBook(id: "gakudo-yojinshu", title: "Gakudō Yōjinshū", author: "Dōgen", chapters: ["Arousing the Way-Seeking Mind", "Practicing True Dharma", "Direct Engagement", "Not Seeking Gain", "Finding a True Teacher", "One Practice"])
            ]
        ),
        ReadingMaster(
            id: "ramana",
            name: "Ramana",
            initials: "RM",
            subtitle: "9 dialogues",
            books: [
                curatedBooks[5],
                ReadingBook(id: "talks-ramana", title: "Talks with Sri Ramana", author: "Ramana Maharshi", chapters: ["The Quiet Mind", "Sleep & Waking", "Grace & Effort", "Arunachala Silence", "Breath & Thought", "Witnessing the Ego"]),
                ReadingBook(id: "upadesa-saram", title: "Upadesa Saram", author: "Ramana Maharshi", chapters: ["Action & Offering", "Breath Regulation", "Mind Subsided", "Pure Consciousness", "I-I Awareness", "Beyond Bondage"]),
                ReadingBook(id: "ulladu-narpadu", title: "Ulladu Narpadu", author: "Ramana Maharshi", chapters: ["Forty Verses on Reality", "World & Mind", "Time & Space", "The Knower", "Dissolving Doubt", "Abiding as Self"]),
                ReadingBook(id: "be-as-you-are", title: "Be As You Are", author: "Ramana Maharshi", chapters: ["Nature of the Self", "Self-Enquiry", "Surrender", "Guru & Grace", "Silence & Samadhi", "Suffering & Peace"])
            ]
        ),
        ReadingMaster(
            id: "laozi",
            name: "Laozi",
            initials: "LZ",
            subtitle: "81 verses",
            books: [
                curatedBooks[1],
                ReadingBook(id: "heshang-gong", title: "Heshang Gong Commentary", author: "Laozi Lineage", chapters: ["Embodying the Way", "Nourishing Vitality", "Guarding the One", "Soft Overcomes Hard", "Quiet Governance", "Returning to Simplicity"]),
                ReadingBook(id: "wang-bi", title: "Wang Bi Notes on Laozi", author: "Laozi Lineage", chapters: ["Non-Being as Root", "Naming the Nameless", "The Hub of the Wheel", "Emptiness & Use", "Reversal Is the Movement", "Subtle Clarity"]),
                ReadingBook(id: "guodian-tao", title: "Guodian Bamboo Tao", author: "Laozi", chapters: ["Early Bundle A", "Early Bundle B", "Early Bundle C", "Great One Gives Birth to Water", "Abandoning Artifice", "Quietude"]),
                ReadingBook(id: "mawangdui-tao", title: "Mawangdui Silk Tao", author: "Laozi", chapters: ["Book of Virtue First", "Book of the Way", "Unfathomable Source", "Gentle Strength", "Holding Fast to Quiet", "Naturalness"])
            ]
        ),
        ReadingMaster(
            id: "nisargadatta",
            name: "Nisargadatta",
            initials: "NM",
            subtitle: "11 talks",
            books: [
                curatedBooks[2],
                ReadingBook(id: "prior-consciousness", title: "Prior to Consciousness", author: "Nisargadatta", chapters: ["Before the 'I Am'", "The Birth of Beingness", "Witness of Consciousness", "No Need for Effort", "Absolute Stillness", "Dissolving the Watcher"]),
                ReadingBook(id: "seeds-consciousness", title: "Seeds of Consciousness", author: "Nisargadatta", chapters: ["Seed of Being", "Five Elements", "The Dreamer", "Spontaneous Living", "Beyond Memory", "Silent Understanding"]),
                ReadingBook(id: "ultimate-medicine", title: "The Ultimate Medicine", author: "Nisargadatta", chapters: ["Diagnosis of Ego", "Root of Suffering", "Stay with 'I Am'", "Unborn Awareness", "No-Person", "Final Peace"]),
                ReadingBook(id: "consciousness-absolute", title: "Consciousness & the Absolute", author: "Nisargadatta", chapters: ["Last Talks", "Time-Bound Beingness", "The Absolute", "No Trace Left", "Pure Space", "End of Seeking"])
            ]
        ),
        ReadingMaster(
            id: "krishnamurti",
            name: "Krishnamurti",
            initials: "JK",
            subtitle: "16 books",
            books: [
                ReadingBook(id: "freedom-known", title: "Freedom from the Known", author: "Krishnamurti", chapters: ["What Are We Seeking?", "Learning About Ourselves", "Awareness Without Choice", "Fear & Time", "Thought & Silence", "Love & Beauty", "Meditation"]),
                ReadingBook(id: "first-last-freedom", title: "The First and Last Freedom", author: "Krishnamurti", chapters: ["What Are We Looking For?", "The Individual & Society", "Self-Knowledge", "Action & Idea", "Belief", "Effort", "Stillness of Mind"]),
                ReadingBook(id: "commentaries-living", title: "Commentaries on Living", author: "Krishnamurti", chapters: ["Evening Walk", "The River & Stillness", "Grief & Attachment", "Listening Completely", "The Observer Is the Observed", "Silence of the Hills"]),
                ReadingBook(id: "think-these-things", title: "Think on These Things", author: "Krishnamurti", chapters: ["Function of Education", "Freedom & Order", "Listening", "Discontent", "Beauty & Sensitivity", "The Quiet Mind"]),
                ReadingBook(id: "ending-time", title: "The Ending of Time", author: "Krishnamurti", chapters: ["Roots of Psychological Conflict", "Cleansing the Mind", "Why Has Humanity Taken a Wrong Turn?", "Ground of Being", "Insight", "Death & Timelessness"])
            ]
        ),
        ReadingMaster(
            id: "rumi",
            name: "Rumi",
            initials: "RU",
            subtitle: "12 volumes",
            books: [
                ReadingBook(id: "masnavi-m", title: "Masnavi", author: "Rumi", chapters: ["Song of the Reed", "The King & Handmaiden", "The Merchant & Parrot", "Moses & the Shepherd", "The Guest House", "The Elephant in the Dark"]),
                ReadingBook(id: "fihi-m", title: "Fihi Ma Fihi", author: "Rumi", chapters: ["It Is What It Is", "The Unseen Form", "Mirror of the Heart", "Silence & Speech", "Love's Alchemy", "Returning Home"]),
                ReadingBook(id: "divan-m", title: "Divan-e Shams", author: "Rumi", chapters: ["Come, Whoever You Are", "The Tavern of Ruin", "Whirling in Silence", "Beyond Right & Wrong", "Dawn Breeze", "Ocean in a Drop"]),
                ReadingBook(id: "rubaiyat", title: "Rubaiyat of Rumi", author: "Rumi", chapters: ["Quatrains of Silence", "Night Sky", "The Beloved", "Empty Cup", "Garden of Presence", "Return to Ocean"]),
                ReadingBook(id: "essential-rumi", title: "The Essential Rumi", author: "Rumi", chapters: ["Tavern", "Spring Giddiness", "Bewilderment", "Silence", "The Friend", "Quietness"])
            ]
        )
    ]
}

// MARK: - Keisaku Cloudflare AI Proxy Client

final class KeisakuAIService {
    static let shared = KeisakuAIService()

    static let defaultBaseURL = "https://keisaku-ai-proxy.iamnoormaan.workers.dev"

    struct BookRecommendation: Decodable {
        let title: String
        let author: String
        let reason: String
    }

    private struct FindResponse: Decodable {
        let recommendation: BookRecommendation
    }

    private struct ReplyResponse: Decodable {
        let reply: String
    }

    private struct StudyResponse: Decodable {
        let lines: [String]
    }

    private struct ErrorResponse: Decodable {
        let error: String
    }

    enum ServiceError: LocalizedError {
        case invalidURL
        case serverError(String)
        case emptyResponse

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Invalid backend URL."
            case .serverError(let msg): return msg
            case .emptyResponse: return "Empty response from AI backend."
            }
        }
    }

    private func post<T: Decodable>(path: String, body: [String: Any]) async throws -> T {
        guard let url = URL(string: Self.defaultBaseURL + path) else {
            throw ServiceError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 35
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            if let err = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw ServiceError.serverError(err.error)
            }
            throw ServiceError.serverError("Backend error (HTTP \(http.statusCode))")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func findBook(question: String, scope: String, catalog: [ReadingBook]) async throws -> BookRecommendation {
        let catalogPayload = catalog.map { ["title": $0.title, "author": $0.author] }
        let res: FindResponse = try await post(
            path: "/v1/library/find",
            body: [
                "question": question,
                "scope": scope,
                "catalog": catalogPayload
            ]
        )
        return res.recommendation
    }

    func summarise(book: ReadingBook, messages: [KeisakuChatMessage]) async throws -> String {
        let bookPayload: [String: Any] = [
            "title": book.title,
            "author": book.author,
            "chapters": book.chapters
        ]
        let msgPayload: [[String: String]] = messages.map {
            ["role": $0.role.rawValue, "content": $0.text]
        }
        let res: ReplyResponse = try await post(
            path: "/v1/library/summarise",
            body: [
                "book": bookPayload,
                "messages": msgPayload
            ]
        )
        let trimmed = res.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ServiceError.emptyResponse }
        return trimmed
    }

    func studyScript(book: ReadingBook, chapter: String? = nil) async throws -> [String] {
        var payload: [String: Any] = [
            "book": [
                "title": book.title,
                "author": book.author,
                "chapters": book.chapters
            ]
        ]
        if let chapter, !chapter.isEmpty {
            payload["chapter"] = chapter
        }
        let res: StudyResponse = try await post(path: "/v1/library/study", body: payload)
        guard !res.lines.isEmpty else { throw ServiceError.emptyResponse }
        return res.lines
    }

    func askMaster(master: String, messages: [KeisakuChatMessage]) async throws -> String {
        let msgPayload: [[String: String]] = messages.map {
            ["role": $0.role.rawValue, "content": $0.text]
        }
        let res: ReplyResponse = try await post(
            path: "/v1/master/ask",
            body: [
                "master": master,
                "messages": msgPayload
            ]
        )
        let trimmed = res.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ServiceError.emptyResponse }
        return trimmed
    }
}

// MARK: - Study Mode Voice Narrator (AVSpeechSynthesizer + Flowing Subtitles Sync)

final class ReadingStudyNarrator: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var lines: [String] = []
    @Published var activeIndex: Int = 0
    @Published var isPlaying: Bool = false
    @Published var isMuted: Bool = false
    @Published var speedIndex: Int = 1 // 0: 0.85x, 1: 1.0x, 2: 1.15x

    static let speeds: [Float] = [0.85, 1.0, 1.15]

    var speedLabel: String {
        switch speedIndex {
        case 0: return "0.85×"
        case 2: return "1.15×"
        default: return "1.0×"
        }
    }

    private let synthesizer = AVSpeechSynthesizer()
    private var advanceTask: Task<Void, Never>?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func load(lines newLines: [String], autoPlay: Bool = true) {
        stop()
        self.lines = newLines
        self.activeIndex = 0
        if autoPlay, !newLines.isEmpty {
            isPlaying = true
            speakCurrentLine()
        }
    }

    func togglePlayPause() {
        if isPlaying {
            stop()
        } else {
            guard !lines.isEmpty else { return }
            if activeIndex >= lines.count - 1 {
                activeIndex = 0
            }
            isPlaying = true
            speakCurrentLine()
        }
    }

    func jump(to index: Int, autoPlay: Bool? = nil) {
        guard !lines.isEmpty else { return }
        activeIndex = max(0, min(lines.count - 1, index))
        if let autoPlay {
            isPlaying = autoPlay
        }
        if isPlaying {
            speakCurrentLine()
        } else {
            synthesizer.stopSpeaking(at: .immediate)
            advanceTask?.cancel()
        }
    }

    func previousLine() {
        jump(to: activeIndex - 1)
    }

    func nextLine() {
        jump(to: activeIndex + 1)
    }

    func cycleSpeed() {
        speedIndex = (speedIndex + 1) % Self.speeds.count
        if isPlaying {
            speakCurrentLine()
        }
    }

    func toggleMute() {
        isMuted.toggle()
        if isPlaying {
            speakCurrentLine()
        }
    }

    func stop() {
        isPlaying = false
        advanceTask?.cancel()
        advanceTask = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func speakCurrentLine() {
        advanceTask?.cancel()
        advanceTask = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        guard isPlaying, lines.indices.contains(activeIndex) else { return }

        let line = lines[activeIndex]
        let multiplier = Self.speeds[speedIndex]

        if isMuted {
            let seconds = max(2.4, Double(line.count) * 0.058 / Double(multiplier))
            scheduleAdvance(after: seconds)
            return
        }

        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {}

        let utterance = AVSpeechUtterance(string: line)
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * multiplier * 0.94))
        utterance.pitchMultiplier = 0.96
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        synthesizer.speak(utterance)
    }

    private func scheduleAdvance(after seconds: Double) {
        advanceTask?.cancel()
        advanceTask = Task { @MainActor [weak self] in
            let nanos = UInt64(max(0.2, seconds) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, let self, self.isPlaying else { return }
            if self.activeIndex < self.lines.count - 1 {
                self.activeIndex += 1
                self.speakCurrentLine()
            } else {
                self.stop()
            }
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isPlaying else { return }
            self.scheduleAdvance(after: 0.42)
        }
    }
}
