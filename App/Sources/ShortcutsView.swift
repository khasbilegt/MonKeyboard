import SwiftUI

/// Text shortcuts, same semantics as iOS Text Replacement: type the trigger,
/// press space, get the expansion.
struct ShortcutsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var trigger = ""
    @State private var expansion = ""

    var body: some View {
        List {
            Section {
                TextField("Товчлол (жиш: бб)", text: $trigger)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                TextField("Бүтэн бичвэр (жиш: Баярлалаа)", text: $expansion)
                    .autocorrectionDisabled()
                Button("Нэмэх", action: add)
                    .disabled(
                        trigger.trimmingCharacters(in: .whitespaces).isEmpty
                            || expansion.trimmingCharacters(in: .whitespaces).isEmpty
                    )
            } footer: {
                Text("Товчлолоо бичээд зай дарахад бүтэн бичвэрээр солигдоно.")
            }

            Section {
                ForEach(model.shortcuts, id: \.trigger) { shortcut in
                    HStack {
                        Text(shortcut.trigger)
                            .fontWeight(.medium)
                        Image(systemName: "arrow.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(shortcut.expansion)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .onDelete { indices in
                    for index in indices { model.removeShortcut(model.shortcuts[index].trigger) }
                }
            }
        }
        .navigationTitle("Товчлолууд")
    }

    private func add() {
        model.setShortcut(trigger: trigger, expansion: expansion)
        trigger = ""
        expansion = ""
    }
}
