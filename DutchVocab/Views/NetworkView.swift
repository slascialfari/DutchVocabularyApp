import SwiftData
import SwiftUI

/// N3: the Progress tab's Network view. Every word I've seen sits in a 3D web, coloured like the map;
/// links take the strength of their weaker word. Grey words next to mine (the frontier) wait to be lit.
/// Tapping a word focuses it: its links and the paths to it from words I know stay sharp, the rest
/// of the network moves away and blurs. Search finds any word: one in the network, one from the
/// 100,000-word list, or anything I type, which is looked up, added and linked in (N1a).
struct NetworkView: View {
    let items: [LearningItem]
    /// Open focused on this word (from a lesson card).
    var startKey: String? = nil

    @Environment(\.modelContext) private var context
    @Query private var extraLinks: [NetworkLink]
    @Query private var memories: [LinkMemory]
    @State private var linkItFor: LearningItem?
    @State private var showAll = ProcessInfo.processInfo.arguments.contains("-networkAll")
    /// What pulls the words together (N9). `-arrange NAME` opens on one (Simulator demos).
    @State private var arrangement: Arrangement = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-arrange"), i + 1 < args.count else { return .meaning }
        return Arrangement(rawValue: args[i + 1]) ?? .meaning
    }()
    @State private var selected: Int?
    @State private var cardExpanded = ProcessInfo.processInfo.arguments.contains("-networkExpanded")
    /// The open card's tab: links first, as they matter most.
    @State private var cardTab: CardTab = ProcessInfo.processInfo.arguments.contains("-networkExplain") ? .explain
        : (ProcessInfo.processInfo.arguments.contains("-networkField") ? .field : .links)

    enum CardTab: Hashable { case links, field, paths, explain }
    @State private var query = ""
    @FocusState private var searching: Bool
    @State private var pending: PendingWord?
    @State private var linking: Set<String> = []
    @State private var linkError: String?
    @State private var bottomInset: CGFloat = 0
    /// A word just added: focused as soon as it appears in the network.
    @State private var focusWhenReady: String?
    @State private var pulse: (node: Int, id: Int)?
    @State private var given: [String: QuickAnswer] = [:]
    @State private var before: [String: ScheduleSnapshot] = [:]

    /// A word found by search that isn't in the network yet, while it's looked up and added.
    struct PendingWord: Equatable {
        var token: String
        var result: WordLookup.Result?
        var error: String?
        var adding = false
    }

    /// The shipped network plus the words I added and their links.
    private var network: WordNetwork {
        WordNetwork.shared.merged(
            extras: items.filter(\.isUserAdded).map { WordNetwork.Extra(key: $0.key) },
            // My own links first: when the AI also linked the same two words, mine is the one kept.
            links: extraLinks.sorted { $0.mine && !$1.mine }.map {
                WordNetwork.ExtraLink(a: $0.a, b: $0.b, kind: LinkKind(stored: $0.kind) ?? .similar, reason: $0.reason,
                                      mine: $0.mine)
            })
    }

    var body: some View {
        let network = network
        let byKey = Dictionary(items.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let states = network.keys.map { byKey[$0]?.mapState() ?? .unseen }
        let visible = network.visible(states: states, all: showAll)
        let memoryByKey = Dictionary(memories.map { ($0.key, (interval: $0.intervalDays, due: $0.dueDate)) },
                                     uniquingKeysWith: { a, _ in a })
        let linkStates = network.links.map { link in
            LinkStrength.state(words: LinkState(states[link.a], states[link.b]),
                               memory: memoryByKey.isEmpty ? nil : memoryByKey[LinkStrength.key(network.keys[link.a], network.keys[link.b])])
        }
        let layout = ArrangedLayout.make(network, arrangement)
        let scene = NetworkScene(
            network: network, states: states, visible: visible,
            labels: network.keys.map { byKey[$0]?.dutch ?? $0 }, linkStates: linkStates,
            arrangement: arrangement, layout: layout,
            glows: arrangement == .meaning ? GroupGlow.make(network, positions: layout.positions, visible: visible) : [])
        let focus = selected.flatMap {
            $0 < network.keys.count ? network.focus(on: $0, states: states, linkStates: linkStates) : nil
        }
        let loose = network.keys.indices.filter { network.isLoose($0) && byKey[network.keys[$0]]?.isUserAdded == true }

        VStack(spacing: 0) {
            header(network: network, states: states, linkStates: linkStates, loose: loose, byKey: byKey,
                   focused: selected != nil)
            ZStack(alignment: .bottom) {
                NetworkCanvas(scene: scene, focus: focus, pulse: pulse, bottomInset: bottomInset) { node in
                    searching = false
                    if let node {
                        select(node)
                    } else if selected != nil {
                        withAnimation(.snappy) { cardExpanded = false }
                    }
                }

                VStack(spacing: 0) {
                    if let pending {
                        pendingCard(pending, network: network)
                    } else if let node = selected, let item = byKey[network.keys[node]], let focus {
                        let groups = Set(network.linksOf[node].map { network.links[$0].group }).sorted()
                        if !groups.isEmpty, query.isEmpty { focusLegend(groups) }
                        card(node: node, item: item, focus: focus, scene: scene, byKey: byKey)
                    } else if query.isEmpty {
                        legend
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomInset = $0 }

                if selected != nil, query.isEmpty {
                    Button {
                        withAnimation(.snappy) { selected = nil }
                    } label: {
                        Label("Whole network", systemImage: "chevron.left")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }

                if !query.isEmpty {
                    results(network: network, scene: scene, byKey: byKey)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
            }
        }
        .background(NetworkCanvas.space)
        .environment(\.colorScheme, .dark)
        .sheet(item: $linkItFor) { item in
            let network = network
            let linked = Set((network.index[item.key].map { node in
                network.linksOf[node].map { network.keys[network.links[$0].other(node)] } } ?? []))
            LinkItSheet(item: item, linked: linked, nearby: Self.nearby(item.key, in: network)) { partner in
                withAnimation(.snappy) { cardExpanded = true; cardTab = .links }
                focusWhenReady = item.key
                _ = partner
            }
        }
        .onChange(of: network.keys.count + network.links.count) { _, _ in
            guard let key = focusWhenReady, let node = network.index[key] else { return }
            focusWhenReady = nil
            select(node)
            pulse = (node, (pulse?.id ?? 0) + 1)
        }
        .task {
            if let startKey, let node = network.index[startKey] {
                try? await Task.sleep(for: .seconds(0.35))
                select(node)
            }
            #if DEBUG
            // Simulator only: `-networkSelect KEY` focuses that word; `-networkRateDemo` then rates it ✓;
            // `-networkSearch TEXT` types a search; `-networkLookup TEXT` looks a word up to add it.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-networkSearch"), i + 1 < args.count { query = args[i + 1] }
            if let i = args.firstIndex(of: "-networkLookup"), i + 1 < args.count { lookUp(args[i + 1]) }
            if let i = args.firstIndex(of: "-networkSelect"), i + 1 < args.count, let node = network.index[args[i + 1]] {
                try? await Task.sleep(for: .seconds(0.6))
                select(node)
                // `-networkLinkIt` then opens Link it for that word.
                if args.contains("-networkLinkIt") {
                    try? await Task.sleep(for: .seconds(1))
                    linkItFor = byKey[network.keys[node]]
                }
                if args.contains("-networkRateDemo"), let item = byKey[network.keys[node]] {
                    try? await Task.sleep(for: .seconds(1.6))
                    rate(item, node: node, .yes)
                }
            }
            #endif
        }
    }

    // MARK: Header, search and legend

    private func header(network: WordNetwork, states: [MapState], linkStates: [LinkState], loose: [Int],
                        byKey: [String: LearningItem], focused: Bool) -> some View {
        let seen = states.filter { $0 != .unseen }.count
        let solid = linkStates.filter { $0 == .solid }.count
        return VStack(alignment: .leading, spacing: 10) {
            if !focused {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    (Text("\(seen)").font(.title3.bold()) + Text(" words   ").foregroundStyle(.secondary)
                        + Text("\(solid)").font(.title3.bold()) + Text(" solid links").foregroundStyle(.secondary))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 8)
                    Menu {
                        Picker("Arrange by", selection: $arrangement) {
                            ForEach(Arrangement.allCases, id: \.self) { option in
                                Label(option.label, systemImage: option.symbol).tag(option)
                            }
                        }
                    } label: {
                        Label(arrangement.shortLabel, systemImage: arrangement.symbol)
                            .lineLimit(1)
                            .fixedSize()
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                    }
                    .accessibilityLabel("Arrange by: \(arrangement.label)")
                    Button {
                        withAnimation { showAll.toggle() }
                    } label: {
                        Image(systemName: showAll ? "circle.grid.3x3.fill" : "circle.grid.3x3")
                            .lineLimit(1)
                            .fixedSize()
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showAll ? "All grey words" : "Grey words nearby")
                    .accessibilityHint("Shows every grey word, or only the ones next to mine")
                }
                if !loose.isEmpty {
                    let words = loose.compactMap { byKey[network.keys[$0]] }
                    Button {
                        Task { for item in words { await link(item) } }
                    } label: {
                        HStack(spacing: 8) {
                            if !linking.isEmpty { ProgressView().controlSize(.small) }
                            Image(systemName: "point.3.connected.trianglepath.dotted")
                            Text(linking.isEmpty
                                 ? "Link my \(words.count) added word\(words.count == 1 ? "" : "s") into the network"
                                 : "Linking \(linking.count == 1 ? (linking.first ?? "") : "words")…")
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(MapState.notKnown.color.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .disabled(!linking.isEmpty)
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find or add a word", text: $query)
                    .focused($searching)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    /// Search results: words in the network, then words from the frequency list that aren't in it,
    /// then "Look up" for whatever I typed.
    private func results(network: WordNetwork, scene: NetworkScene, byKey: [String: LearningItem]) -> some View {
        let glosses = network.keys.map { byKey[$0]?.english ?? "" }
        let found = network.search(query, labels: scene.labels, glosses: glosses, limit: 6)
        let inNetwork = Set(scene.labels.map { WordNetwork.bare($0) })
        let listed = FrequencyTable.shared.words(startingWith: WordNetwork.bare(query), limit: 30)
            .filter { !inNetwork.contains($0.word) }
            .prefix(4)
        let typed = query.trimmingCharacters(in: .whitespaces)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(found, id: \.self) { node in
                    resultRow {
                        query = ""
                        searching = false
                        select(node)
                    } label: {
                        KnowledgeDot(state: scene.states[node], size: 9)
                        Text(scene.labels[node]).font(.body.weight(.medium))
                        Text(glosses[node]).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Divider().padding(.leading, 33)
                }
                if !listed.isEmpty {
                    Text("Not in my network yet").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 2)
                    ForEach(Array(listed), id: \.word) { entry in
                        resultRow { lookUp(entry.word) } label: {
                            Image(systemName: "plus.circle").foregroundStyle(.secondary).frame(width: 9)
                            Text(entry.word).font(.body.weight(.medium))
                            Text("#\(entry.rank.formatted()) in the word list").font(.caption).foregroundStyle(.secondary)
                        }
                        Divider().padding(.leading, 33)
                    }
                }
                if typed.count >= 2 {
                    resultRow { lookUp(typed) } label: {
                        Image(systemName: "sparkle.magnifyingglass").foregroundStyle(.secondary).frame(width: 9)
                        Text("Look up “\(typed)” and add it").font(.body.weight(.medium))
                    }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 440)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private func resultRow<Label: View>(action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                label()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Line colour = what the linked word does; line style = how strong the link is;
    /// a word's brightness = how well I know it.
    private var legend: some View {
        VStack(alignment: .leading, spacing: 8) {
            if arrangement != .meaning {
                Label(arrangement.blurb, systemImage: arrangement.symbol)
                    .font(.caption.weight(.medium))
            }
            FlowLayout(spacing: 12, lineSpacing: 6) {
                ForEach(LinkGroup.allCases, id: \.self) { group in
                    HStack(spacing: 6) {
                        LinkSwatch(group: group, state: .solid)
                        Text(group.shortLabel).font(.caption2)
                    }
                }
            }
            HStack(spacing: 12) {
                ForEach([MapState.known, .notKnown, .unseen], id: \.self) { state in
                    HStack(spacing: 5) {
                        KnowledgeDot(state: state, size: 8)
                        Text(state == .known ? "Known" : (state == .notKnown ? "Learning" : "Not seen"))
                            .font(.caption2)
                    }
                }
                HStack(spacing: 5) {
                    LinkSwatch(group: .describe, state: .fading, neutral: true)
                    Text("Fading link").font(.caption2)
                }
            }
            Text("Drag to turn · pinch to zoom · tap a word to focus it")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(10)
        .allowsHitTesting(false)
    }

    /// One line above the card while a word is focused: the groups its links fall in.
    private func focusLegend(_ groups: [LinkGroup]) -> some View {
        HStack(spacing: 12) {
            ForEach(groups, id: \.self) { group in
                HStack(spacing: 5) {
                    Circle().fill(group.color).frame(width: 7, height: 7)
                    Text(group.label).font(.caption2.weight(.medium))
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(.horizontal, 10)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    // MARK: Word card

    /// Compact by default (the word, its meaning and the main action) so the focus stays visible;
    /// the chevron opens the paths and links. Closing it never leaves the focus: "Whole network" does.
    private func card(node: Int, item: LearningItem, focus: WordNetwork.Focus, scene: NetworkScene,
                      byKey: [String: LearningItem]) -> some View {
        let network = scene.network
        let state = scene.states[node]
        let neighbours = network.linksOf[node].sorted {
            (network.links[$0].mine ? 0 : 1, scene.states[network.links[$0].other(node)])
                < (network.links[$1].mine ? 0 : 1, scene.states[network.links[$1].other(node)])
        }
        let loose = network.isLoose(node) && item.isUserAdded
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.snappy) { cardExpanded.toggle() }
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(item.dutch).font(.title3.bold())
                            Text(item.english).foregroundStyle(.secondary).lineLimit(1)
                        }
                        HStack(spacing: 6) {
                            KnowledgeDot(state: state, size: 9)
                            Text(state.label).font(.caption.weight(.medium))
                            Text("· \(item.cefr)").font(.caption).foregroundStyle(.secondary)
                            if item.isUserAdded {
                                Text("· added by me").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    if state != .unseen {
                        Button {
                            linkItFor = item
                        } label: {
                            Image(systemName: "link.badge.plus")
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 34, height: 34)
                                .background(Color(.tertiarySystemFill), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Link it to a word I know")
                    }
                    Image(systemName: "chevron.up")
                        .font(.subheadline.weight(.semibold))
                        .rotationEffect(.degrees(cardExpanded ? 180 : 0))
                        .frame(width: 34, height: 34)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.dutch), \(item.english), \(state.label)")
            .accessibilityHint(cardExpanded ? "Shows less" : "Shows links, paths and an explanation")

            if state == .unseen || given[item.key] != nil {
                quickRate(item, node: node)
            }
            if loose {
                linkButton(item)
            }

            if cardExpanded {
                // Three tabs so nothing piles up: links (what matters most), paths from words I
                // know, and an explanation, asked for once and kept on the card.
                Picker("Show", selection: $cardTab) {
                    Text("Links · \(neighbours.count)").tag(CardTab.links)
                    Text("Field").tag(CardTab.field)
                    Text("Paths").tag(CardTab.paths)
                    Text("Explain").tag(CardTab.explain)
                }
                .pickerStyle(.segmented)
                Group {
                    switch cardTab {
                    case .links:
                        if neighbours.isEmpty {
                            Text("No links yet.").font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 0) {
                                    ForEach(neighbours, id: \.self) { l in
                                        let link = network.links[l]
                                        let other = link.other(node)
                                        Button { select(other) } label: {
                                            linkRow(link, state: scene.linkStates[l], other: other, scene: scene,
                                                    item: byKey[network.keys[other]])
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .scrollBounceBehavior(.basedOnSize)
                        }
                    case .field:
                        WordFieldBox(
                            item: item,
                            mine: neighbours.map { scene.labels[network.links[$0].other(node)] },
                            resolve: { dutch in
                                let found = network.index[dutch.lowercased()] ?? Self.bareIndex(network)[WordNetwork.bare(dutch)]
                                return found.map { ($0, scene.states[$0]) }
                            },
                            open: { select($0) },
                            add: { lookUp($0) })
                        .id(item.key)
                    case .paths:
                        if focus.paths.isEmpty {
                            Text("No path from words I know yet.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            paths(focus.paths, scene: scene)
                        }
                    case .explain:
                        ScrollView {
                            ExplainBox(item: item, inNetwork: true).id(item.key)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        // A new answer scrolls into view; the explanation still opens at its top.
                        .defaultScrollAnchor(.bottom, for: .sizeChanges)
                    }
                }
                .frame(maxHeight: cardTab == .explain || cardTab == .field ? 320 : 230, alignment: .top)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
        .padding(10)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func linkButton(_ item: LearningItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Not linked yet: it floats on its own, waiting to join the network.")
                .font(.caption).foregroundStyle(.secondary)
            Button {
                Task { await link(item) }
            } label: {
                HStack {
                    if linking.contains(item.key) { ProgressView().controlSize(.small) }
                    Text(linking.contains(item.key) ? "Linking…" : "Link it into my network")
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.borderedProminent)
            .disabled(linking.contains(item.key))
            if let linkError {
                Text(linkError).font(.caption).foregroundStyle(MapState.notKnown.color)
            }
        }
    }

    /// A word from search that isn't in the network: looked up, then added to my lessons and linked.
    private func pendingCard(_ word: PendingWord, network: WordNetwork) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                if let result = word.result {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(result.lemma).font(.title3.bold())
                            Text(result.english).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Text("\(ItemKind(rawValue: result.kind)?.label ?? result.kind) · \(result.cefr) · not in my words yet")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else if let error = word.error {
                    Text(error).font(.subheadline).foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Looking up “\(word.token)”…").foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    withAnimation(.snappy) { pending = nil }
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 34, height: 34)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")
            }
            if let result = word.result {
                Button {
                    Task { await add(result) }
                } label: {
                    HStack {
                        if word.adding { ProgressView().controlSize(.small) }
                        Text(word.adding ? "Adding and linking…" : "Add to my lessons and link it")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(word.adding)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
        .padding(10)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// The routes to this word from words I know: one line each, every word tappable.
    private func paths(_ paths: [[Int]], scene: NetworkScene) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("From words I know").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.bottom, -2)
            ForEach(paths.prefix(2), id: \.self) { path in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(path.enumerated()), id: \.offset) { i, node in
                            if i > 0 {
                                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                            }
                            Button { select(node) } label: {
                                HStack(spacing: 5) {
                                    KnowledgeDot(state: scene.states[node], size: 7)
                                    Text(scene.labels[node]).font(.subheadline.weight(i == path.count - 1 ? .bold : .regular))
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(.tertiarySystemFill), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func linkRow(_ link: WordNetwork.Link, state: LinkState, other: Int, scene: NetworkScene,
                         item: LearningItem?) -> some View {
        HStack(spacing: 10) {
            LinkSwatch(group: link.group, state: state)
            KnowledgeDot(state: scene.states[other], size: 9)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item?.dutch ?? scene.network.keys[other]).font(.subheadline.weight(.medium))
                    Text(link.kind.label).font(.caption2).foregroundStyle(.secondary)
                    if link.mine {
                        Text("my link").font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.35), in: Capsule())
                    }
                    Text(state.label.lowercased()).font(.caption2).foregroundStyle(.tertiary)
                }
                if !link.reason.isEmpty {
                    Text(link.reason).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func quickRate(_ item: LearningItem, node: Int) -> some View {
        HStack(spacing: 10) {
            ForEach(QuickAnswer.allCases, id: \.self) { answer in
                let picked = given[item.key] == answer
                Button {
                    rate(item, node: node, answer)
                } label: {
                    Label(answer.label, systemImage: answer.symbol)
                        .font(.subheadline.weight(.semibold))
                        .labelStyle(.iconOnly)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(picked ? Color.black : Self.tint(answer))
                        .background(picked ? Self.tint(answer) : Color(.tertiarySystemFill), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(answer.label): \(item.dutch)")
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
    }

    // MARK: Actions

    private func select(_ node: Int) {
        withAnimation(.snappy) {
            pending = nil
            selected = node
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-networkLinks")
                || ProcessInfo.processInfo.arguments.contains("-networkExplain")
                || ProcessInfo.processInfo.arguments.contains("-networkField") { return }
            #endif
            cardTab = .links
        }
    }

    private func select(key: String) {
        if let node = network.index[key] { select(node) }
    }

    /// Looks a word up before adding it; a word I already have opens straight away.
    private func lookUp(_ token: String) {
        query = ""
        searching = false
        withAnimation(.snappy) {
            selected = nil
            pending = PendingWord(token: token)
        }
        Task {
            do {
                let result = try await WordLookup.shared.lookup(token: token, sentence: "")
                let key = result.lemma.lowercased()
                if items.contains(where: { $0.key == key }), network.index[key] != nil {
                    select(key: key)
                } else {
                    withAnimation(.snappy) { pending?.result = result }
                    #if DEBUG
                    // Simulator only: `-networkAddDemo` presses "Add and link" by itself.
                    if ProcessInfo.processInfo.arguments.contains("-networkAddDemo") {
                        try? await Task.sleep(for: .seconds(2))
                        await add(result)
                    }
                    #endif
                }
            } catch {
                withAnimation(.snappy) {
                    pending?.error = error is OpenAIError && KeychainStore.loadKey() == nil
                        ? "Add your OpenAI key in Settings to look up new words."
                        : "Couldn't look up “\(token)”. Check the connection and try again."
                }
            }
        }
    }

    /// Adds the word to my lessons (as search on Home does), links it in, then focuses it.
    private func add(_ result: WordLookup.Result) async {
        pending?.adding = true
        let key = result.lemma.lowercased()
        let item: LearningItem
        if let existing = items.first(where: { $0.key == key }) {
            item = existing
        } else {
            item = LearningItem.addLookedUp(result, in: context)
        }
        focusWhenReady = key
        await link(item)
        withAnimation(.snappy) { pending = nil }
    }

    private func link(_ item: LearningItem) async {
        linkError = nil
        linking.insert(item.key)
        defer { linking.remove(item.key) }
        do {
            try await NetworkLinker.shared.link(item, in: context)
            if let node = network.index[item.key] { pulse = (node, (pulse?.id ?? 0) + 1) }
        } catch {
            linkError = KeychainStore.loadKey() == nil
                ? "Add your OpenAI key in Settings to link words."
                : "Couldn't link “\(item.dutch)” right now. Try again in a moment."
        }
    }

    private func rate(_ item: LearningItem, node: Int, _ answer: QuickAnswer) {
        guard given[item.key] != answer else { return }
        if let snapshot = before[item.key] {
            snapshot.restore(to: item)            // changing the answer: undo the first one
        } else {
            before[item.key] = ScheduleSnapshot(item)
        }
        withAnimation {
            item.applyQuick(answer)
            given[item.key] = answer
        }
        pulse = (node, (pulse?.id ?? 0) + 1)
        try? context.save()
    }

    /// Network nodes by their bare form (no article, lowercased), to find a field word.
    @MainActor private static var bareCache: (count: Int, index: [String: Int]) = (0, [:])
    @MainActor private static func bareIndex(_ network: WordNetwork) -> [String: Int] {
        if bareCache.count != network.keys.count {
            bareCache = (network.keys.count, Dictionary(network.keys.enumerated().map { (WordNetwork.bare($1), $0) },
                                                        uniquingKeysWith: { a, _ in a }))
        }
        return bareCache.index
    }

    /// Words one and then two links away from `key`.
    private static func nearby(_ key: String, in network: WordNetwork) -> [String] {
        guard let node = network.index[key] else { return [] }
        let first = network.linksOf[node].map { network.links[$0].other(node) }
        var seen = Set(first + [node])
        var second: [Int] = []
        for n in first {
            for l in network.linksOf[n] where seen.insert(network.links[l].other(n)).inserted {
                second.append(network.links[l].other(n))
            }
        }
        return (first + second).map { network.keys[$0] }
    }

    private static func tint(_ answer: QuickAnswer) -> Color {
        switch answer {
        case .no: MapState.notKnown.color
        case .unsure: MapState.fading.color
        case .yes: MapState.known.color
        }
    }
}

/// The network opened from a lesson card, focused on that card's word.
struct NetworkSheet: View {
    let key: String

    @Query private var items: [LearningItem]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            NetworkView(items: items, startKey: key)
                .navigationTitle("Network")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(NetworkCanvas.space, for: .navigationBar)
                .toolbarBackgroundVisibility(.visible, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

/// Opens the network on a word.
struct NetworkRequest: Identifiable {
    let key: String
    var id: String { key }
}

/// What to draw this moment: the network plus each word's state and label.
struct NetworkScene {
    let network: WordNetwork
    let states: [MapState]
    let visible: [Bool]
    let labels: [String]
    /// Each link's strength now (its words, held back by its own memory).
    let linkStates: [LinkState]
    let arrangement: Arrangement
    /// Where the arrangement puts each word, which words it covers, and its captions.
    let layout: ArrangedLayout
    /// The meaning groups' glows on the zoomed-out network (Meaning only).
    let glows: [GroupGlow]

    var positions: [SIMD3<Float>] { layout.positions }
}

// MARK: - Camera

/// Everything the camera animates, as one value SwiftUI can interpolate.
struct CameraState: VectorArithmetic {
    var yaw = 0.6
    var pitch = -0.25
    var zoom = 1.0
    /// Points covered at the bottom by the card or legend: the network centres in the space above.
    var lift = 0.0
    /// 0…1: how far the focus has pulled its words in and pushed the rest away.
    var focus = 0.0
    /// 0…1: crossfade from the previous focus's words to the new one's.
    var swap = 1.0
    /// 0…1: the ring spreading from a word I just rated.
    var glow = 1.0
    /// 0…1: gliding from the previous arrangement to this one.
    var morph = 1.0
    /// The point the camera turns around: the focused word, or the middle of the network.
    var px = 0.0, py = 0.0, pz = 0.0

    private var values: [Double] { [yaw, pitch, zoom, lift, focus, swap, glow, px, py, pz, morph] }

    private init(_ v: [Double]) {
        (yaw, pitch, zoom, lift, focus) = (v[0], v[1], v[2], v[3], v[4])
        (swap, glow, px, py, pz, morph) = (v[5], v[6], v[7], v[8], v[9], v[10])
    }

    init() {}

    static var zero: CameraState { CameraState(Array(repeating: 0, count: 11)) }

    static func + (a: CameraState, b: CameraState) -> CameraState {
        CameraState(zip(a.values, b.values).map { $0 + $1 })
    }

    static func - (a: CameraState, b: CameraState) -> CameraState {
        CameraState(zip(a.values, b.values).map { $0 - $1 })
    }

    mutating func scale(by rhs: Double) { self = CameraState(values.map { $0 * rhs }) }

    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
}

/// A perspective camera looking at the pivot from +z.
struct Camera {
    let state: CameraState
    let size: CGSize
    static let distance = 3.4

    struct Projected {
        let point: CGPoint
        /// Closer to the viewer is larger; ~1 at the pivot's plane.
        let scale: CGFloat
        /// Rotated z: positive towards the viewer.
        let z: Double
        var inFront: Bool { Camera.distance - z > 0.05 }
    }

    /// Points per world unit at the pivot's plane (times a point's `scale` elsewhere).
    var unit: CGFloat { min(size.width, max(120, size.height - state.lift)) * 0.40 * state.zoom }

    /// `p` is relative to the pivot.
    func project(_ p: SIMD3<Double>) -> Projected {
        let cy = cos(state.yaw), sy = sin(state.yaw), cp = cos(state.pitch), sp = sin(state.pitch)
        let x1 = p.x * cy + p.z * sy
        let z1 = -p.x * sy + p.z * cy
        let y2 = p.y * cp - z1 * sp
        let z2 = p.y * sp + z1 * cp
        let f = Self.distance / max(0.2, Self.distance - z2)
        let free = max(120, size.height - state.lift)
        let s = min(size.width, free) * 0.40 * state.zoom
        let centreY = free / 2 + 8
        return Projected(point: CGPoint(x: size.width / 2 + x1 * s * f, y: centreY - y2 * s * f), scale: f, z: z2)
    }
}

// MARK: - 3D canvas

/// Draws the network and handles turning, zooming, tapping, and moving into and out of focus.
struct NetworkCanvas: View {
    static let space = Color(red: 0.05, green: 0.07, blue: 0.11)

    let scene: NetworkScene
    let focus: WordNetwork.Focus?
    let pulse: (node: Int, id: Int)?
    /// Height of the card or legend over the bottom of the canvas.
    let bottomInset: CGFloat
    /// A tapped word, or nil for empty space.
    let onTap: (Int?) -> Void

    @State private var cam = CameraState()
    @State private var shown: WordNetwork.Focus?
    @State private var previous: WordNetwork.Focus?
    /// Where each focus word sits, relative to the focused word (laid out when focusing).
    @State private var shownLayout: [Int: SIMD3<Double>] = [:]
    @State private var previousLayout: [Int: SIMD3<Double>] = [:]
    @State private var dragStart: (yaw: Double, pitch: Double)?
    @State private var zoomStart: Double?
    /// Where the words were in the previous arrangement, while they glide to the new one.
    @State private var fromPositions: [SIMD3<Float>] = []

    var body: some View {
        GeometryReader { geo in
            NetworkDrawing(scene: scene, shown: shown, previous: previous, shownLayout: shownLayout,
                           previousLayout: previousLayout, fromPositions: fromPositions, pulseNode: pulse?.node, cam: cam)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            let start = dragStart ?? (cam.yaw, cam.pitch)
                            dragStart = start
                            cam.yaw = start.yaw + value.translation.width * 0.008
                            cam.pitch = min(1.45, max(-1.45, start.pitch + value.translation.height * 0.008))
                        }
                        .onEnded { _ in dragStart = nil }
                        .simultaneously(with: MagnifyGesture()
                            .onChanged { value in
                                let start = zoomStart ?? cam.zoom
                                zoomStart = start
                                cam.zoom = min(12, max(0.5, start * value.magnification))
                            }
                            .onEnded { _ in zoomStart = nil })
                )
                .onTapGesture(coordinateSpace: .local) { point in
                    onTap(nearest(to: point, size: geo.size))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityText)
        }
        .onChange(of: focus) { old, new in move(from: old, to: new) }
        .onChange(of: scene.arrangement) { old, new in rearrange(from: old, to: new) }
        .onAppear {
            // The flat views face me square on from the start.
            if scene.arrangement != .meaning { (cam.yaw, cam.pitch) = (0, 0) }
        }
        .onChange(of: bottomInset, initial: true) { _, inset in
            withAnimation(.snappy) { cam.lift = Double(inset) }
        }
        .onChange(of: pulse?.id) { _, _ in
            cam.glow = 0
            withAnimation(.easeOut(duration: 1.4)) { cam.glow = 1 }
        }
    }

    private var accessibilityText: String {
        if let shown {
            return "Focused on \(scene.labels[shown.node]), with \(shown.members.count - 1) linked words"
        }
        return "Word network, \(scene.visible.filter { $0 }.count) words"
    }

    /// Glide every word to its place in the new arrangement. With nothing focused the camera turns to
    /// face the flat views square on; with a word focused it follows that word.
    private func rearrange(from old: Arrangement, to new: Arrangement) {
        fromPositions = ArrangedLayout.make(scene.network, old).positions
        cam.morph = 0
        withAnimation(.easeInOut(duration: 0.9)) {
            cam.morph = 1
            if let shown {
                let p = scene.positions[shown.node]
                (cam.px, cam.py, cam.pz) = (Double(p.x), Double(p.y), Double(p.z))
            } else {
                (cam.yaw, cam.pitch) = new == .meaning ? (0.6, -0.25) : (0, 0)
                cam.zoom = 1
                (cam.px, cam.py, cam.pz) = (0, 0, 0)
            }
        } completion: {
            if cam.morph >= 1 { fromPositions = [] }
        }
    }

    /// Glide to the new focus: its word becomes the pivot, its words gather, the rest spreads out and blurs.
    private func move(from old: WordNetwork.Focus?, to new: WordNetwork.Focus?) {
        guard let new else {
            withAnimation(.easeInOut(duration: 0.6)) {
                cam.focus = 0
                cam.zoom = 1
                (cam.px, cam.py, cam.pz) = (0, 0, 0)
            } completion: {
                if focus == nil { shown = nil; previous = nil; shownLayout = [:]; previousLayout = [:] }
            }
            return
        }
        let oldReach = shownLayout.values.map { ($0 * $0).sum().squareRoot() }.max() ?? 0
        previous = old == nil ? nil : shown
        previousLayout = old == nil ? [:] : shownLayout
        shown = new
        shownLayout = constellation(for: new)
        cam.swap = old == nil ? 1 : 0
        let p = scene.positions[new.node]
        // Zoom so the whole constellation fits the free space.
        let reach = shownLayout.values.map { ($0 * $0).sum().squareRoot() }.max() ?? 0.64
        let fit = min(1.2, 0.95 / max(reach, 0.64))
        Task { @MainActor in
            withAnimation(.easeInOut(duration: 0.75)) {
                cam.focus = 1
                cam.swap = 1
                // A new word: fit it. The same word with a bigger constellation (new links): zoom out if needed.
                if old?.node != new.node { cam.zoom = fit } else if reach > oldReach + 0.01 { cam.zoom = min(cam.zoom, fit) }
                (cam.px, cam.py, cam.pz) = (Double(p.x), Double(p.y), Double(p.z))
            } completion: {
                if shown == new { previous = nil; previousLayout = [:] }
            }
        }
    }

    /// Lays the focus out facing me: the word in the middle, its links on a ring (in roughly the
    /// directions they had), and each path running outward from the linked word it goes through.
    private func constellation(for focus: WordNetwork.Focus) -> [Int: SIMD3<Double>] {
        let cy = cos(cam.yaw), sy = sin(cam.yaw), cp = cos(cam.pitch), sp = sin(cam.pitch)
        /// Camera-plane coordinates → world direction (the inverse of the camera's turn).
        func world(_ x: Double, _ y: Double) -> SIMD3<Double> {
            let wy = y * cp
            let z1 = -y * sp
            return SIMD3(x * cy - z1 * sy, wy, x * sy + z1 * cy)
        }
        func screenAngle(_ i: Int) -> Double {
            let d = scene.positions[i] - scene.positions[focus.node]
            let x = Double(d.x), y = Double(d.y), z = Double(d.z)
            let x1 = x * cy + z * sy, z1 = -x * sy + z * cy
            return atan2(y * cp - z1 * sp, x1)
        }
        var layout: [Int: SIMD3<Double>] = [focus.node: .zero]
        // The ring in three sections, one per group (describe from the top, then phrases, then
        // actions, clockwise), with a gap between them; within a section, the directions they had.
        func rank(_ i: Int) -> Int { scene.network.group(of: i, in: focus)?.rawValue ?? 9 }
        let ring = focus.hops.filter { $0.value == 1 }.map(\.key)
            .sorted { (rank($0), screenAngle($0)) < (rank($1), screenAngle($1)) }
        let sections = Set(ring.map(rank)).count
        let slots = Double(max(ring.count + (sections > 1 ? sections : 0), 1))
        var angleOf: [Int: Double] = [:]
        var slot = 0
        var last: Int?
        for (k, node) in ring.enumerated() {
            if let last, last != rank(node), sections > 1 { slot += 1 }
            last = rank(node)
            let angle = .pi / 2 - 2 * .pi * Double(slot) / slots
            slot += 1
            let radius = k % 2 == 0 ? 0.5 : 0.64          // staggered, so neighbouring labels don't collide
            angleOf[node] = angle
            layout[node] = world(cos(angle) * radius, sin(angle) * radius)
        }
        // Further words on a path: outward from the linked word they lead through.
        var used: [Int: Int] = [:]
        for (node, hop) in focus.hops.sorted(by: { ($0.value, $0.key) < ($1.value, $1.key) }) where hop >= 2 {
            guard let through = focus.via[node], let base = angleOf[through] else { continue }
            let n = used[through * 16 + hop, default: 0]
            used[through * 16 + hop] = n + 1
            let angle = base + Double(n) * 0.28 * (n % 2 == 0 ? 1 : -1)
            let radius = 0.64 + 0.3 * Double(hop - 1)
            layout[node] = world(cos(angle) * radius, sin(angle) * radius)
        }
        return layout
    }

    /// The word under a tap: focused words win over the blurred ones behind them.
    private func nearest(to point: CGPoint, size: CGSize) -> Int? {
        let geometry = NetworkDrawing.Geometry(scene: scene, shown: shown, previous: previous, shownLayout: shownLayout,
                                               previousLayout: previousLayout, from: fromPositions, cam: cam, size: size)
        var best: (node: Int, d: CGFloat, member: Bool)?
        for i in scene.network.keys.indices where geometry.isVisible(i) {
            let p = geometry.projected[i]
            guard p.inFront else { continue }
            let member = geometry.weight[i] > 0.5
            guard member || scene.layout.covered[i] else { continue }
            let d = hypot(p.point.x - point.x, p.point.y - point.y)
            guard d < (member ? 30 : 20) else { continue }
            if let b = best {
                if b.member && !member { continue }
                if member == b.member && d >= b.d { continue }
            }
            best = (i, d, member)
        }
        return best?.node
    }
}

/// The drawing itself, animatable so focusing and turning glide.
struct NetworkDrawing: View, Animatable {
    let scene: NetworkScene
    let shown: WordNetwork.Focus?
    let previous: WordNetwork.Focus?
    let shownLayout: [Int: SIMD3<Double>]
    let previousLayout: [Int: SIMD3<Double>]
    let fromPositions: [SIMD3<Float>]
    let pulseNode: Int?
    var cam: CameraState

    nonisolated var animatableData: CameraState {
        get { cam }
        set { cam = newValue }
    }

    /// A link's look: colour from its group, style from its strength.
    struct LinkLook: Hashable {
        let group: LinkGroup
        let state: LinkState
    }

    /// Where every word is drawn this frame, and how much it belongs to the focus (0 = background).
    struct Geometry {
        let projected: [Camera.Projected]
        let weight: [Double]
        let scene: NetworkScene
        let size: CGSize

        init(scene: NetworkScene, shown: WordNetwork.Focus?, previous: WordNetwork.Focus?,
             shownLayout: [Int: SIMD3<Double>], previousLayout: [Int: SIMD3<Double>], from: [SIMD3<Float>],
             cam: CameraState, size: CGSize) {
            self.scene = scene
            self.size = size
            let camera = Camera(state: cam, size: size)
            let pivot = SIMD3(cam.px, cam.py, cam.pz)
            func world(_ p: SIMD3<Float>) -> SIMD3<Double> { SIMD3(Double(p.x), Double(p.y), Double(p.z)) }
            let target = scene.positions
            let t = Float(cam.morph)
            let positions = cam.morph < 1 && from.count == target.count
                ? zip(from, target).map { $0 + ($1 - $0) * t }
                : target
            let newCentre = shown.map { world(positions[$0.node]) }
            let oldCentre = previous.map { world(positions[$0.node]) }
            var projected: [Camera.Projected] = []
            var weight: [Double] = []
            projected.reserveCapacity(positions.count)
            weight.reserveCapacity(positions.count)
            for (i, position) in positions.enumerated() {
                let d = world(position) - pivot
                guard cam.focus > 0 else {
                    projected.append(camera.project(d))
                    weight.append(0)
                    continue
                }
                // Each word heads for a blend of: its place in the new focus, in the old one, or
                // (outside both) its own direction pushed out by a fixed gap.
                var target = SIMD3<Double>.zero
                var w = 0.0
                if let newCentre, let o = shownLayout[i] {
                    target += (newCentre + o - pivot) * cam.swap
                    w += cam.swap
                }
                if let oldCentre, let o = previousLayout[i] {
                    target += (oldCentre + o - pivot) * (1 - cam.swap)
                    w += 1 - cam.swap
                }
                w = min(1, w)
                if w < 1 {
                    let r = (d * d).sum().squareRoot()
                    let spread = r > 1e-6 ? d * ((r + 1.0) / r) : d
                    target += spread * (1 - w)
                }
                projected.append(camera.project(d + (target - d) * cam.focus))
                weight.append(w * cam.focus)
            }
            self.projected = projected
            self.weight = weight
        }

        func isVisible(_ i: Int) -> Bool { scene.visible[i] || weight[i] > 0.02 }
    }

    var body: some View {
        Canvas { context, size in
            let network = scene.network
            let g = Geometry(scene: scene, shown: shown, previous: previous, shownLayout: shownLayout,
                             previousLayout: previousLayout, from: fromPositions, cam: cam, size: size)
            let p = g.projected
            let zoomSize = CGFloat(min(2.2, max(0.8, cam.zoom.squareRoot())))

            // Background: everything outside the focus, batched by depth and state, blurred as focus grows.
            var links: [Int: [LinkLook: Path]] = [:]
            var dots: [Int: [Lit: Path]] = [:]
            var focusLinks: [LinkLook: Path] = [:]
            var pathLinks = Path()
            var pathLooks: [LinkLook: Path] = [:]
            let pathSet = shown?.pathLinks ?? []
            for (index, link) in network.links.enumerated() where g.isVisible(link.a) && g.isVisible(link.b) {
                let a = p[link.a], b = p[link.b]
                guard a.inFront, b.inFront else { continue }
                let look = LinkLook(group: link.group, state: scene.linkStates[index])
                if g.weight[link.a] > 0.5, g.weight[link.b] > 0.5 {
                    if pathSet.contains(index) {
                        pathLinks.addLines([a.point, b.point])
                        pathLooks[look, default: Path()].addLines([a.point, b.point])
                    } else {
                        focusLinks[look, default: Path()].addLines([a.point, b.point])
                    }
                } else if scene.layout.showLinks[index] {
                    links[Self.bucket((a.z + b.z) / 2), default: [:]][look, default: Path()].addLines([a.point, b.point])
                }
            }
            var members: [Int] = []
            var fadedDots = Path()
            for i in network.keys.indices where g.isVisible(i) && p[i].inFront {
                if g.weight[i] > 0.5 { members.append(i); continue }
                if !scene.layout.covered[i] {
                    let r = 1.4 * p[i].scale * zoomSize
                    fadedDots.addEllipse(in: CGRect(x: p[i].point.x - r, y: p[i].point.y - r, width: r * 2, height: r * 2))
                    continue
                }
                let base: CGFloat = scene.states[i] == .unseen ? 1.6 : 2.9
                let r = base * p[i].scale * zoomSize
                dots[Self.bucket(p[i].z), default: [:]][Lit(scene.states[i]), default: Path()]
                    .addEllipse(in: CGRect(x: p[i].point.x - r, y: p[i].point.y - r, width: r * 2, height: r * 2))
            }

            let blur = 3.5 * cam.focus
            let backOpacity = 1 - 0.68 * cam.focus
            // Zoomed out with nothing focused, the groups glow and the lines step back; zooming in
            // brings the lines back.
            let overview = Self.overview(cam, glows: !scene.glows.isEmpty)
            if overview > 0.01 {
                let camera = Camera(state: cam, size: size)
                let pivot = SIMD3(cam.px, cam.py, cam.pz)
                context.drawLayer { layer in
                    for glow in scene.glows {
                        let q = camera.project(SIMD3(Double(glow.centre.x), Double(glow.centre.y), Double(glow.centre.z)) - pivot)
                        guard q.inFront else { continue }
                        let r = CGFloat(glow.radius) * camera.unit * q.scale * 1.1
                        let colour = Color(hue: glow.hue, saturation: 0.6, brightness: 0.9)
                        layer.fill(Path(ellipseIn: CGRect(x: q.point.x - r, y: q.point.y - r, width: r * 2, height: r * 2)),
                                   with: .radialGradient(Gradient(colors: [colour.opacity(0.16 * overview), colour.opacity(0)]),
                                                         center: q.point, startRadius: 0, endRadius: r))
                    }
                }
            }
            context.drawLayer { layer in
                if blur > 0.2 { layer.addFilter(.blur(radius: blur)) }
                layer.opacity = backOpacity
                layer.fill(fadedDots, with: .color(.white.opacity(scene.arrangement == .opposites ? 0.05 : 0.1)))
                for bucket in 0..<3 {
                    let fade = [0.35, 0.65, 1.0][bucket]
                    for (look, path) in links[bucket] ?? [:] {
                        Self.stroke(path, look: look, in: &layer, opacity: fade * (1 - 0.8 * overview), focus: false)
                    }
                    for (lit, path) in dots[bucket] ?? [:] {
                        if lit == .ring {
                            layer.stroke(path, with: .color(lit.white.opacity(fade)), lineWidth: 1)
                        } else {
                            layer.fill(path, with: .color(lit.white.opacity(fade)))
                        }
                    }
                }
            }

            // The focus: its links, the paths from known words glowing, then its words on top.
            for (look, path) in focusLinks {
                Self.stroke(path, look: look, in: &context, opacity: 1, focus: true)
            }
            // A path from a word I know glows white underneath and keeps its group's colour on top.
            context.stroke(pathLinks, with: .color(.white.opacity(0.2)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            for (look, path) in pathLooks {
                context.stroke(path, with: .color(look.group.color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
            for i in members.sorted(by: { p[$0].z < p[$1].z }) {
                let selected = i == shown?.node
                let lit = Lit(scene.states[i])
                let r = (selected ? 7 : (lit == .faint ? 3.6 : 4.8)) * p[i].scale * zoomSize * 0.8
                let rect = CGRect(x: p[i].point.x - r, y: p[i].point.y - r, width: r * 2, height: r * 2)
                // A soft halo in the colour of its group shows at a glance what the word does here.
                if !selected, let shown, let group = network.group(of: i, in: shown) {
                    let halo = rect.insetBy(dx: -r * 0.9, dy: -r * 0.9)
                    context.fill(Path(ellipseIn: halo), with: .color(group.color.opacity(0.28)))
                }
                if lit == .ring {
                    context.fill(Path(ellipseIn: rect), with: .color(NetworkCanvas.space))
                    context.stroke(Path(ellipseIn: rect.insetBy(dx: 0.9, dy: 0.9)), with: .color(lit.white), lineWidth: 1.8)
                } else {
                    context.fill(Path(ellipseIn: rect), with: .color(lit.white))
                }
                if selected {
                    context.stroke(Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)), with: .color(.white.opacity(0.85)), lineWidth: 1.5)
                }
            }

            // Lighting up: a ring spreads from a word I just rated.
            if let node = pulseNode, cam.glow < 1 {
                let r = (8 + 40 * cam.glow) * p[node].scale
                context.stroke(Path(ellipseIn: CGRect(x: p[node].point.x - r, y: p[node].point.y - r, width: r * 2, height: r * 2)),
                               with: .color(.white.opacity(1 - cam.glow)), lineWidth: 3)
            }

            drawLabels(members: members, geometry: g, in: &context)
        }
    }

    /// The focus's words (the selection first), or with no focus the closest words I know;
    /// a label that would overlap one already drawn is skipped.
    private func drawLabels(members: [Int], geometry g: Geometry, in context: inout GraphicsContext) {
        let p = g.projected
        let focused = shown != nil && cam.focus > 0.3
        let candidates: [Int] = if focused {
            members.sorted { a, b in
                a == shown?.node || (b != shown?.node && p[a].z > p[b].z)
            }
        } else {
            scene.network.keys.indices
                .filter { g.isVisible($0) && scene.layout.covered[$0] && scene.states[$0] != .unseen && p[$0].inFront }
                .sorted { p[$0].z > p[$1].z }
                .prefix(30)
                .map { $0 }
        }
        // The flat views have room for more names: they read like a chart.
        let limit = focused ? 22 : (scene.arrangement == .meaning ? 8 : 16)
        var taken: [CGRect] = []
        // The meaning groups' names, over their glows, before any word.
        let overview = Self.overview(cam, glows: !scene.glows.isEmpty)
        if overview > 0.3 {
            let camera = Camera(state: cam, size: g.size)
            let pivot = SIMD3(cam.px, cam.py, cam.pz)
            for glow in scene.glows {
                let q = camera.project(SIMD3(Double(glow.centre.x), Double(glow.centre.y), Double(glow.centre.z)) - pivot)
                guard q.inFront else { continue }
                let colour = Color(hue: glow.hue, saturation: 0.35, brightness: 1)
                let resolved = context.resolve(Text(glow.name).font(.caption2.weight(.semibold))
                    .foregroundStyle(colour.opacity(min(1, (overview - 0.3) * 2))))
                let size = resolved.measure(in: CGSize(width: 220, height: 40))
                let rect = CGRect(x: q.point.x - size.width / 2, y: q.point.y - size.height / 2,
                                  width: size.width, height: size.height).insetBy(dx: -3, dy: -1)
                guard !taken.contains(where: { $0.intersects(rect) }) else { continue }
                taken.append(rect)
                context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(NetworkCanvas.space.opacity(0.55)))
                context.draw(resolved, at: q.point, anchor: .center)
            }
        }
        // The arrangement's captions (scale names, Negative / Positive, word types), fading with focus.
        if cam.focus < 0.95, cam.morph > 0.5 {
            let camera = Camera(state: cam, size: g.size)
            let pivot = SIMD3(cam.px, cam.py, cam.pz)
            let opacity = (1 - cam.focus) * min(1, (cam.morph - 0.5) * 2)
            for guide in scene.layout.guides {
                let q = camera.project(SIMD3(Double(guide.position.x), Double(guide.position.y), Double(guide.position.z)) - pivot)
                guard q.inFront else { continue }
                let text = Text(guide.heading ? guide.text.uppercased() : guide.text)
                    .font(guide.heading ? .caption.weight(.bold) : .caption2.weight(.semibold))
                    .foregroundStyle(Color(white: guide.heading || guide.word ? 0.85 : 0.55).opacity(opacity))
                let resolved = context.resolve(text)
                let size = resolved.measure(in: CGSize(width: 220, height: 40))
                let rect = CGRect(x: q.point.x - size.width / 2, y: q.point.y - size.height / 2,
                                  width: size.width, height: size.height).insetBy(dx: -2, dy: 0)
                guard !taken.contains(where: { $0.intersects(rect) }) else { continue }
                taken.append(rect)
                context.draw(resolved, at: q.point, anchor: .center)
            }
        }
        for node in candidates where taken.count < limit {
            let isSelected = node == shown?.node && focused
            let text = Text(scene.labels[node])
                .font(isSelected ? .subheadline.weight(.bold) : .caption2.weight(.medium))
                .foregroundStyle(scene.states[node] == .unseen ? Color(white: 0.7) : .white)
            let resolved = context.resolve(text)
            let size = resolved.measure(in: CGSize(width: 200, height: 40))
            let gap = (isSelected ? 12 : 7) * p[node].scale
            // Above the dot, or below it when that spot is taken (focus words only).
            let spots: [(CGPoint, UnitPoint)] = [
                (CGPoint(x: p[node].point.x, y: p[node].point.y - gap), .bottom),
                (CGPoint(x: p[node].point.x, y: p[node].point.y + gap), .top),
            ]
            for (k, (anchor, unit)) in spots.enumerated() where k == 0 || focused {
                let top = unit == .bottom ? anchor.y - size.height : anchor.y
                let rect = CGRect(x: anchor.x - size.width / 2, y: top, width: size.width, height: size.height)
                    .insetBy(dx: -3, dy: -1)
                guard isSelected || !taken.contains(where: { $0.intersects(rect) }) else { continue }
                taken.append(rect)
                context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(NetworkCanvas.space.opacity(0.7)))
                context.draw(resolved, at: anchor, anchor: unit)
                break
            }
        }
    }

    /// Strength as the line's style: solid and thick, thinner while growing, dashed when fading or
    /// new, hairline before both words are seen.
    static func style(_ state: LinkState, focus: Bool) -> StrokeStyle {
        let boost: CGFloat = focus ? 1.8 : 1
        return switch state {
        case .solid: StrokeStyle(lineWidth: 1.3 * boost)
        case .growing: StrokeStyle(lineWidth: 0.8 * boost)
        case .fading: StrokeStyle(lineWidth: 0.7 * boost, dash: [4, 3])
        case .new: StrokeStyle(lineWidth: 0.6 * boost, dash: [2, 3])
        case .unseen: StrokeStyle(lineWidth: 0.4 * boost, dash: [1, 3])
        }
    }

    private static func stroke(_ path: Path, look: LinkLook, in context: inout GraphicsContext, opacity: Double, focus: Bool) {
        let state = look.state
        let base = focus ? (state == .unseen ? 0.55 : 0.9) : (state == .unseen ? 0.2 : (state == .solid ? 0.55 : 0.38))
        context.stroke(path, with: .color(look.group.color.opacity(min(1, base * opacity))), style: style(state, focus: focus))
    }

    /// 1 when zoomed out with nothing focused (glows on, lines faint), 0 from zoom 1.7 or in focus.
    static func overview(_ cam: CameraState, glows: Bool) -> Double {
        guard glows else { return 0 }
        return (1 - cam.focus) * min(1, max(0, (1.7 - cam.zoom) / 0.7)) * cam.morph
    }

    private static func bucket(_ z: Double) -> Int { z < -0.3 ? 0 : (z < 0.3 ? 1 : 2) }
}

/// A short line in a link's colour (its group) and style (its strength), for legends and link rows.
struct LinkSwatch: View {
    let group: LinkGroup
    let state: LinkState
    /// Grey, to show only the style.
    var neutral = false

    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height / 2))
            path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            let style = NetworkDrawing.style(state, focus: true)
            let colour = neutral ? Color(white: 0.75) : group.color
            context.stroke(path, with: .color(colour.opacity(state == .unseen ? 0.6 : 1)), style: style)
        }
        .frame(width: 18, height: 6)
        .accessibilityHidden(true)
    }
}

extension LinkGroup {
    /// Bright enough on the dark network, and apart from the orange accent.
    var color: Color {
        switch self {
        case .describe: Color(red: 0x60 / 255, green: 0xA5 / 255, blue: 0xFA / 255)   // blue
        case .phrases: Color(red: 0xFB / 255, green: 0xBF / 255, blue: 0x24 / 255)    // amber
        case .actions: Color(red: 0x34 / 255, green: 0xD3 / 255, blue: 0x99 / 255)    // green
        case .memory: Color(red: 0xF4 / 255, green: 0x72 / 255, blue: 0xB6 / 255)     // pink
        }
    }
}

/// How a word shows how well I know it: bright when known, a ring while learning, dimmer when
/// fading, faint when not seen. Colour is left to the links.
enum Lit {
    case bright, dimmed, ring, faint

    init(_ state: MapState) {
        switch state {
        case .solid, .known, .likely: self = .bright
        case .fading: self = .dimmed
        case .notKnown: self = .ring
        case .unseen: self = .faint
        }
    }

    var white: Color {
        switch self {
        case .bright, .ring: Color(white: 0.96)
        case .dimmed: Color(white: 0.62)
        case .faint: Color(white: 0.4)
        }
    }
}

/// A word's dot outside the canvas (card, lists, legend), drawn like on the canvas.
struct KnowledgeDot: View {
    let state: MapState
    var size: CGFloat = 9

    var body: some View {
        let lit = Lit(state)
        Group {
            if lit == .ring {
                Circle().strokeBorder(lit.white, lineWidth: max(1.5, size / 5))
            } else {
                Circle().fill(lit.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
