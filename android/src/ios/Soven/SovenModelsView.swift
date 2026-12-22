//
//  SovenModelsView.swift
//  Soven
//
//  Settings › Models (0.1.41 "Choice"): the four slots as four rows, each saying which
//  provider and model holds it; a picker per slot, grouped Soven Cloud first and then
//  one group per provider of the person's own, each folded to eight rows with a "Show n
//  more" row and a search field once there is more than that (SovenPickerList); "Add a
//  provider" at the bottom. The "Use it for" card that follows a saved key lives here too.
//  Android: ui/models/ModelsScreen.kt and UseItForSheet.kt; desktop: client/ModelsPage.tsx.
//

import SwiftUI

// MARK: - The page

struct SovenModelsView: View {
    @State private var providers: [SovenSlotProvider] = []
    @State private var lines: [SovenSlot: String] = [:]
    @State private var videoOff = false
    @State private var chatChanged = false
    @State private var adding = false
    @State private var cloudOn = SovenCloud.modelsOn
    @State private var cloudRefused = false

    var body: some View {
        SovenPage(title: AppLocalized("Models")) {
            SovenCard {
                ForEach(Array(SovenSlot.allCases.enumerated()), id: \.element) { index, slot in
                    if index > 0 { SovenRowDivider() }
                    row(slot)
                }
            }
            if chatChanged {
                SovenCaption(text: AppLocalized("Applies to the main chat and to new chats; a side chat keeps its model."))
            }
            // The account's models as a source. Off, Soven Cloud leaves the pickers and the
            // automatic order; the sign-in stays. Not a delete: the Cloud instance is the account.
            if SovenCloud.isSignedIn {
                SovenCard {
                    SovenToggleRow(title: AppLocalized("Use Soven Cloud models"), isOn: Binding(
                        get: { cloudOn },
                        set: { on in
                            // Off is refused while the chat model is the account's and no model
                            // of one's own could take it: the switch stays on and the sentence
                            // under it says why. Otherwise the chat slot moves to the first own model.
                            let chatWasCloud = SovenModelSlots.chatProviderId() == SovenCloud.instance?.id
                            cloudRefused = !SovenCloud.setModelsOn(on)
                            if !on, !cloudRefused, chatWasCloud { chatChanged = true } // the chat slot moved: the note under the rows says so
                            reload()
                        }
                    ))
                    if cloudRefused {
                        Text(AppLocalized("Add a provider of your own first; with Soven Cloud off, nothing else could answer."))
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                    }
                }
                SovenCaption(text: cloudOn
                    ? "Soven Cloud"
                    : AppLocalized("Off: nothing runs on Soven Cloud unless you choose it yourself. You stay signed in for sync and your devices."))
            }
            SovenCard {
                SovenActionRow(title: AppLocalized("Add a provider"), titleColor: SovenTones.action, chevron: false) { adding = true }
            }
        }
        .task {
            reload()
            if SovenCloud.isSignedIn, await SovenRelayMenu.refresh() != nil { reload() }
        }
        .onReceive(NotificationCenter.default.publisher(for: SovenModelSlots.changed)) { _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: SovenMediaModels.changed)) { _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: .sessionModelBindingChanged)) { _ in reload() }
        .sheet(isPresented: $adding) {
            SovenOwnKeySheet { _ in reload() }
        }
    }

    @ViewBuilder
    private func row(_ slot: SovenSlot) -> some View {
        if slot == .hands {
            SovenSlotRow(slot: slot, value: AppLocalized("models.hands.not_on_iphone"), chevron: false)
                .opacity(0.55)
        } else {
            NavigationLink {
                SovenSlotPickerView(slot: slot) {
                    if slot == .chat { chatChanged = true }
                    reload()
                }
            } label: {
                SovenSlotRow(slot: slot, value: value(slot), chevron: true)
            }
            .buttonStyle(.plain)
        }
    }

    private func value(_ slot: SovenSlot) -> String {
        if slot == .video, videoOff { return AppLocalized("Off") }
        return lines[slot] ?? AppLocalized("No model yet")
    }

    private func reload() {
        cloudOn = SovenCloud.modelsOn
        let list = SovenModelSlots.providers()
        providers = list
        var next: [SovenSlot: String] = [:]
        for slot in SovenSlot.allCases {
            if let line = SovenModelSlots.line(slot, providers: list) { next[slot] = line }
        }
        lines = next
        videoOff = SovenMediaModels.videoChoice() == .off
    }
}

