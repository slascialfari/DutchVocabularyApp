import SwiftData
import SwiftUI

/// N2: tie a word to another, my way. Pick a word (suggested, or found by search: any of my words,
/// a word from the frequency list, or anything looked up and added), pick what connects them, and
/// optionally add why: my own words turned into a Dutch phrase, or one of three AI suggestions.
struct LinkItSheet: View {
    let item: LearningItem
    /// Words it's already linked to (not suggested again).
    let linked: Set<String>
    /// Words one or two links away in the network, nearest first: suggested before the rest.
    var nearby: [String] = []
    let onSaved: (String) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var items: [LearningItem]
    @State private var suggestions: [LearningItem]?
    @State private var shown = 8
    @State private var partner: LearningItem?
    @State private var kind: LinkKind?
    /// AI suggestions, only once asked for.
    @State private var reasons: [String]?
    @State private var drafting = false
    @State private var failed = false
    /// "In my own words" (English is fine) and the Dutch phrase made from it.
    @State private var ownText = ""
    @State private var phrase: String?
    @State private var makingPhrase = false
    @State private var phraseFailed = false
    /// The reason that will be saved with the link; nil saves it without one.
    @State private var chosenReason: String?
    @FocusState private var ownTextFocused: Bool
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    /// A searched word that isn't in my words yet, while it's looked up and added.
    @State private var lookup: Lookup?

    struct Lookup: Equatable {
        var token: String
        var result: WordLookup.Result?
        var error: String?
    }

