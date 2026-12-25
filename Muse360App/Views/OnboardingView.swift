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

    private var canSubmit: Bool {
        !serverUrl.trimmingCharacters(in: .whitespaces).isEmpty && !appState.isLoading
    }

    var body: some View {
        NavigationStack {
            ZStack {
                MuseAmbientBackdrop(intensity: 1.25)
                ScrollView {
                    VStack(spacing: 28) {
                        VStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(MuseTheme.tvIndigo.opacity(0.24))
                                    .frame(width: 118, height: 118)
                                    .blur(radius: 26)
                                MuseLogoMark(size: 84, showTile: true)
                            }

                            VStack(spacing: 6) {
                                HStack(spacing: 5) {
                                    Text("muse")
                                        .font(.system(size: 32, weight: .bold, design: .rounded))
                                        .foregroundStyle(MuseTheme.textPrimary)
                                    Text("360")
                                        .font(.system(size: 32, weight: .heavy, design: .rounded))
                                        .foregroundStyle(MuseTheme.spectrumGradient)
                                }
                                Text("Movies, TV, Downloads, Calendar & Requests")
                                    .font(.subheadline)
                                    .foregroundStyle(MuseTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .padding(.top, 24)

                        VStack(alignment: .leading, spacing: 16) {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("Server Address", systemImage: "server.rack")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(MuseTheme.textSecondary)

                                HStack(spacing: 8) {
                                    TextField(
                                        text: $serverUrl,
                                        prompt: Text(verbatim: "http://192.168.1.50:4000").foregroundStyle(MuseTheme.textSecondary.opacity(0.65))
                                    ) {
                                        EmptyView()
                                    }
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .keyboardType(.URL)
                                        .padding(.horizontal, 14)
                                        .frame(height: 46)
                                        .background(MuseTheme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .stroke(MuseTheme.stroke, lineWidth: 1)
                                        )

                                    Button {
                                        Task { await probeServer() }
                                    } label: {
                                        Group {
                                            if probing {
                                                ProgressView().tint(.white)
                                            } else {
                                                Image(systemName: "antenna.radiowaves.left.and.right")
                                                    .font(.system(size: 17, weight: .semibold))
                                            }
                                        }
                                        .frame(width: 46, height: 46)
                                        .background(MuseTheme.tvIndigo.opacity(0.24), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .stroke(MuseTheme.tvIndigo.opacity(0.5), lineWidth: 1)
                                        )
                                        .foregroundStyle(MuseTheme.moviesCyan)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(serverUrl.trimmingCharacters(in: .whitespaces).isEmpty || probing)
                                    .accessibilityLabel("Probe Server")
                                }
                            }

                            if let discovered {
                                HStack(spacing: 10) {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.title3)
                                        .foregroundStyle(MuseTheme.success)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(discovered.serverName) · v\(discovered.version)")
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(MuseTheme.textPrimary)
                                        if discovered.imageCdn?.enabled == true {
                                            Text("Cloudflare R2 Edge 2.0 WebP enabled")
                                                .font(.caption2)
                                                .foregroundStyle(MuseTheme.moviesCyan)
                                        }
                                    }
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(MuseTheme.success.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(MuseTheme.success.opacity(0.32), lineWidth: 1)
                                )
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
                                        .font(.body.monospaced())
                                        .padding(.horizontal, 14)
                                        .frame(height: 46)
                                        .background(MuseTheme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .stroke(MuseTheme.stroke, lineWidth: 1)
                                        )

                                    Button {
                                        showQRScanner = true
                                    } label: {
                                        Image(systemName: "qrcode.viewfinder")
                                            .font(.title3.weight(.semibold))
                                            .frame(width: 46, height: 46)
                                            .background(MuseTheme.moviesCyan.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .stroke(MuseTheme.moviesCyan.opacity(0.45), lineWidth: 1)
                                            )
                                            .foregroundStyle(MuseTheme.moviesCyan)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Scan Pairing QR Code")
                                }
                            } else {
                                VStack(spacing: 10) {
                                    TextField("Username", text: $username)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .textContentType(.username)
                                        .padding(.horizontal, 14)
                                        .frame(height: 46)
                                        .background(MuseTheme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .stroke(MuseTheme.stroke, lineWidth: 1)
                                        )

                                    SecureField("Password", text: $password)
                                        .textContentType(.password)
                                        .padding(.horizontal, 14)
                                        .frame(height: 46)
                                        .background(MuseTheme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .stroke(MuseTheme.stroke, lineWidth: 1)
                                        )
                                }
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
                                HStack(spacing: 8) {
                                    Spacer()
                                    if appState.isLoading {
                                        ProgressView().tint(.white)
                                    } else {
                                        Image(systemName: usePairingCode ? "qrcode" : "arrow.right.circle.fill")
                                            .font(.headline)
                                        Text(usePairingCode ? "Pair Device" : "Connect to Muse 360")
                                            .font(.headline)
                                    }
                                    Spacer()
                                }
                                .frame(height: 50)
                                .background(MuseTheme.spectrumGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(Color.white.opacity(0.24), lineWidth: 1)
                                )
                                .foregroundStyle(.white)
                                .shadow(color: MuseTheme.tvIndigo.opacity(canSubmit ? 0.38 : 0), radius: 14, y: 6)
                                .opacity(canSubmit ? 1 : 0.48)
                            }
                            .buttonStyle(.plain)
                            .disabled(!canSubmit)
                        }
                        .padding(20)
                        .museCard(cornerRadius: 22)

                        if let toast = appState.toastMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                Text(toast)
                            }
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(MuseTheme.danger)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(MuseTheme.danger.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(MuseTheme.danger.opacity(0.32), lineWidth: 1)
                            )
                        }

                        HStack(spacing: 16) {
                            Label("LAN & HTTPS", systemImage: "lock.shield")
                            Label("Live Activities", systemImage: "bolt.horizontal.fill")
                            Label("Home Widgets", systemImage: "square.grid.2x2")
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(MuseTheme.textSecondary.opacity(0.85))
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: 460)
                    .frame(maxWidth: .infinity)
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
                        await appState.redeemPairing(serverUrl: payload.serverUrl, code: payload.code, pin: payload.pin)
                    }
                }
            }
        }
    }

    private func probeServer() async {
        probing = true
        defer { probing = false }
        do {
            discovered = try await appState.connection.discover(at: serverUrl)
        } catch {
            appState.showToast(error.localizedDescription)
        }
    }
}
