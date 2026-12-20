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

// MARK: - Digital Mind Knowledge Feed Models (Paths & Masters Wiki)

enum WikiFilterTag: String, CaseIterable, Identifiable {
    case all
    case history
    case teachings
    case lineage
    case places
    case books
    case impact
    case graph

    var id: String { rawValue }

    var label: String {
        "#\(rawValue)"
    }
}

struct WikiTarget: Hashable {
    enum Kind: Hashable {
        case path
        case master
    }

    let kind: Kind
    let name: String
    let subtitle: String
    let books: [ReadingBook]

    static func from(path: ReadingPath) -> WikiTarget {
        WikiTarget(kind: .path, name: path.name, subtitle: path.signature, books: path.books)
    }

    static func from(master: ReadingMaster) -> WikiTarget {
        WikiTarget(kind: .master, name: master.name, subtitle: master.subtitle, books: master.books)
    }
}

struct WikiPoint: Identifiable, Hashable {
    var id: String { title }
    let title: String
    let desc: String
}

struct WikiTimelineItem: Identifiable, Hashable {
    var id: String { "\(year)-\(text)" }
    let year: String
    let text: String
}

struct WikiGraphLink: Identifiable, Hashable {
    enum NodeKind: String, Hashable {
        case path
        case master
        case place
        case tag
        case concept
    }

    var id: String { "\(kind.rawValue)-\(label)" }
    let label: String
    let kind: NodeKind
}

struct WikiEntry: Hashable {
    let eraShort: String
    let periodBig: String
    let periodSub: String
    let locations: [String]
    let overview: String
    let tags: [String]
    let teachings: [WikiPoint]
    let history: [WikiTimelineItem]
    let linkedEntities: [String]   // Masters for a Path; Paths for a Master
    let students: [String]
    let impact: [WikiPoint]
    let graphLinks: [WikiGraphLink]
}

enum ReadingWikiCatalog {
    static func entry(for target: WikiTarget) -> WikiEntry {
        switch target.kind {
        case .path:
            return pathEntries[target.name] ?? pathEntries["Zazen"]!
        case .master:
            return masterEntries[target.name] ?? masterEntries["Osho"]!
        }
    }