/// One slot's row: the title and what it does on the left, the provider and model on the right.
private struct SovenSlotRow: View {
    let slot: SovenSlot
    let value: String
    let chevron: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: slot.symbol)
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(slot.title)
                    .font(.body)
                    .foregroundStyle(.primary)
                Text(slot.subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
                .truncationMode(.middle)
                .layoutPriority(-1)
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}

// MARK: - The picker for one slot

/// The models that can hold `slot`: Soven Cloud's group first when signed in (the relay's
/// recommended one marked), then one group per provider of the person's own that covers the
/// slot. A group shows at most `SovenPickerList.fold` rows until its *Show n more* row is
/// tapped; once the groups together hold more than that, a search field under the Automatic
/// row filters every group live. A tap on a model sets the slot and goes back.
struct SovenSlotPickerView: View {
    let slot: SovenSlot
    var onPick: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var providers: [SovenSlotProvider] = []
    @State private var current: SovenSlotChoice?
    /// False while the slot follows the automatic order (no choice stored).
    @State private var chosen = true
    @State private var videoOff = false
    @State private var automaticLine: String?
    @State private var adding = false
    /// What the person typed in the search field.
    @State private var query = ""
    /// The groups whose *Show n more* row was tapped; kept while the picker is open.
    @State private var expanded: Set<String> = []
    /// Own providers the catalogue says could serve the slot but the iPhone cannot drive for it.
    @State private var notDriven: [String] = []

    private var able: [SovenSlotProvider] { providers.filter { $0.has(slot) } }
    /// Pictures and clips can go back to the automatic order; chat is the anchor.
    private var offersAutomatic: Bool { slot == .image || slot == .video }
    /// The query as the filter reads it; empty when there is none.
    private var needle: String { SovenPickerList.normalized(query) }
    /// The search field shows once the groups together hold more rows than one fold.
    private var offersSearch: Bool {
        SovenPickerList.offersSearch(total: able.reduce(0) { $0 + ordered($1).count })
    }
    /// The groups with something to show: all of them, or, with a query, those with a match.
    private var visible: [SovenSlotProvider] {
        needle.isEmpty ? able : able.filter { !rows($0).shown.isEmpty }
    }