    private var typed: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    (Text("Tie ") + Text(item.dutch).bold() + Text(" (\(item.english)) to another word."))
                        .font(.headline)
                    if let partner {
                        chosen(partner)
                        if let kind {
                            chosenKind(kind)
                            reasonStep(partner, kind)
                        } else {
                            kindStep
                        }
                    } else {
                        partnerStep
                    }
                }
                .padding(20)
            }
            .background(NetworkCanvas.space)
            .navigationTitle("Link it")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(NetworkCanvas.space, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .environment(\.colorScheme, .dark)
        .task {
            // Not the tiny everyday words ("het", "de", "ik"): they connect to everything.
            let known = items.filter { $0.mapState().isGreen && $0.frequencyRank > 60 && WordNetwork.bare($0.dutch).count > 2 }
            let byKey = Dictionary(known.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            let close = nearby.filter { !linked.contains($0) && $0 != item.key }.compactMap { byKey[$0] }
            let similar = await NetworkLinker.shared.suggestions(for: item, known: known, excluding: linked)
            var seen = Set<String>()
            suggestions = (close + similar).filter { seen.insert($0.key).inserted }
            #if DEBUG
            // Simulator only: `-linkItSearch TEXT` types a search; `-linkItLookup TEXT` looks a word up.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-linkItSearch"), i + 1 < args.count { query = args[i + 1] }
            if let i = args.firstIndex(of: "-linkItLookup"), i + 1 < args.count { lookUp(args[i + 1]) }
            // Simulator only: `-linkItDemo` picks the first word and "Action with it" (nothing is saved);
            // `-linkItPhrase TEXT` then types my own words and makes the Dutch phrase.
            if args.contains("-linkItDemo"), let first = suggestions?.first {
                try? await Task.sleep(for: .seconds(1.5))
                pickPartner(first)
                try? await Task.sleep(for: .seconds(1))
                pickKind(.action)
                if let i = args.firstIndex(of: "-linkItPhrase"), i + 1 < args.count {
                    ownText = args[i + 1]
                    makePhrase(first, .action)
                }
            }
            #endif
        }
    }

    // MARK: Steps

    private var partnerStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            step(1, "Which word does it remind me of?")
            searchField
            if let lookup {
                lookupCard(lookup)
            } else if !typed.isEmpty {
                searchResults
            } else if let suggestions {
                if suggestions.isEmpty {
                    Text("No known words yet. Mark some words ✓ first.").foregroundStyle(.secondary)
                }
                VStack(spacing: 0) {
                    ForEach(suggestions.prefix(shown)) { other in
                        Button { pickPartner(other) } label: {
                            HStack(spacing: 10) {
                                Circle().fill(other.mapState().color).frame(width: 9, height: 9)
                                Text(other.dutch).font(.body.weight(.medium))
                                Text(other.english).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 33)
                    }
                    if suggestions.count > shown {
                        Button("Show more") { withAnimation { shown += 8 } }
                            .font(.subheadline.weight(.medium))
                            .padding(12)
                    }
                }
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Finding words close to it…").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Find or add a word or expression", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit(submit)
                .onChange(of: query) { if lookup != nil { withAnimation(.snappy) { lookup = nil } } }
            if !query.isEmpty {
                Button {
                    query = ""
                    lookup = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
    }

    /// My words that match (any state), then frequency-list words I don't have,
    /// then "Look up" for whatever I typed (expressions too).
    private var searchResults: some View {
        let mine = Self.partnerMatches(typed, in: items, excluding: item.key)
        let have = Set(items.map { WordNetwork.bare($0.dutch) })
        let listed = FrequencyTable.shared.words(startingWith: WordNetwork.bare(typed), limit: 30)
            .filter { !have.contains($0.word) }
            .prefix(4)
        let exact = mine.contains { Self.isExact(typed, $0) }
        return VStack(spacing: 0) {
            ForEach(mine) { other in
                let already = linked.contains(other.key)
                row(disabled: already) { pickPartner(other) } label: {
                    Circle().fill(other.mapState().color).frame(width: 9, height: 9)
                    Text(other.dutch).font(.body.weight(.medium))
                    Text(other.english).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    if already { Text("linked").font(.caption).foregroundStyle(.tertiary) }
                }
            }
            if !listed.isEmpty {
                Text("Not in my words yet").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 2)
                ForEach(Array(listed), id: \.word) { entry in
                    row { lookUp(entry.word) } label: {
                        Image(systemName: "plus.circle").foregroundStyle(.secondary).frame(width: 9)
                        Text(entry.word).font(.body.weight(.medium))
                        Text("#\(entry.rank.formatted()) in the word list").font(.caption).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                }
            }
            if typed.count >= 2, !exact {
                row { lookUp(typed) } label: {
                    Image(systemName: "sparkle.magnifyingglass").foregroundStyle(.secondary).frame(width: 9)
                    Text("Look up “\(typed)” and add it").font(.body.weight(.medium))
                    Spacer(minLength: 0)
                }
            } else if mine.isEmpty, listed.isEmpty {
                Text("Type a bit more to look it up.").font(.subheadline).foregroundStyle(.secondary).padding(14)
            }
        }
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func row<Label: View>(disabled: Bool = false, action: @escaping () -> Void,
                                  @ViewBuilder label: () -> Label) -> some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 10) { label() }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(disabled)
            .opacity(disabled ? 0.5 : 1)
            Divider().padding(.leading, 33)
        }
    }

    /// A searched word that isn't mine yet: looked up, then added to my lessons and picked.
    private func lookupCard(_ lookup: Lookup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                if let result = lookup.result {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(result.lemma).font(.title3.bold())
                            Text(result.english).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Text("\(ItemKind(rawValue: result.kind)?.label ?? result.kind) · \(result.cefr) · not in my words yet")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else if let error = lookup.error {
                    Text(error).font(.subheadline).foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Looking up “\(lookup.token)”…").foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    withAnimation(.snappy) { self.lookup = nil }
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")
            }
            if let result = lookup.result {
                Button { addAndPick(result) } label: {
                    Text("Add to my lessons and link to it")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var kindStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            step(2, "What connects them?")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach([LinkKind.similar, .phrase, .action, .memory], id: \.self) { kind in
                    Button { pickKind(kind) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Image(systemName: Self.symbol(kind)).font(.title3)
                            Text(Self.title(kind)).font(.subheadline.weight(.semibold))
                            Text(Self.example(kind)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
                        .padding(12)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// Optional: my own words made into a Dutch phrase, or an AI suggestion; then Save.
    private func reasonStep(_ partner: LearningItem, _ kind: LinkKind) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            step(3, "Why do they go together? (optional)")

            VStack(alignment: .leading, spacing: 10) {
                Text("In my own words").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                TextField("e.g. we always buy bread at the market", text: $ownText, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($ownTextFocused)
                    .padding(10)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                HStack(spacing: 8) {
                    Button { makePhrase(partner, kind) } label: {
                        Label("Make it a Dutch phrase", systemImage: "sparkles").font(.subheadline.weight(.medium))
                    }
                    .disabled(ownText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || makingPhrase)
                    if makingPhrase { ProgressView().controlSize(.small) }
                    Spacer()
                    if !ownText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !makingPhrase {
                        Button("Keep as typed") { choose(ownText.trimmingCharacters(in: .whitespacesAndNewlines)) }
                            .font(.subheadline)
                    }
                }
                if phraseFailed {
                    Text("Couldn't make a phrase right now.").font(.caption).foregroundStyle(.secondary)
                }
                if let phrase { option(phrase) }
            }
            .padding(14)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))

            if let reasons {
                Text("Suggestions").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
                ForEach(reasons, id: \.self) { option($0) }
                Button { draft(partner, kind) } label: {
                    Label("Three other suggestions", systemImage: "arrow.clockwise").font(.subheadline.weight(.medium))
                }
            } else if drafting {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Thinking of three reasons…").foregroundStyle(.secondary)
                }
            } else {
                Button { draft(partner, kind) } label: {
                    Label(failed ? "Couldn't suggest any. Try again" : "Suggest reasons", systemImage: "lightbulb")
                        .font(.subheadline.weight(.medium))
                }
            }

            Button { save() } label: {
                Text(chosenReason == nil ? "Save link without a reason" : "Save link")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 8)
        }
    }

    /// A reason I can pick (tap again to unpick).
    private func option(_ reason: String) -> some View {
        let picked = chosenReason == reason
        return Button { choose(picked ? nil : reason) } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(picked ? Color.accentColor : .secondary)
                Text(reason)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(picked ? Color.accentColor : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    private func chosen(_ partner: LearningItem) -> some View {
        Button {
            withAnimation(.snappy) { self.partner = nil; kind = nil; resetReasons() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "link")
                Text(item.dutch).bold() + Text("  ↔  ") + Text(partner.dutch).bold()
                Spacer()
                Text("Change").font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func chosenKind(_ kind: LinkKind) -> some View {
        Button {
            withAnimation(.snappy) { self.kind = nil; resetReasons() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: Self.symbol(kind))
                Text(kind.label)
                Spacer()
                Text("Change").font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func step(_ n: Int, _ title: String) -> some View {
        Text("\(n). \(title)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
    }

    // MARK: Actions

    private func pickPartner(_ other: LearningItem) {
        searchFocused = false
        withAnimation(.snappy) {
            partner = other
            query = ""
            lookup = nil
        }
    }

    /// Return on the keyboard: the word I typed if it's mine, otherwise look it up.
    private func submit() {
        guard typed.count >= 2 else { return }
        if let match = items.first(where: { $0.key != item.key && Self.isExact(typed, $0) }), !linked.contains(match.key) {
            pickPartner(match)
        } else {
            lookUp(typed)
        }
    }

    /// Looks a word or expression up; one already in my words is picked straight away.
    private func lookUp(_ token: String) {
        searchFocused = false
        withAnimation(.snappy) { lookup = Lookup(token: token) }
        Task {
            do {
                let result = try await WordLookup.shared.lookup(token: token, sentence: "")
                guard lookup?.token == token else { return }
                let key = result.lemma.lowercased()
                if key == item.key {
                    withAnimation(.snappy) { lookup?.error = "That's \(item.dutch) itself. Pick another word." }
                } else if let existing = items.first(where: { $0.key == key }) {
                    pickPartner(existing)
                } else {
                    withAnimation(.snappy) { lookup?.result = result }
                    #if DEBUG
                    // Simulator only: `-linkItAddDemo` presses "Add to my lessons and link to it" by itself.
                    if ProcessInfo.processInfo.arguments.contains("-linkItAddDemo") {
                        try? await Task.sleep(for: .seconds(2))
                        addAndPick(result)
                    }
                    #endif
                }
            } catch {
                withAnimation(.snappy) {
                    lookup?.error = KeychainStore.loadKey() == nil
                        ? "Add your OpenAI key in Settings to look up new words."
                        : "Couldn't look up “\(token)”. Check the connection and try again."
                }
            }
        }
    }

    /// Adds the looked-up word to my lessons, links it into the network in the background, and picks it.
    private func addAndPick(_ result: WordLookup.Result) {
        let new = LearningItem.addLookedUp(result, in: context)
        Task { try? await NetworkLinker.shared.link(new, in: context) }
        pickPartner(new)
    }

    /// My words matching a search, best first; known words first among equals.
    nonisolated static func partnerMatches(_ query: String, in items: [LearningItem], excluding key: String,
                                           limit: Int = 8) -> [LearningItem] {
        items.compactMap { other -> (Int, LearningItem)? in
            guard other.key != key,
                  let score = WordNetwork.matchScore(query, label: other.dutch, gloss: other.english) else { return nil }
            // Same kind of match (Dutch prefix, Dutch inside, English…): known words first, then shorter.
            return ((score / 1000) * 10_000 + (other.mapState().isGreen ? 0 : 5000) + score % 1000, other)
        }
        .sorted { $0.0 < $1.0 }
        .prefix(limit)
        .map(\.1)
    }

    /// The typed text is this word: its Dutch with or without de/het, or its key.
    nonisolated static func isExact(_ typed: String, _ other: LearningItem) -> Bool {
        let t = typed.trimmingCharacters(in: .whitespaces).lowercased()
        return other.dutch.lowercased() == t || WordNetwork.bare(other.dutch) == WordNetwork.bare(t) || other.key == t
    }

    private func pickKind(_ kind: LinkKind) {
        withAnimation(.snappy) { self.kind = kind }
    }

    private func resetReasons() {
        reasons = nil
        drafting = false
        failed = false
        phrase = nil
        phraseFailed = false
        chosenReason = nil
    }

    private func choose(_ reason: String?) {
        ownTextFocused = false
        withAnimation(.snappy) { chosenReason = reason }
    }

    private func draft(_ partner: LearningItem, _ kind: LinkKind) {
        if let reasons, reasons.contains(chosenReason ?? "") { chosenReason = nil }
        reasons = nil
        drafting = true
        failed = false
        Task {
            do {
                let drafted = try await NetworkLinker.shared.draftReasons(from: item, to: partner, kind: kind)
                withAnimation(.snappy) { reasons = drafted }
            } catch {
                failed = true
            }
            drafting = false
        }
    }

    /// My own words → one Dutch sentence with both words (and its English), picked straight away.
    private func makePhrase(_ partner: LearningItem, _ kind: LinkKind) {
        let text = ownText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        ownTextFocused = false
        makingPhrase = true
        phraseFailed = false
        Task {
            do {
                let made = try await NetworkLinker.shared.phrase(from: text, item: item, other: partner)
                let reason = "\(made.dutch) (\(made.english))"
                withAnimation(.snappy) {
                    if chosenReason == phrase { chosenReason = reason }
                    phrase = reason
                    if chosenReason == nil { chosenReason = reason }
                }
            } catch {
                phraseFailed = true
            }
            makingPhrase = false
        }
    }

    private func save() {
        guard let partner, let kind else { return }
        NetworkLinker.shared.saveOwn(from: item, to: partner, kind: kind, reason: chosenReason ?? "", in: context)
        onSaved(partner.key)
        dismiss()
    }

    /// The three groups of the word field, or a memory of my own that fits none of them.
    private static func title(_ kind: LinkKind) -> String {
        switch kind {
        case .similar, .opposite: "Describe with it"
        case .phrase: "Phrase with it"
        case .action: "Action with it"
        case .memory: "A memory of mine"
        }
    }

    private static func symbol(_ kind: LinkKind) -> String {
        switch kind {
        case .similar, .opposite: "paintpalette"
        case .phrase: "text.bubble"
        case .action: "figure.walk"
        case .memory: "person.crop.circle.badge.clock"
        }
    }

    private static func example(_ kind: LinkKind) -> String {
        switch kind {
        case .similar, .opposite: "Describes it, or the same quality (lang, groot)"
        case .phrase: "Said together, or inside an expression"
        case .action: "Something you do with it"
        case .memory: "Something from my own life"
        }
    }
}
