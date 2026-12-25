import SnugbarCore
import SwiftUI

/// What keeps the Mac awake by itself.
struct AwakeRuleSection: View {
    let store: ConfigStore
    let awake: KeepAwake
    @State private var isChoosingApp = false
    /// The one that shows its settings.
    @State private var opened: UUID?

    init(store: ConfigStore, awake: KeepAwake, opened: UUID? = nil) {
        self.store = store
        self.awake = awake
        _opened = State(initialValue: opened)
    }

    private var rules: [AwakeRule] { store.settings.awake.rules }

    var body: some View {
        Section {
            if rules.isEmpty {
                Text(Strings.awakeNoRules).foregroundStyle(Theme.Palette.onWindowMuted)
            }
            ForEach(rules) { rule in
                AwakeRuleRow(
                    rule: rule, fits: awake.rule?.id == rule.id,
                    isOpen: Binding(
                        get: { opened == rule.id }, set: { opened = $0 ? rule.id : nil }),
                    change: { change(rule.id, $0) },
                    remove: { store.edit { $0.settings.awake.rules.removeAll { $0.id == rule.id } } })
            }
            Menu(Strings.awakeAddRule) {
                ForEach(AwakeRule.Kind.allCases, id: \.self) { kind in offer(kind) }
            }
            .fixedSize()
        } header: {
            Text(Strings.awakeRules)
        } footer: {
            FormNote(Strings.awakeRulesFooter)
        }
        .sheet(isPresented: $isChoosingApp) {
            AppPicker { app in
                add(AwakeRule(.app, app: LinkedApp(bundleID: app.bundleID, name: app.name)))
            }
        }
    }

    @ViewBuilder private func offer(_ kind: AwakeRule.Kind) -> some View {
        switch kind {
        case .app: Button(Strings.awakeRuleApp) { isChoosingApp = true }
        case .drive:
            Menu(Strings.title(of: kind)) {
                let drives = AwakeWatcher.drives()
                if drives.isEmpty { Text(Strings.awakeNoDrives) }
                ForEach(drives) { drive in Button(drive.name) { add(AwakeRule(.drive, drive: drive)) } }
            }
        case .screen, .charger, .processor, .schedule:
            Button(Strings.title(of: kind)) { add(AwakeRule(kind)) }
        }
    }

    private func add(_ rule: AwakeRule) {
        store.edit { $0.settings.awake.rules.append(rule) }
        opened = rule.id
    }

    private func change(_ id: UUID, _ edit: @escaping (inout AwakeRule) -> Void) {
        store.edit {
            guard let place = $0.settings.awake.rules.firstIndex(where: { $0.id == id }) else { return }
            edit(&$0.settings.awake.rules[place])
        }
    }
}

private struct AwakeRuleRow: View {
    let rule: AwakeRule
    let fits: Bool
    @Binding var isOpen: Bool
    let change: (@escaping (inout AwakeRule) -> Void) -> Void
    let remove: () -> Void

    @ViewBuilder var body: some View {
        header
        if isOpen {
            details
            if rule.kind != .charger {
                SettingSwitch(title: Strings.awakeNeedsCharger, isOn: binding(\.needsCharger))
            }
            HStack {
                Spacer()
                Button(Strings.remove, role: .destructive, action: remove)
            }
        }
    }

    private var header: some View {
        HStack(spacing: Theme.Space.medium) {
            Button {
                isOpen.toggle()
            } label: {
                HStack(spacing: Theme.Space.medium) {
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                        .font(Theme.Typeface.note).foregroundStyle(Theme.Palette.onWindowMuted)
                        .frame(width: Theme.Space.medium)
                    icon.frame(width: Theme.Size.rowIcon, height: Theme.Size.rowIcon)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Strings.title(of: rule))
                        if fits {
                            Text(Strings.awakeFitsNow).font(.subheadline)
                                .foregroundStyle(Theme.Palette.onWindowMuted)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Strings.title(of: rule))
            .accessibilityValue(isOpen ? Strings.awakeShown : Strings.awakeHidden)
            Toggle(Strings.title(of: rule), isOn: binding(\.isOn))
                .labelsHidden().toggleStyle(.switch).tint(Theme.Palette.switchOn)
        }
    }

    @ViewBuilder private var icon: some View {
        if let app = rule.app {
            AppIcon(bundleID: app.bundleID, size: Theme.Size.rowIcon)
        } else {
            Image(systemName: rule.kind.symbol)
        }
    }

    @ViewBuilder private var details: some View {
        switch rule.kind {
        case .app: SettingSwitch(title: Strings.awakeOnlyInFront, isOn: binding(\.onlyInFront))
        case .processor:
            SettingChoice(
                title: Strings.awakeLoad, note: Strings.awakeLoadNote, values: AwakeRule.loads,
                isMenu: true, selection: binding(\.load)
            ) {
                Text(Strings.percent($0))
            }
        case .schedule:
            TimePlanRows(rule: rule, change: change)
        case .screen, .charger, .drive: EmptyView()
        }
    }

    private func binding<Value>(_ path: WritableKeyPath<AwakeRule, Value>) -> Binding<Value> {
        Binding(get: { rule[keyPath: path] }, set: { value in change { $0[keyPath: path] = value } })
    }
}

extension AwakeRule.Kind {
    var symbol: String {
        switch self {
        case .app: "app"
        case .screen: "display"
        case .charger: "powerplug"
        case .drive: "externaldrive"
        case .processor: "cpu"
        case .schedule: "calendar"
        }
    }
}

/// Days, and from when to when. Rows of a form.
struct TimePlanRows: View {
    let rule: AwakeRule
    let change: (@escaping (inout AwakeRule) -> Void) -> Void

    @ViewBuilder var body: some View {
        LabeledContent(Strings.awakeDays) {
            HStack(spacing: Theme.Space.small / 2) { ForEach(Strings.ordered(), id: \.self, content: day) }
        }
        time(Strings.awakeFrom, \.from)
        time(Strings.awakeTo, \.to)
    }

    private func day(_ day: Int) -> some View {
        let isOn = rule.days.contains(day)
        return Button {
            change { if isOn { $0.days.remove(day) } else { $0.days.insert(day) } }
        } label: {
            Text(Calendar.current.veryShortWeekdaySymbols[day - 1])
                .font(Theme.Typeface.note)
                .frame(width: Theme.Size.dayButton, height: Theme.Size.dayButton)
                .foregroundStyle(isOn ? Theme.Palette.onEmphasis : Theme.Palette.onWindow)
                .background(isOn ? Theme.Palette.emphasis : Theme.Palette.control, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func time(_ title: String, _ path: WritableKeyPath<AwakeRule, Int>) -> some View {
        DatePicker(
            title,
            selection: Binding(
                get: { Strings.date(rule[keyPath: path]) },
                set: { date in
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                    let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
                    change { $0[keyPath: path] = minutes }
                }), displayedComponents: .hourAndMinute)
    }
}
