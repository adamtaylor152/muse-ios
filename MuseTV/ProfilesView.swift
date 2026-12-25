import Muse360Core
import SwiftUI

struct ProfilesView: View {
    @Environment(TVState.self) private var state
    @State private var asking: Question?
    @State private var problem: String?
    @State private var busy = false
    @FocusState private var focused: String?

    struct Question: Identifiable {
        let profile: HouseholdProfile
        let needs: String
        var id: String { profile.id + needs }
    }

    var body: some View {
        ZStack {
            MuseAmbientBackdrop()
            VStack(spacing: 72) {
                Text("Who is watching?").font(.system(size: 64, weight: .bold).width(.expanded))
                HStack(spacing: 64) {
                    ForEach(state.profiles) { profile in
                        Button { choose(profile) } label: { ProfileFace(profile: profile, focused: focused == profile.id) }
                            .buttonStyle(Bare()).focused($focused, equals: profile.id)
                    }
                }
                Text(problem ?? " ").foregroundStyle(MuseTheme.warning)
            }
        }
        .disabled(busy)
        .defaultFocus($focused, state.profiles.first(where: \.current)?.id)
        .fullScreenCover(item: $asking) { question in
            if question.needs == "pin" {
                PinPad(name: question.profile.name) { pin in try await move(to: question.profile, pin: pin) }
            } else {
                PasswordView(name: question.profile.name) { password in try await move(to: question.profile, password: password) }
            }
        }
    }

    private func choose(_ profile: HouseholdProfile) {
        problem = nil
        if profile.current { return state.chose() }
        if profile.hasPin { return asking = Question(profile: profile, needs: "pin") }
        busy = true
        Task {
            defer { busy = false }
            do { try await move(to: profile) } catch let error as Muse360APIError where error.code == "pin" || error.code == "password" {
                asking = Question(profile: profile, needs: error.code!)
            } catch { problem = PlayerModel.say(error) }
        }
    }

    private func move(to profile: HouseholdProfile, pin: String? = nil, password: String? = nil) async throws {
        try await state.client.switchProfile(to: profile.id, pin: pin, password: password)
        await state.loadProfiles()
        asking = nil
        state.chose()
    }
}

/// For something that shows its own focus: no platter behind it.
struct Bare: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A person as their first letter inside the lens.
struct ProfileFace: View {
    let profile: HouseholdProfile
    let focused: Bool
    var size: CGFloat = 240

    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                Circle().fill(focused ? MuseTheme.highlight : MuseTheme.elevated)
                LensProgress(fraction: focused ? 1 : 0, color: MuseTheme.moviesCyan, size: size, weight: 0.05).accessibilityHidden(true)
                Text(String(profile.name.prefix(1)).uppercased()).font(.system(size: size * 0.42, weight: .bold).width(.expanded))
            }
            .frame(width: size, height: size)
            .scaleEffect(focused ? 1.08 : 1)
            HStack(spacing: 10) {
                Text(profile.name).foregroundStyle(focused ? MuseTheme.textPrimary : MuseTheme.textSecondary)
                if profile.hasPin { Image(systemName: "lock.fill").font(.caption).foregroundStyle(MuseTheme.textSecondary).accessibilityLabel("Has a PIN") }
            }
        }
        .animation(.easeOut(duration: 0.18), value: focused)
        .accessibilityElement()
        .accessibilityLabel(profile.hasPin ? "\(profile.name), has a PIN" : profile.name)
    }
}

/// A number pad, so nobody spells a PIN on a full keyboard. PINs have four to eight digits.
struct PinPad: View {
    let name: String
    let check: (String) async throws -> Void
    @State private var pin = ""
    @State private var problem: String?
    @State private var busy = false
    @FocusState private var focused: String?

    var body: some View {
        ZStack {
            MuseAmbientBackdrop()
            HStack(spacing: 160) {
                VStack(alignment: .leading, spacing: 28) {
                    Text("PIN for \(name)").font(.system(size: 64, weight: .bold).width(.expanded))
                    HStack(spacing: 18) {
                        ForEach(0..<max(4, pin.count), id: \.self) { n in
                            Circle().fill(n < pin.count ? MuseTheme.textPrimary : .white.opacity(0.18)).frame(width: 26, height: 26)
                        }
                    }
                    .frame(height: 40)
                    .accessibilityLabel("\(pin.count) digits typed")
                    Text(problem ?? " ").foregroundStyle(MuseTheme.warning)
                }
                .frame(width: 700, alignment: .leading)
                VStack(spacing: 20) {
                    ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]], id: \.self) { row in
                        HStack(spacing: 20) { ForEach(row, id: \.self) { digit in key(digit) { type(digit) } } }
                    }
                    HStack(spacing: 20) {
                        key("Delete", picture: "delete.left") { if !pin.isEmpty { pin.removeLast() } }
                        key("0") { type("0") }
                        key("Done", picture: "checkmark", action: send).disabled(pin.count < 4)
                    }
                }
            }
        }
        .defaultFocus($focused, "5")
    }

    private func key(_ name: String, picture: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group { if let picture { Image(systemName: picture) } else { Text(name) } }
                .font(.system(size: 44, weight: .semibold)).frame(width: 110, height: 72)
        }
        .focused($focused, equals: name)
        .accessibilityLabel(name)
        .disabled(busy)
    }

    private func type(_ digit: String) {
        guard pin.count < 8 else { return }
        problem = nil
        pin += digit
    }

    private func send() {
        busy = true
        Task {
            defer { busy = false }
            do { try await check(pin) } catch {
                pin = ""
                problem = PlayerModel.say(error)
            }
        }
    }
}

/// Leaving a managed profile for an account without a PIN takes that account's password.
struct PasswordView: View {
    let name: String
    let check: (String) async throws -> Void
    @State private var password = ""
    @State private var problem: String?
    @State private var busy = false

    var body: some View {
        ZStack {
            MuseAmbientBackdrop()
            VStack(alignment: .leading, spacing: 32) {
                Text("Password for \(name)").font(.system(size: 64, weight: .bold).width(.expanded))
                SecureField("Password", text: $password).textContentType(.password).onSubmit(send)
                Button("Continue", action: send).disabled(password.isEmpty || busy)
                Text(problem ?? " ").foregroundStyle(MuseTheme.warning)
            }
            .frame(width: 1000, alignment: .leading)
        }
    }

    private func send() {
        guard !password.isEmpty, !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await check(password) } catch {
                password = ""
                problem = PlayerModel.say(error)
            }
        }
    }
}

struct YouView: View {
    @Environment(TVState.self) private var state
    @State private var session: StoredServerSession?
    @State private var route = ConnectionRoute.direct
    @State private var leaving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            Text(session?.user.username ?? "").font(.system(size: 76, weight: .bold).width(.expanded))
            Text(session.map { "Watching from \($0.serverName), \(where_)." } ?? "").foregroundStyle(MuseTheme.textSecondary)
            HStack(spacing: 32) {
                if state.profiles.count > 1 { Button("Change profile") { Task { await state.askWho() } } }
                Button("Sign out of this Apple TV") { leaving = true }
            }
            .padding(.top, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .focusSection()
        .background(MuseAmbientBackdrop())
        .task(id: state.version) {
            session = await state.client.connection.currentSession()
            route = await state.client.connection.currentRoute()
        }
        .confirmationDialog("Sign out of this Apple TV?", isPresented: $leaving, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await state.signOut() } }
        }
    }

    private var where_: String {
        switch route {
        case .lan: "on your home network"
        case .wan: "from outside your home"
        case .direct: "at the address you typed"
        }
    }
}