    var body: some View {
        SovenPage(title: slot.title) {
            if offersAutomatic {
                SovenCard {
                    SovenChoiceRow(
                        title: AppLocalized("Automatic"),
                        subtitle: automaticLine.map { String(format: AppLocalized("Currently %@"), $0) } ?? (able.isEmpty ? emptyLine : nil),
                        selected: !chosen
                    ) { pickAutomatic() }
                    if slot == .video {
                        SovenRowDivider()
                        SovenChoiceRow(title: AppLocalized("Off"), subtitle: nil, selected: videoOff) { pickOff() }
                    }
                }
            } else if able.isEmpty {
                SovenCaption(text: emptyLine)
            }
            if offersSearch {
                SovenSearchField(text: $query, placeholder: AppLocalized("Search models"))
            }
            if !needle.isEmpty, visible.isEmpty {
                SovenCaption(text: AppLocalized("No model matches"))
            }
            ForEach(visible, id: \.id) { provider in
                let group = rows(provider)
                VStack(alignment: .leading, spacing: 6) {
                    Text(provider.label)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 32)
                    SovenModelList(
                        provider: provider, slot: slot, current: chosen ? current : nil,
                        models: group.shown, hidden: group.hidden,
                        onPick: { model in pick(provider, model) },
                        onMore: { expanded.insert(provider.id) }
                    )
                }
            }
            if needle.isEmpty, !notDriven.isEmpty {
                SovenCaption(text: String(format: notDrivenLine, notDriven.joined(separator: ", ")))
            }
            SovenCard {
                SovenActionRow(title: AppLocalized("Add a provider"), titleColor: SovenTones.action, chevron: false) { adding = true }
            }
        }
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: SovenMediaModels.changed)) { _ in reload() }
        .sheet(isPresented: $adding) {
            SovenOwnKeySheet { _ in reload() }
        }
    }

    /// A group's rows in the picker's order: the provider's default for the slot, the chosen
    /// model, then the rest as listed. Cloud without a menu on the phone: one row, the
    /// relay's own choice.
    private func ordered(_ provider: SovenSlotProvider) -> [String] {
        let list = provider.models(for: slot)
        if list.isEmpty, provider.isCloud { return [""] }
        let mine = chosen && current?.providerId == provider.id ? current?.model : nil
        return SovenPickerList.ordered(list, preferred: provider.defaultModel(for: slot), chosen: mine)
    }

    /// What a group shows right now: every match while a query is present, else the first
    /// fold with the count behind its *Show n more* row.
    private func rows(_ provider: SovenSlotProvider) -> (shown: [String], hidden: Int) {
        let all = ordered(provider)
        if !needle.isEmpty { return (SovenPickerList.filtered(all, names: provider.names, query: needle), 0) }
        return SovenPickerList.collapsed(all, expanded: expanded.contains(provider.id))
    }

    private var emptyLine: String {
        switch slot {
        case .chat, .hands: return AppLocalized("Sign in to Soven Cloud or add a provider")
        case .image, .video: return AppLocalized("Add a provider")
        }
    }

    /// The sentence naming the providers the iPhone cannot draw or film through (`%@`), and why.
    private var notDrivenLine: String {
        switch slot {
        case .video: return AppLocalized("Not set")
        default: return AppLocalized("Not offered here: %@. On the iPhone, pictures with a key of your own go through Alibaba Cloud Model Studio's image API; the desktop app also draws through providers that speak the OpenAI images API.")
        }
    }

    private func load() async {
        reload()
        // a Model Studio key is asked once which video models it has; the list grows when it answers
        if slot == .video {
            for inst in SovenImageGen.bailianInstances() where !SovenMediaModels.videoCheckIsFresh(for: inst) {
                _ = await SovenMediaModels.checkVideoModels(for: inst)
            }
            reload()
        }
    }

    private func reload() {
        let list = SovenModelSlots.providers()
        providers = list
        notDriven = SovenModelSlots.notDriven(for: slot)
        chosen = SovenModelSlots.hasChoice(slot)
        videoOff = slot == .video && SovenMediaModels.videoChoice() == .off
        automaticLine = offersAutomatic ? SovenModelSlots.automaticLine(slot, providers: list) : nil
        switch slot {
        case .chat: current = SovenModelSlots.chatChoice()
        case .hands: current = nil
        case .image: current = SovenModelSlots.imageValue(providers: list)
        case .video: current = SovenModelSlots.videoValue(providers: list)
        }
    }

    /// Forget the stored choice: the slot follows the order again, nothing else changes.
    private func pickAutomatic() {
        SovenModelSlots.clear(slot)
        onPick()
        dismiss()
    }

    /// No clips at all (video only); remembered, unlike "never chosen".
    private func pickOff() {
        SovenMediaModels.saveVideo(instanceId: nil, model: "")
        onPick()
        dismiss()
    }

    private func pick(_ provider: SovenSlotProvider, _ model: String) {
        if slot == .chat, !SovenModelSlots.useForChat(instanceId: provider.id, model: model) {
            // the relay's menu named a model the phone has no entry for yet: fetch the list, then set it
            Task {
                if let inst = ProviderConfigStore.shared.instance(for: provider.id) {
                    await ProviderConfigStore.shared.refreshModels(for: inst)
                }
                if SovenModelSlots.useForChat(instanceId: provider.id, model: model) {
                    onPick()
                    dismiss()
                }
            }
            return
        }
        if slot != .chat { SovenModelSlots.use(slot, providerId: provider.id, model: model) }
        onPick()
        dismiss()
    }
}

/// A row of a picker that is not a model: a title, what it means right now, a tick when selected.
private struct SovenChoiceRow: View {
    let title: String
    let subtitle: String?
    let selected: Bool
    let onPick: () -> Void

    var body: some View {
        Button(action: onPick) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(.primary)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                }
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(SovenTones.action)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // VoiceOver says "selected" for the chosen row instead of reading the tick's symbol name
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// The picker's search field: a magnifier, the text, a clear button while there is text.
private struct SovenSearchField: View {
    @Binding var text: String
    let placeholder: String

