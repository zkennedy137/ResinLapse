import SwiftUI

/// First screen: where is the computer running ResinLapse?
struct ConnectView: View {
    @EnvironmentObject private var model: AppModel
    @State private var address = ""
    @State private var connecting = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("192.168.1.20:8080", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit(connect)
                } header: {
                    Text("Computer address")
                } footer: {
                    Text("The IP address or name of the computer running ResinLapse. The port is 8080 unless you changed it.")
                }

                Section {
                    Button(action: connect) {
                        HStack {
                            Text(connecting ? "Connecting…" : "Connect")
                            if connecting {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(connecting || address.trimmingCharacters(in: .whitespaces).isEmpty)
                } footer: {
                    if let error {
                        Text(error).foregroundStyle(.red)
                    }
                }

                Section("On the computer") {
                    Label("Open ResinLapse and go to Settings", systemImage: "1.circle")
                    Label("Turn on “Enable web UI”", systemImage: "2.circle")
                    Label("Turn on “Allow other devices on my network to connect”", systemImage: "3.circle")
                    Label("Keep this iPhone on the same Wi-Fi network", systemImage: "4.circle")
                }
                .font(.subheadline)
            }
            .navigationTitle("ResinLapse")
        }
    }

    private func connect() {
        guard !connecting else { return }
        connecting = true
        error = nil
        Task {
            error = await model.connect(address: address)
            connecting = false
        }
    }
}
