import SwiftUI
import Muse360Core

struct OnboardingView: View {
    @Environment(AppState.self) private var appState
    @State private var serverUrl = ""
    @State private var username = ""
    @State private var password = ""
    @State private var pairingCode = ""
    @State private var usePairingCode = false
    @State private var showQRScanner = false
    @State private var discovered: ServerDiscoveryInfo?
    @State private var probing = false

    var body: some View {
        NavigationStack {
            ZStack {
                MuseTheme.bgBase.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 24) {
                        VStack(spacing: 10) {
                            ZStack {
                                Circle()
                                    .fill(MuseTheme.spectrumGradient)
                                    .frame(width: 72, height: 72)
                                Image(systemName: "film.stack.fill")
                                    .font(.system(size: 32, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            Text("muse 360")
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                            Text("Movies, TV, Downloads, Calendar & Requests")
                                .font(.subheadline)
                                .foregroundStyle(MuseTheme.textSecondary)
                        }
                        .padding(.top, 28)

                        VStack(alignment: .leading, spacing: 14) {
                            Text("Server Address")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(MuseTheme.textSecondary)

                            HStack(spacing: 8) {
                                TextField("http://192.168.1.50:4000 or https://muse.example.com", text: $serverUrl)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .keyboardType(.URL)
                                    .padding(12)
                                    .background(MuseTheme.elevated, in: RoundedRectangle(cornerRadius: 12))

                                Button {
                                    Task { await probeServer() }
                                } label: {
                                    if probing {
                                        ProgressView().frame(width: 24, height: 24)
                                    } else {
                                        Image(systemName: "antenna.radiowaves.left.and.right")
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(MuseTheme.tvIndigo)
                                .disabled(serverUrl.trimmingCharacters(in: .whitespaces).isEmpty || probing)
                            }

                            if let discovered {
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark.seal.fill")
                                        .foregroundStyle(MuseTheme.success)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(discovered.serverName) · v\(discovered.version)")
                                            .font(.footnote.weight(.semibold))
                                        if discovered.imageCdn?.enabled == true {
                                            Text("Cloudflare R2 Edge 2.0 WebP enabled")
                                                .font(.caption2)
                                                .foregroundStyle(MuseTheme.moviesCyan)
                                        }
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(MuseTheme.success.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                            }

                            Picker("Sign-in mode", selection: $usePairingCode) {
                                Text("Password").tag(false)
                                Text("Pairing Code").tag(true)
                            }
                            .pickerStyle(.segmented)

                            if usePairingCode {
                                HStack(spacing: 8) {
                                    TextField("8-character pairing code", text: $pairingCode)
                                        .textInputAutocapitalization(.characters)
                                        .autocorrectionDisabled()
                                        .padding(12)
                                        .background(MuseTheme.elevated, in: RoundedRectangle(cornerRadius: 12))

                                    Button {
                                        showQRScanner = true
                                    } label: {
                                        Image(systemName: "qrcode.viewfinder")
                                            .font(.title3)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(MuseTheme.moviesCyan)
                                }
                            } else {
                                TextField("Username", text: $username)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(12)
                                    .background(MuseTheme.elevated, in: RoundedRectangle(cornerRadius: 12))

                                SecureField("Password", text: $password)
                                    .padding(12)
                                    .background(MuseTheme.elevated, in: RoundedRectangle(cornerRadius: 12))
                            }

                            Button {
                                Task {
                                    if usePairingCode {
                                        await appState.redeemPairing(serverUrl: serverUrl, code: pairingCode)
                                    } else {
                                        await appState.signIn(serverUrl: serverUrl, username: username, password: password)
                                    }
                                }
                            } label: {
                                HStack {
                                    Spacer()
                                    if appState.isLoading {
                                        ProgressView().tint(.black)
                                    } else {
                                        Text(usePairingCode ? "Pair Device" : "Connect to Muse 360")
                                            .font(.headline)
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 14)
                                .background(MuseTheme.spectrumGradient, in: RoundedRectangle(cornerRadius: 14))
                                .foregroundStyle(.white)
                            }
                            .disabled(serverUrl.trimmingCharacters(in: .whitespaces).isEmpty || appState.isLoading)
                        }
                        .padding(18)
                        .background(MuseTheme.surface, in: RoundedRectangle(cornerRadius: 20))
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(MuseTheme.stroke))

                        if let toast = appState.toastMessage {
                            Text(toast)
                                .font(.footnote)
                                .foregroundStyle(MuseTheme.danger)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(20)
                }
            }
            .onAppear {
                if let s = appState.pendingPairingServer { serverUrl = s }
                if let c = appState.pendingPairingCode {
                    pairingCode = c
                    usePairingCode = true
                }
            }
            .sheet(isPresented: $showQRScanner) {
                QRScannerSheet { payload in
                    serverUrl = payload.serverUrl
                    pairingCode = payload.code
                    usePairingCode = true
                    Task {
                        await appState.redeemPairing(serverUrl: payload.serverUrl, code: payload.code)
                    }
                }
            }
        }
    }

    private func probeServer() async {
        probing = true
        defer { probing = false }
        do {
            discovered = try await appState.api.discoverServer(at: serverUrl)
        } catch {
            appState.showToast(error.localizedDescription)
        }
    }
}