    var body: some View {
        SovenCard {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                TextField(placeholder, text: $text)
                    .font(.body)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(AppLocalized("Clear")))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
        }
    }
}

/// One provider's rows for a slot as the picker hands them over: the chosen one ticked, the
/// recommended one marked, and a *Show n more* row when `hidden` rows wait behind it.
private struct SovenModelList: View {
    let provider: SovenSlotProvider
    let slot: SovenSlot
    let current: SovenSlotChoice?
    let models: [String]
    let hidden: Int
    let onPick: (String) -> Void
    let onMore: () -> Void

    /// Whether `model` is the slot's current choice in this group (Cloud's one row is "").
    private func isChosen(_ model: String) -> Bool {
        current?.providerId == provider.id && (current?.model == model || (model.isEmpty && current?.model.isEmpty == true))
    }

    var body: some View {
        SovenCard {
            ForEach(Array(models.enumerated()), id: \.offset) { index, model in
                if index > 0 { SovenRowDivider() }
                Button { onPick(model) } label: {
                    HStack(spacing: 12) {
                        Text(model.isEmpty ? provider.label : model)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        if provider.isCloud, model == provider.defaults[slot.defaultsKey] ?? "" {
                            Text(AppLocalized("Recommended"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if isChosen(model) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(SovenTones.action)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen(model) ? [.isSelected] : [])
            }
            if hidden > 0 {
                if !models.isEmpty { SovenRowDivider() }
                SovenActionRow(title: String(format: AppLocalized("Show %lld more"), hidden), titleColor: SovenTones.action, chevron: false, action: onMore)
            }
        }
    }
}

// MARK: - "Use it for"

/// After a key was saved: which slots it takes over. Every slot the provider covers is
/// ticked; "Use it" switches the ticked ones to the provider's default model for each,
/// "Not now" changes nothing. Pictures and clips go through Model Studio's endpoints, so
/// only a key on a DashScope host offers those two; the screen is never offered on iPhone.
struct SovenUseItForView: View {
    let instance: ProviderInstance
    var onDone: () -> Void

    @State private var provider: SovenSlotProvider?
    @State private var on: Set<SovenSlot> = []

    /// True when the provider can hold at least one slot, so the card has something to ask.
    @MainActor
    static func worthAsking(_ inst: ProviderInstance) -> Bool {
        guard let p = SovenModelSlots.ownProvider(inst) else { return false }
        return offered.contains { p.has($0) }
    }

    private static let offered: [SovenSlot] = [.chat, .image, .video]

    private var slots: [SovenSlot] {
        guard let provider else { return [] }
        return Self.offered.filter { provider.has($0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(AppLocalized("Pick what this key should handle."))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 32)
                    .padding(.top, 8)
                SovenCard {
                    ForEach(Array(slots.enumerated()), id: \.element) { index, slot in
                        if index > 0 { SovenRowDivider() }
                        SovenToggleRow(title: slot.title, subtitle: provider?.defaultModel(for: slot), isOn: binding(slot))
                    }
                }
                VStack(spacing: 10) {
                    Button(action: useIt) {
                        Text(AppLocalized("Use it"))
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SovenTones.action)
                    .disabled(on.isEmpty)
                    Button(action: onDone) {
                        Text(AppLocalized("Not now"))
                            .font(.body)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                Text(AppLocalized("You can change this any time under Settings › Models."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 32)
            }
            .padding(.bottom, 24)
        }
        .background(SovenTones.canvas.ignoresSafeArea())
        .navigationTitle(AppLocalized("Use it for"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .onAppear {
            provider = SovenModelSlots.ownProvider(instance)
            on = Set(slots)
        }
    }

    private func binding(_ slot: SovenSlot) -> Binding<Bool> {
        Binding(
            get: { on.contains(slot) },
            set: { if $0 { on.insert(slot) } else { on.remove(slot) } }
        )
    }

    private func useIt() {
        guard let provider else { onDone(); return }
        for slot in slots where on.contains(slot) {
            guard let model = provider.defaultModel(for: slot) else { continue }
            SovenModelSlots.use(slot, providerId: provider.id, model: model)
        }
        onDone()
    }
}
