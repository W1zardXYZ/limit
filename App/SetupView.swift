import SwiftUI

/// How to connect the Shortcuts automations.
struct SetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        Text("Shortcuts tells Limit when you open an app. If the app is closed for now, Limit comes to the front.")
                    }
                    Section("When an app opens") {
                        step(1, "In Shortcuts, open Automation and add a new one.")
                        step(2, "Choose App, pick one app, and keep “Is Opened” on.")
                        step(3, "Choose “Run Immediately”.")
                        step(4, "Add the action “Guard App” from Limit and pick the same app.")
                    }
                    Section {
                        step(5, "Add a second automation for “Is Closed” with the action “App Was Closed”.")
                    } header: { Text("When it closes") } footer: {
                        Text("Repeat for each app. Without the second automation, every visit counts as at most 10 minutes.")
                    }
                    Button("Open Shortcuts") { openURL(URL(string: "shortcuts://")!) }
                }
                .listRowBackground(Color.card)
            }
            .themedList()
            .navigationTitle("Connect your apps").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        Label { Text(text) } icon: { Text("\(number)").font(.system(.title3, design: .rounded, weight: .bold)).foregroundStyle(.sage) }
    }
}
