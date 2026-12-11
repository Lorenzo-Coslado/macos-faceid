import SwiftUI

struct LockScreenDisplaysView: View {
    let displays: [FusionDisplay]
    @Binding var selection: String

    var body: some View {
        let choices = FusionDisplay.choices(in: displays)
        if choices.count > 1 {
            let current = FusionDisplay.selected(in: displays, preference: selection)
            let automatic = selection == FusionDisplay.automatic
            let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: min(choices.count, 3))

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L("set.lockscreen.display")).font(.system(size: 12, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button {
                        if !automatic { selection = FusionDisplay.automatic }
                    } label: {
                        HStack(spacing: 4) {
                            if automatic { Image(systemName: "checkmark") }
                            Text(L("set.lockscreen.display.auto"))
                        }
                        .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityAddTraits(automatic ? .isSelected : [])
                }
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(choices) { display in
                        let name = displayName(display, choices: choices)
                        Button {
                            if selection != display.id { selection = display.id }
                        } label: {
                            DisplayTile(name: name, builtIn: display.isBuiltIn, selected: current?.id == display.id)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(current?.id == display.id ? .isSelected : [])
                    }
                }
                if !selection.isEmpty && !automatic && selection != FusionDisplay.primary,
                   !choices.contains(where: { $0.id == selection }) {
                    Text(L("set.lockscreen.display.fallback"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func displayName(_ display: FusionDisplay, choices: [FusionDisplay]) -> String {
        if display.isBuiltIn { return L("set.lockscreen.display.builtin") }
        let external = choices.filter { !$0.isBuiltIn }
        guard external.count > 1, let index = external.firstIndex(of: display) else {
            return L("set.lockscreen.display.external")
        }
        return String(format: L("set.lockscreen.display.external.number"), index + 1)
    }
}

private struct DisplayTile: View {
    let name: String
    let builtIn: Bool
    let selected: Bool

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: builtIn ? "laptopcomputer" : "display")
                .font(.system(size: 31, weight: .light))
                .foregroundStyle(selected ? .primary : .secondary)
                .frame(width: 64, height: 40)
                .overlay(alignment: .top) {
                    if selected {
                        Capsule().fill(Brand.green).frame(width: 9, height: 2)
                            .padding(.top, builtIn ? 10 : 9)
                    }
                }
                .accessibilityHidden(true)
            Text(name)
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(.primary.opacity(selected ? 0.055 : 0.025), in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(selected ? Color.accentColor.opacity(0.8) : .primary.opacity(0.1))
                .allowsHitTesting(false)
        }
        .contentShape(RoundedRectangle(cornerRadius: 9))
    }
}
