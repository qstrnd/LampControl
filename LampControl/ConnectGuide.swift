import SwiftUI

/// Explains to people without technical knowledge how to get their lamps' keys. The same steps are in docs/connect.md.
struct ConnectGuide: View {
    private static let website = URL(string: "https://platform.tuya.com")!

    /// Instructions for AI assistants, from docs/connect-with-ai.md.
    static let assistantInstructions = Bundle.main.url(forResource: "connect-with-ai", withExtension: "md")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    private static let steps: [(title: String, text: LocalizedStringKey)] = [
        ("Create a Free Account",
         "On a computer, open **platform.tuya.com** and sign up. If it asks for an account type, skip that."),
        ("Create a Project",
         "Click **Cloud**, then **Create Cloud Project**. Any name is fine. Choose **Smart Home** twice, and the data center for your region (Central Europe for most of Europe). On the next page, click **Authorize**."),
        ("Link Smart Life",
         "In the project, open **Devices**, then **Link App Account**, then **Add App Account**. In Smart Life on your phone, tap **Me**, then the scan button at the top, and scan the code. If you're asked, choose **Automatic** and **Read Only**."),
        ("Copy the Device ID",
         "Your lamps are now in the list on the website. Copy the **Device ID** of one lamp. If the list is empty, create a project with another data center."),
        ("Find the Key",
         "Click **Cloud**, then **API Explorer**, **Device Management** and **Query Device Details**. Paste the device ID and click **Submit Request**. The key is the 16 characters after **local_key**."),
        ("Add the Lamp",
         "Here in the app, go back and tap **Add One Lamp by Hand**. Enter a name, the key and the device ID. The app finds the lamp by itself. Repeat steps 4 to 6 for every lamp."),
    ]

    var body: some View {
        List {
            Section {
                Text("Every lamp has a secret key. You look it up once on the website of Tuya, the company behind Smart Life. Your lamps must already work in the Smart Life app.")
            }
            Section {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(step.title).font(.headline)
                            Text(step.text).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "\(index + 1).circle.fill").foregroundStyle(.tint)
                    }
                    .accessibilityElement(children: .combine)
                }
                ShareLink("Send the Website to a Computer", item: Self.website)
            } footer: {
                Text("Keep the keys to yourself: anyone in your Wi-Fi who has a key can control that lamp. The names of buttons on the website may change.")
            }
            if let instructions = Self.assistantInstructions {
                Section {
                    ShareLink("Share Instructions for an AI", item: instructions)
                } header: {
                    Text("Many Lamps, or Stuck?")
                } footer: {
                    Text("Give these instructions to Claude or a similar assistant, and it guides you step by step. Don't send it your keys.")
                }
            }
            Section {
                Text("Lamp Control is an independent app. It is not made, supported or approved by Tuya or Smart Life.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("How to Connect")
        .navigationBarTitleDisplayMode(.inline)
    }
}
