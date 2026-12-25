import CoreImage.CIFilterBuiltins
import Muse360Core
import SwiftUI

/// Signing in without a password: the address of the server once, then a code to approve on a phone or computer.
struct SignInView: View {
    @Environment(TVState.self) private var state
    @AppStorage("muse.serverAddress") private var address = ""
    @State private var code: DeviceCode?
    @State private var problem: String?
    @State private var asking = false

    var body: some View {
        ZStack {
            MuseAmbientBackdrop()
            if let code {
                CodeView(address: address, code: code, again: ask, back: { self.code = nil })
            } else {
                VStack(alignment: .leading, spacing: 36) {
                    Muse360Lockup(markSize: 76, fontSize: 52)
                    Text("Where is your Muse server?").font(.system(size: 64, weight: .bold).width(.expanded))
                    Text("Type the address you use to open Muse in a browser at home.")
                        .foregroundStyle(MuseTheme.textSecondary)
                    TextField("muse.local:4000", text: $address)
                        .keyboardType(.URL).textContentType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .onSubmit(ask)
                    HStack(spacing: 32) {
                        Button(asking ? "Looking for it" : "Continue", action: ask).disabled(asking || address.trimmingCharacters(in: .whitespaces).isEmpty)
                        if let said = problem ?? state.notice { Text(said).foregroundStyle(MuseTheme.warning) }
                    }
                }
                .frame(maxWidth: 1100, alignment: .leading)
            }
        }
    }

    /// At the address as typed, then at the port Muse uses unless told otherwise: a colon is hard to find on a TV keyboard.
    private func start() async throws -> DeviceCode {
        let connection = state.client.connection
        do { return try await connection.startDeviceSignIn(serverUrl: address, device: state.device) } catch {
            guard var parts = URLComponents(string: MuseConnection.normalizeBaseUrl(address)), parts.port == nil, parts.host != nil else { throw error }
            parts.port = 4000
            guard let other = parts.string, let code = try? await connection.startDeviceSignIn(serverUrl: other, device: state.device) else { throw error }
            address = other
            return code
        }
    }

    private func ask() {
        guard !asking, !address.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        asking = true
        problem = nil
        Task {
            defer { asking = false }
            do {
                code = try await start()
            } catch let error as Muse360APIError where error.statusCode == 429 {
                problem = "Too many tries. Wait a minute, then continue."
            } catch {
                code = nil
                problem = "No Muse server answers there. Check the address and that the server is running."
            }
        }
    }
}

private struct CodeView: View {
    let address: String
    let code: DeviceCode
    let again: () -> Void
    let back: () -> Void
    @Environment(TVState.self) private var state
    @State private var over = false

    private var link: String { MuseConnection.normalizeBaseUrl(address) + code.approvePath }

    var body: some View {
        HStack(alignment: .center, spacing: 120) {
            VStack(alignment: .leading, spacing: 32) {
                Text(over ? "This code has ended" : "Approve this Apple TV").font(.system(size: 64, weight: .bold).width(.expanded))
                if over {
                    Text("Nobody approved it in time, or it was turned down.").foregroundStyle(MuseTheme.textSecondary)
                } else {
                    Text(code.userCode)
                        .font(.system(size: 150, weight: .heavy).width(.expanded)).monospacedDigit()
                        .foregroundStyle(MuseTheme.spectrumGradient)
                        .minimumScaleFactor(0.5).lineLimit(1)
                        .accessibilityLabel(code.userCode.map(String.init).joined(separator: " "))
                    Text("Scan the picture with your phone, or open Muse in a browser, go to Settings, then Devices, and type the code.")
                        .foregroundStyle(MuseTheme.textSecondary)
                }
                HStack(spacing: 32) {
                    if over { Button("Get a new code", action: again) }
                    Button("Change the address", action: back)
                }
                .padding(.top, 12)
            }
            .frame(width: 960, alignment: .leading)
            if !over, let picture = Self.qr(link) {
                Image(uiImage: picture).interpolation(.none).resizable().frame(width: 420, height: 420)
                    .padding(32).background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .accessibilityLabel("A code to scan with your phone")
            }
        }
        .task(id: code) { await wait() }
    }

    private func wait() async {
        over = false
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(max(1, code.pollSeconds)))
            guard !Task.isCancelled else { return }
            do {
                if try await state.client.connection.pollDeviceSignIn(serverUrl: address, code: code) != nil { return await state.signedIn() }
            } catch let error as Muse360APIError where error.code == "device-code-gone" {
                over = true
                return
            } catch {
                // Out of reach for a moment, or asked too soon. The code still holds.
            }
        }
    }

    private static func qr(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let made = filter.outputImage, let image = CIContext().createCGImage(made, from: made.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}
