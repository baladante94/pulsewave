import SwiftUI

/// SwiftUI's own menu picker stops every TimelineView in the app while it is open, so the looks and the border would freeze.
/// A plain pop-up button keeps them moving.
struct MenuPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    /// nil draws a divider.
    let options: [(name: String, value: Value)?]

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
            PopUpButton(title: title, selection: $selection, options: options)
                .fixedSize()
        }
    }
}

private struct PopUpButton<Value: Hashable>: NSViewRepresentable {
    let title: String
    @Binding var selection: Value
    let options: [(name: String, value: Value)?]

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.target = context.coordinator
        button.action = #selector(Coordinator.choose(_:))
        button.setAccessibilityLabel(title)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        let names = options.map { $0?.name ?? "" }
        if button.itemArray.map(\.title) != names {
            button.menu?.items = options.map { option in
                option.map { NSMenuItem(title: $0.name, action: nil, keyEquivalent: "") } ?? .separator()
            }
        }
        button.selectItem(at: options.firstIndex { $0?.value == selection } ?? -1)
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: PopUpButton

        init(_ parent: PopUpButton) { self.parent = parent }

        @objc func choose(_ button: NSPopUpButton) {
            guard parent.options.indices.contains(button.indexOfSelectedItem),
                  let option = parent.options[button.indexOfSelectedItem] else { return }
            parent.selection = option.value
        }
    }
}