    static let pathEntries: [String: WikiEntry] = [
        "Zazen": WikiEntry(
            eraShort: "6TH C. CE · CHINA → JAPAN",
            periodBig: "520 CE",
            periodSub: "Bodhidharma to Dōgen's Sōtō lineage & modern sitting",
            locations: ["Shaolin", "Mount Tiantong", "Eihei-ji", "Kyoto"],
            overview: "Zazen ('seated Zen') is the practice of wholehearted, upright sitting—not as a technique to reach a distant enlightenment, but as the direct expression of awakened presence right here.",
            tags: ["shikantaza", "posture", "breath", "non-thinking", "present"],
            teachings: [
                WikiPoint(title: "Shikantaza (Just Sitting)", desc: "Sitting without agenda, letting thoughts arise and dissolve without chasing or resisting."),
                WikiPoint(title: "Practice-Realization", desc: "Practice is not a ladder to awakening; sitting upright is itself the complete expression of the Way."),
                WikiPoint(title: "Hishiryō (Non-Thinking)", desc: "Resting cleanly in awareness prior to conceptual grasping and rejecting.")
            ],
            history: [
                WikiPointTimeline("520 CE", "Bodhidharma arrives in China, transmitting direct mind-to-mind Chan."),
                WikiPointTimeline("700s", "Huineng & Tang Dynasty masters root Chan in ordinary everyday activity."),
                WikiPointTimeline("1227", "Eihei Dōgen returns from Song China to Japan and writes Fukanzazengi."),
                WikiPointTimeline("1960s", "Shunryu Suzuki brings Sōtō Zazen to California, sparking global practice.")
            ],
            linkedEntities: ["Dōgen", "Osho", "Laozi"],
            students: ["Koun Ejō", "Keizan Jōkin", "Shunryu Suzuki", "Kōshō Uchiyama"],
            impact: [
                WikiPoint(title: "Minimalist Aesthetics", desc: "Shaped Japanese architecture, rock gardens (Karesansui), tea ceremony, and modern minimalist design."),
                WikiPoint(title: "Contemplative Science", desc: "Inspired secular mindfulness and neuroscience studies on effortless attention.")
            ],
            graphLinks: [
                WikiGraphLink(label: "Dōgen", kind: .master),
                WikiGraphLink(label: "Tao", kind: .path),
                WikiGraphLink(label: "Eihei-ji", kind: .place),
                WikiGraphLink(label: "Shikantaza", kind: .tag),
                WikiGraphLink(label: "Raking", kind: .concept)
            ]
        ),
        "Advaita": WikiEntry(
            eraShort: "8TH C. BCE · INDIA",
            periodBig: "800 BCE",
            periodSub: "Upanishads → Adi Shankara → Ramana & Nisargadatta",
            locations: ["Varanasi", "Kalady", "Arunachala", "Mumbai"],
            overview: "Advaita Vedānta ('not-two') is the direct inquiry into the nature of awareness itself—discovering that the silent witness of experience is undivided and already complete.",
            tags: ["non-duality", "self-inquiry", "witness", "silence", "i-am"],
            teachings: [
                WikiPoint(title: "Ātma-Vichāra (Self-Inquiry)", desc: "Turning attention back to the source of the 'I'-thought rather than chasing passing objects."),
                WikiPoint(title: "Neti Neti (Not This, Not That)", desc: "Gently seeing through every temporary identification until only pure awareness remains."),
                WikiPoint(title: "Sat-Chit-Ānanda", desc: "Existence, awareness, and quiet ease recognized as one indivisible reality.")
            ],
            history: [
                WikiPointTimeline("800 BCE", "Principal Upanishads articulate the unity of Ātman and Brahman."),
                WikiPointTimeline("788 CE", "Adi Shankara consolidates Advaita Vedānta across India."),
                WikiPointTimeline("1896", "Ramana Maharshi awakens spontaneously at 16 and settles at Arunachala."),
                WikiPointTimeline("1973", "Nisargadatta Maharaj's dialogues are published as 'I Am That'.")
            ],
            linkedEntities: ["Ramana", "Nisargadatta", "Krishnamurti"],
            students: ["Ganapati Muni", "Maurice Frydman", "Papaji", "Ramesh Balsekar"],
            impact: [
                WikiPoint(title: "Direct Path Modernity", desc: "Stripped away ritual complexity into crisp, direct inquiry accessible to householders."),
                WikiPoint(title: "East-West Philosophy", desc: "Deeply influenced Erwin Schrödinger, Schopenhauer, and contemporary consciousness studies.")
            ],
            graphLinks: [
                WikiGraphLink(label: "Ramana", kind: .master),
                WikiGraphLink(label: "Nisargadatta", kind: .master),
                WikiGraphLink(label: "Dzogchen", kind: .path),
                WikiGraphLink(label: "Arunachala", kind: .place),
                WikiGraphLink(label: "Silence", kind: .tag)
            ]
        ),
        "Tao": WikiEntry(
            eraShort: "6TH C. BCE · CHINA",
            periodBig: "500 BCE",
            periodSub: "Laozi & Zhuangzi — harmony with natural flow",
            locations: ["Luoyang", "Hangu Pass", "Mount Wudang", "Chu State"],
            overview: "The Tao ('The Way') points to the effortless, self-organizing rhythm of nature. Rather than forcing outcomes, the seeker aligns with simplicity, stillness, and water-like yielding.",
            tags: ["wu-wei", "water", "simplicity", "naturalness", "emptiness"],
            teachings: [
                WikiPoint(title: "Wu Wei (Effortless Action)", desc: "Acting in complete harmony with the moment—without friction, tension, or forcing."),
                WikiPoint(title: "Pu (The Uncarved Block)", desc: "Returning to original simplicity before overthinking fragments perception."),
                WikiPoint(title: "Soft Overcomes Hard", desc: "Like water shaping stone, quiet flexibility outlasts rigid resistance.")
            ],
            history: [
                WikiPointTimeline("500 BCE", "Laozi composes the 81 verses of the Tao Te Ching at Hangu Pass."),
                WikiPointTimeline("350 BCE", "Zhuangzi expands Taoist wisdom through playful parables and paradox."),
                WikiPointTimeline("500 CE", "Taoist naturalness merges with Indian Buddhism to birth Chinese Chan (Zen).")
            ],
            linkedEntities: ["Laozi", "Osho", "Dōgen"],
            students: ["Yinxi", "Zhuangzi", "Liezi", "Wang Bi"],
            impact: [
                WikiPoint(title: "Roots of Zen", desc: "Gave Chan and Zen their earthy humor, love of nature, and distrust of rigid dogma."),
                WikiPoint(title: "Arts & Medicine", desc: "Shaped Chinese landscape painting, calligraphy, Tai Chi, and ecological thinking.")
            ],
            graphLinks: [
                WikiGraphLink(label: "Laozi", kind: .master),
                WikiGraphLink(label: "Zazen", kind: .path),
                WikiGraphLink(label: "Hangu Pass", kind: .place),
                WikiGraphLink(label: "Wu Wei", kind: .tag),
                WikiGraphLink(label: "Water", kind: .concept)
            ]
        ),
        "Vipassana": WikiEntry(
            eraShort: "5TH C. BCE · INDIA → SE ASIA",
            periodBig: "500 BCE",
            periodSub: "Early Pali Satipaṭṭhāna & clear insight into change",
            locations: ["Bodh Gaya", "Sarnath", "Myanmar", "Sri Lanka"],
            overview: "Vipassanā ('clear seeing') trains direct, non-reactive observation of breath, bodily sensations, and mental states—revealing impermanence firsthand rather than through belief.",
            tags: ["insight", "breath", "impermanence", "equanimity", "mindfulness"],
            teachings: [
                WikiPoint(title: "Four Foundations", desc: "Clear awareness of body, feeling-tone, mind states, and patterns of experience."),
                WikiPoint(title: "Anicca (Impermanence)", desc: "Seeing every sensation arise and pass dissolves clinging at its root."),
                WikiPoint(title: "Equanimity", desc: "Meeting pleasant and unpleasant experience alike with steady, open clarity.")
            ],
            history: [
                WikiPointTimeline("500 BCE", "The Buddha teaches the Satipaṭṭhāna and Ānāpānasati discourses."),
                WikiPointTimeline("430 CE", "Buddhaghosa compiles the Visuddhimagga in Sri Lanka."),
                WikiPointTimeline("1900s", "Ledi Sayadaw, Mahasi Sayadaw, and S.N. Goenka open Vipassana to laypeople globally.")
            ],
            linkedEntities: ["Krishnamurti", "Osho"],
            students: ["Ānanda", "Buddhaghosa", "Mahasi Sayadaw", "S.N. Goenka"],
            impact: [
                WikiPoint(title: "Global Silent Retreats", desc: "Established the 10-day silent retreat format practiced by millions worldwide."),
                WikiPoint(title: "Modern Mindfulness", desc: "Directly birthed clinical mindfulness (MBSR) and modern awareness training.")
            ],
            graphLinks: [
                WikiGraphLink(label: "Krishnamurti", kind: .master),
                WikiGraphLink(label: "Zazen", kind: .path),
                WikiGraphLink(label: "Bodh Gaya", kind: .place),
                WikiGraphLink(label: "Breath", kind: .tag),
                WikiGraphLink(label: "Insight", kind: .concept)
            ]
        ),
        "Sufi": WikiEntry(
            eraShort: "8TH C. CE · PERSIA → ANATOLIA",
            periodBig: "800 CE",
            periodSub: "Heart remembrance, sacred poetry & whirling presence",
            locations: ["Balkh", "Konya", "Baghdad", "Shiraz"],
            overview: "Sufism is the contemplative heart of remembrance (Dhikr)—turning longing, beauty, music, and everyday love into a direct mirror of undivided presence.",
            tags: ["remembrance", "heart", "poetry", "dhikr", "whirling"],
            teachings: [
                WikiPoint(title: "Dhikr (Remembrance)", desc: "Polishing the mirror of the heart through steady, quiet remembrance."),
                WikiPoint(title: "Fana (Dissolving Ego)", desc: "Letting the small contracted self soften into boundless love and openness."),
                WikiPoint(title: "The Guest House", desc: "Welcoming every emotion as an unexpected guide rather than an enemy.")
            ],
            history: [
                WikiPointTimeline("800s", "Early mystics like Rābiʿa and Al-Junayd emphasize pure love and presence."),
                WikiPointTimeline("1244", "Rumi meets Shams of Tabriz in Konya, igniting the Masnavi and Divan."),
                WikiPointTimeline("1273", "Mevlevi Whirling Dervish lineage forms around Rumi's teachings.")
            ],
            linkedEntities: ["Rumi", "Osho"],
            students: ["Shams of Tabriz", "Sultan Walad", "Attar", "Hafez"],
            impact: [
                WikiPoint(title: "Sacred World Literature", desc: "Rumi, Attar, and Hafez remain among the most read mystical poets on earth."),
                WikiPoint(title: "Movement as Meditation", desc: "Turned music, rhythm, and whirling (Sama) into living contemplative practices.")
            ],
            graphLinks: [
                WikiGraphLink(label: "Rumi", kind: .master),
                WikiGraphLink(label: "Osho", kind: .master),
                WikiGraphLink(label: "Konya", kind: .place),
                WikiGraphLink(label: "Heart", kind: .tag),
                WikiGraphLink(label: "Dhikr", kind: .concept)
            ]
        ),
        "Dzogchen": WikiEntry(
            eraShort: "8TH C. CE · TIBET & HIMALAYAS",
            periodBig: "750 CE",
            periodSub: "Great Perfection — sky-like naked awareness (Rigpa)",
            locations: ["Oddiyana", "Samye", "Lhasa", "Himalayas"],
            overview: "Dzogchen ('Great Perfection') points directly to Rigpa—the open, luminous, effortless awareness that is already like the sky, completely untouched by passing clouds of thought.",
            tags: ["rigpa", "sky-like", "self-liberation", "luminosity", "openness"],
            teachings: [
                WikiPoint(title: "Rigpa (Naked Awareness)", desc: "Recognizing the awake, spacious clarity prior to any mental fabrication."),
                WikiPoint(title: "Self-Liberation", desc: "Thoughts dissolve naturally like writing on water the moment they are seen without grasping."),
                WikiPoint(title: "Non-Meditation", desc: "Resting effortlessly as open space rather than straining to manufacture calm.")
            ],
            history: [
                WikiPointTimeline("750 CE", "Garab Dorje and Padmasambhava transmit Dzogchen into Tibet."),
                WikiPointTimeline("1308", "Longchenpa writes the Seven Treasuries, the crowning synthesis of Dzogchen."),
                WikiPointTimeline("1900s", "Tulku Urgyen and Namkhai Norbu share direct pointing-out instructions globally.")
            ],
            linkedEntities: ["Ramana", "Krishnamurti", "Dōgen"],
            students: ["Garab Dorje", "Longchenpa", "Jigme Lingpa", "Shabkar"],
            impact: [
                WikiPoint(title: "Direct Pointing-Out", desc: "Influenced modern non-dual meditation and 'glimpse' awareness practices."),
                WikiPoint(title: "Sky-Mind Metaphor", desc: "Gave contemplative psychology its clearest imagery for thoughts vs. awareness.")
            ],
            graphLinks: [
                WikiGraphLink(label: "Advaita", kind: .path),
                WikiGraphLink(label: "Ramana", kind: .master),
                WikiGraphLink(label: "Samye", kind: .place),
                WikiGraphLink(label: "Rigpa", kind: .tag),
                WikiGraphLink(label: "Open Sky", kind: .concept)
            ]
        )
    ]

    static let masterEntries: [String: WikiEntry] = [
        "Osho": WikiEntry(
            eraShort: "1931–1990 · INDIA",
            periodBig: "1931–90",
            periodSub: "Contemporary mystic who synthesized Zen, Tantra, Tao & Sufism",
            locations: ["Kuchwada", "Jabalpur", "Mumbai", "Pune"],
            overview: "Osho spoke spontaneously for over three decades on nearly every major contemplative tradition—translating ancient Zen, Tantra, Tao, and Sufi sutras into playful, modern, direct meditation practices.",
            tags: ["witnessing", "active-meditation", "paradox", "tantra", "zen"],
            teachings: [
                WikiPoint(title: "Watch the Witness", desc: "Observing breath, body, and thought without judgment until the watcher itself shines clearly."),
                WikiPoint(title: "112 Doorways", desc: "Every ordinary moment—breath, sound, silence, gap—can open directly into awareness."),
                WikiPoint(title: "Zorba the Buddha", desc: "Bridging earthly aliveness and silent inner stillness without rejecting life.")
            ],
            history: [
                WikiPointTimeline("1931", "Born in Kuchwada, Madhya Pradesh, India."),
                WikiPointTimeline("1953", "Awakening experience in Jabalpur; begins teaching philosophy and leading meditation camps."),
                WikiPointTimeline("1972", "Delivers 80 discourses on Vigyan Bhairav Tantra ('The Book of Secrets')."),
                WikiPointTimeline("1974", "Establishes the Pune meditation commune, drawing seekers worldwide.")
            ],
            linkedEntities: ["Zazen", "Tao", "Sufi", "Vipassana"],
            students: ["Global Meditation Camps", "Pune Commune", "Contemporary Seekers"],
            impact: [
                WikiPoint(title: "Bridge Across Traditions", desc: "Introduced millions of modern readers to Laozi, Dōgen, Rumi, and Vigyan Bhairav Tantra."),
                WikiPoint(title: "Active Meditation", desc: "Pioneered movement-into-stillness practices designed for the restless modern mind.")
            ],
            graphLinks: [
                WikiGraphLink(label: "Zazen", kind: .path),
                WikiGraphLink(label: "Tao", kind: .path),
                WikiGraphLink(label: "Rumi", kind: .master),
                WikiGraphLink(label: "Pune", kind: .place),
                WikiGraphLink(label: "Witnessing", kind: .tag)
            ]
        ),
        "Dōgen": WikiEntry(
            eraShort: "1200–1253 · JAPAN",
            periodBig: "1200–53",
            periodSub: "Founder of Japanese Sōtō Zen & author of the Shōbōgenzō",
            locations: ["Kyoto", "Mount Hiei", "Tiantong (China)", "Eihei-ji"],
            overview: "Eihei Dōgen Zenji is one of the most profound philosopher-monks in history. Founding the Sōtō school in Japan, he taught that Zazen is not a ladder to a future awakening, but the direct embodiment of reality right now.",
            tags: ["shikantaza", "uji", "genjokoan", "soto-zen", "everyday-way"],
            teachings: [
                WikiPoint(title: "Shinjin Datsuraku", desc: "Dropping off body and mind—releasing all grasping into effortless presence."),
                WikiPoint(title: "Genjōkōan", desc: "To study the Way is to study the self; to study the self is to forget the self."),
                WikiPoint(title: "Tenzo (Everyday Practice)", desc: "Washing rice and cooking are no less sacred than seated meditation.")
            ],
            history: [
                WikiPointTimeline("1200", "Born in Kyoto; orphaned young, sparking a deep question about impermanence."),
                WikiPointTimeline("1223", "Travels by sea to Song Dynasty China and studies under Master Tiantong Rujing."),
                WikiPointTimeline("1227", "Returns to Japan and writes Fukanzazengi, the universal guide to Zazen."),
                WikiPointTimeline("1244", "Establishes Eihei-ji monastery in the snowy mountains of Echizen.")
            ],
            linkedEntities: ["Zazen", "Tao"],
            students: ["Koun Ejō", "Tettsū Gikai", "Keizan Jōkin", "Shunryu Suzuki"],
            impact: [
                WikiPoint(title: "Japanese Zen & Philosophy", desc: "Shōbōgenzō is revered as a landmark of both Buddhist thought and world philosophy."),
                WikiPoint(title: "Living Lineage", desc: "His Sōtō practice remains the foundation of modern Zazen temples worldwide.")
            ],
            graphLinks: [
                WikiGraphLink(label: "Zazen", kind: .path),
                WikiGraphLink(label: "Laozi", kind: .master),
                WikiGraphLink(label: "Eihei-ji", kind: .place),
                WikiGraphLink(label: "Shikantaza", kind: .tag),
                WikiGraphLink(label: "Uji", kind: .concept)
            ]
        ),
        "Ramana": WikiEntry(
            eraShort: "1879–1950 · INDIA",
            periodBig: "1879–50",
            periodSub: "Sage of Arunachala — radiant stillness & Self-Inquiry",
            locations: ["Tiruchuli", "Madurai", "Arunachala", "Tiruvannamalai"],
            overview: "Sri Ramana Maharshi awakened spontaneously at age 16 through a sudden encounter with the fear of death, spending the next 54 years in luminous simplicity at the foot of Mount Arunachala teaching primarily through silence and the question 'Who am I?'",
            tags: ["atma-vichara", "silence", "arunachala", "advaita", "heart"],
            teachings: [
                WikiPoint(title: "Who Am I?", desc: "Turning attention away from passing objects directly back onto the felt sense of 'I'."),
                WikiPoint(title: "Silence as Highest Teaching", desc: "Words only point; quiet presence directly quiets the restless mind."),
                WikiPoint(title: "Abiding in the Heart", desc: "Resting effortlessly in the natural state before the mind splits into subject and object.")
            ],
            history: [
                WikiPointTimeline("1879", "Born Venkataraman Iyer in Tiruchuli, Tamil Nadu."),
                WikiPointTimeline("1896", "Spontaneous awakening in Madurai; leaves home for Mount Arunachala."),
                WikiPointTimeline("1902", "Answers Sivaprakasam Pillai's questions on a slate—forming 'Who Am I?'."),
                WikiPointTimeline("1922", "Sri Ramanasramam grows around him, welcoming seekers of every background.")
            ],
            linkedEntities: ["Advaita", "Dzogchen"],
            students: ["Ganapati Muni", "Annammal", "Papaji (H.W.L. Poonja)", "Paul Brunton"],
            impact: [
                WikiPoint(title: "Modern Self-Inquiry", desc: "Became the clearest 20th-century touchstone for direct, dogma-free Advaita inquiry."),
                WikiPoint(title: "East-West Bridge", desc: "Inspired Carl Jung, Somerset Maugham, and generations of contemplative seekers.")
            ],
            graphLinks: [
                WikiGraphLink(label: "Advaita", kind: .path),
                WikiGraphLink(label: "Nisargadatta", kind: .master),
                WikiGraphLink(label: "Arunachala", kind: .place),
                WikiGraphLink(label: "Silence", kind: .tag),
                WikiGraphLink(label: "Who Am I?", kind: .concept)
            ]
        ),
        "Laozi": WikiEntry(
            eraShort: "6TH C. BCE · CHINA",
            periodBig: "500 BCE",
            periodSub: "Keeper of the Royal Archives & legendary author of the Tao Te Ching",
            locations: ["Chu State", "Luoyang", "Hangu Pass"],
            overview: "Laozi ('Old Master') is the foundational sage of Taoism. Tradition holds that while departing westward through Hangu Pass on a water buffalo, he left behind 81 brief poetic verses—the Tao Te Ching—on simplicity, water, and effortless harmony.",
            tags: ["wu-wei", "tao", "simplicity", "water", "paradox"],
            teachings: [
                WikiPoint(title: "The Way That Can Be Named", desc: "Ultimate reality is always larger than concepts; humility opens direct perception."),
                WikiPoint(title: "Softness Overcomes Hardness", desc: "Water yields to everything yet carves stone—true strength has no tension."),
                WikiPoint(title: "Emptiness Gives Use", desc: "It is the empty space inside a bowl or room that makes it useful.")
            ],
            history: [
                WikiPointTimeline("6th C. BCE", "Serves as archivist at the Zhou Dynasty court in Luoyang."),
                WikiPointTimeline("500 BCE", "Composes the Tao Te Ching at Hangu Pass at the request of gatekeeper Yinxi."),
                WikiPointTimeline("300 BCE", "Guodian bamboo slips preserve the oldest surviving fragments of his verses.")
            ],
            linkedEntities: ["Tao", "Zazen"],
            students: ["Yinxi", "Zhuangzi", "Liezi", "Wang Bi"],
            impact: [
                WikiPoint(title: "Most Translated Classic", desc: "Tao Te Ching is one of the most translated and studied works in human history."),
                WikiPoint(title: "Seeds of Zen", desc: "His naturalness and paradox directly shaped Chinese Chan and Japanese Zen.")
            ],
            graphLinks: [
                WikiGraphLink(label: "Tao", kind: .path),
                WikiGraphLink(label: "Zazen", kind: .path),
                WikiGraphLink(label: "Dōgen", kind: .master),
                WikiGraphLink(label: "Hangu Pass", kind: .place),
                WikiGraphLink(label: "Wu Wei", kind: .tag)
            ]
        ),
        "Nisargadatta": WikiEntry(
            eraShort: "1897–1981 · INDIA",
            periodBig: "1897–81",
            periodSub: "Householder sage of Mumbai — radical directness of 'I Am'",
            locations: ["Mumbai", "Kandalgaon", "Khetwadi"],
            overview: "Sri Nisargadatta Maharaj lived as an ordinary shopkeeper in Mumbai's Khetwadi lane, receiving seekers in a small upstairs loft. His uncompromising, laser-clear dialogues in 'I Am That' cut straight through spiritual pretension to immediate awareness.",
            tags: ["i-am", "direct-path", "advaita", "navnath", "awareness"],
            teachings: [
                WikiPoint(title: "Stay With 'I Am'", desc: "Hold steadily to the bare sense of existing without adding any identity to it."),
                WikiPoint(title: "Prior to Consciousness", desc: "You are not the body or mind passing through time, but the silent witness of both."),
                WikiPoint(title: "Earnestness Over Ritual", desc: "Sincere, sustained attention in daily life dissolves illusion faster than retreat.")
            ],
            history: [
                WikiPointTimeline("1897", "Born Maruti Shivrampant Kambli in Bombay (Mumbai)."),
                WikiPointTimeline("1933", "Meets his guru Siddharameshwar Maharaj and realizes the Self within three years."),
                WikiPointTimeline("1973", "Maurice Frydman publishes 'I Am That', sharing his loft talks with the world.")
            ],
            linkedEntities: ["Advaita"],
            students: ["Maurice Frydman", "Ramesh Balsekar", "Jean Dunn", "Navnath Sampradaya"],
            impact: [
                WikiPoint(title: "Householder Awakening", desc: "Proved that radical clarity requires no monastery—only honest attention in daily life."),
                WikiPoint(title: "Global Non-Dual Classic", desc: "'I Am That' remains one of the most influential modern texts on awareness.")
            ],
            graphLinks: [
                WikiGraphLink(label: "Advaita", kind: .path),
                WikiGraphLink(label: "Ramana", kind: .master),
                WikiGraphLink(label: "Mumbai", kind: .place),
                WikiGraphLink(label: "I Am", kind: .tag),
                WikiGraphLink(label: "Direct Path", kind: .concept)
            ]
        ),
        "Krishnamurti": WikiEntry(
            eraShort: "1895–1986 · INDIA / GLOBAL",
            periodBig: "1895–86",
            periodSub: "Independent philosopher — 'Truth is a pathless land'",
            locations: ["Madanapalle", "Rishi Valley", "Ojai", "Brockwood Park"],
            overview: "Jiddu Krishnamurti famously dissolved the organization built around him in 1929, declaring that truth cannot be reached through any guru, dogma, or method—only through choiceless, mirror-clear observation of one's own mind.",
            tags: ["choiceless-awareness", "pathless", "observation", "freedom", "inquiry"],
            teachings: [
                WikiPoint(title: "The Observer Is the Observed", desc: "Inner conflict ends when the division between the thinker and the thought dissolves."),
                WikiPoint(title: "Choiceless Awareness", desc: "Listening and seeing completely without preference, comparison, or memory interfering."),
                WikiPoint(title: "Ending of Psychological Time", desc: "Freedom is not a future goal—it is immediate clarity in this instant.")
            ],
            history: [
                WikiPointTimeline("1895", "Born in Madanapalle, South India."),
                WikiPointTimeline("1929", "Dissolves the Order of the Star with his landmark 'Truth is a pathless land' speech."),
                WikiPointTimeline("1969", "Publishes 'Freedom from the Known' and founds schools in India, England, and California.")
            ],
            linkedEntities: ["Advaita", "Vipassana", "Dzogchen"],
            students: ["David Bohm (dialogues)", "Rishi Valley", "Brockwood Park", "Ojai Foundation"],
            impact: [
                WikiPoint(title: "Science & Consciousness Dialogues", desc: "His recorded dialogues with physicist David Bohm bridged quantum physics and inner inquiry."),
                WikiPoint(title: "Holistic Education", desc: "Founded schools centered on observation, stillness, and unconditioned curiosity.")
            ],
            graphLinks: [
                WikiGraphLink(label: "Advaita", kind: .path),
                WikiGraphLink(label: "Vipassana", kind: .path),
                WikiGraphLink(label: "Ramana", kind: .master),
                WikiGraphLink(label: "Ojai", kind: .place),
                WikiGraphLink(label: "Awareness", kind: .tag)
            ]
        ),
        "Rumi": WikiEntry(
            eraShort: "1207–1273 · PERSIA / ANATOLIA",
            periodBig: "1207–73",
            periodSub: "Sufi mystic, poet of Konya, and voice of the heart's longing",
            locations: ["Balkh", "Nishapur", "Damascus", "Konya"],
            overview: "Jalāl al-Dīn Muḥammad Rūmī was a revered scholar transformed by his meeting with the wandering dervish Shams of Tabriz into one of humanity's greatest mystical poets—turning silence, longing, and everyday wonder into ecstatic verse.",
            tags: ["love", "poetry", "dhikr", "whirling", "konya"],
            teachings: [
                WikiPoint(title: "The Reed Flute's Song", desc: "Longing is not a flaw—it is the heart remembering its undivided origin."),
                WikiPoint(title: "The Guest House", desc: "Every joy, sorrow, and unexpected emotion arrives as a guide to be welcomed."),
                WikiPoint(title: "Beyond Right and Wrong", desc: "Out beyond ideas of wrongdoing and rightdoing, there is a field—I'll meet you there.")
            ],
            history: [
                WikiPointTimeline("1207", "Born in Balkh (Greater Khorasan); migrates westward with his family to Anatolia."),
                WikiPointTimeline("1244", "Meets Shams of Tabriz in Konya—sparking decades of spontaneous mystical poetry."),
                WikiPointTimeline("1258", "Begins dictating the six-volume Masnavi, called 'the ocean of wisdom'.")
            ],
            linkedEntities: ["Sufi"],
            students: ["Sultan Walad", "Husam al-Din Chalabi", "Mevlevi Whirling Dervishes"],
            impact: [
                WikiPoint(title: "Timeless World Literature", desc: "Bridged cultures and centuries as one of the most cherished poets across East and West."),
                WikiPoint(title: "Mevlevi Tradition", desc: "Inspired the sacred Sama whirling meditation still practiced in Konya and worldwide.")
            ],
            graphLinks: [
                WikiGraphLink(label: "Sufi", kind: .path),
                WikiGraphLink(label: "Osho", kind: .master),
                WikiGraphLink(label: "Konya", kind: .place),
                WikiGraphLink(label: "Poetry", kind: .tag),
                WikiGraphLink(label: "Dhikr", kind: .concept)
            ]
        )
    ]

    private static func WikiPointTimeline(_ year: String, _ text: String) -> WikiTimelineItem {
        WikiTimelineItem(year: year, text: text)
    }
}
