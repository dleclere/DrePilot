import SwiftUI
import ThermalCore

struct SignIn: View {
    @ObservedObject var model: Controller
    @Environment(\.colorScheme) private var colorScheme
    @State private var email = ""
    @State private var password = ""
    @State private var remember = false
    @State private var autoRenew = false
    @State private var route: LoginRoute = TimeZone.current.identifier.hasPrefix("Europe/") ? .europe : .automatic
    @FocusState private var focus: Field?
    private enum Field { case email, password }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 760
            Group {
                if wide {
                    HStack(spacing: 0) {
                        artwork
                            .frame(width: min(geometry.size.width * 0.42, geometry.size.width - 410))
                        ScrollView {
                            form
                                .frame(maxWidth: 420)
                                .frame(maxWidth: .infinity, minHeight: max(0, geometry.size.height - 48))
                                .padding(.horizontal, 28)
                                .padding(.vertical, 24)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            compactBranding(height: geometry.size.height < 500 ? 86 : 132)
                            form
                                .frame(maxWidth: 420)
                                .padding(.horizontal, 24)
                                .padding(.top, 24)
                                .padding(.bottom, 24)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            guard let hint = model.signInHint else { return }
            email = hint.email
            route = hint.route
            remember = hint.remember
        }
        .task(id: model.restoring) {
            guard !model.restoring else { return }
            // Let AppKit finish detaching the controls toolbar before focusing
            // the form, including when returning from the offline preview.
            await Task.yield()
            guard !Task.isCancelled, focus == nil else { return }
            focus = email.isEmpty ? .email : .password
        }
    }

    private var warmth: some View {
        RadialGradient(
            colors: colorScheme == .dark
                ? [Color(hex: 0x67402b), Color(hex: 0x38281f), Color(hex: 0x241e1a)]
                : [Color(hex: 0xffc18e), Color(hex: 0xffe9cf), Color(hex: 0xf4e6d9)],
            center: .center, startRadius: 0, endRadius: 310
        )
    }

    private var artwork: some View {
        GeometryReader { panel in
            let scale = max(0.35, min(1.45, min((panel.size.width - 24) / 275, (panel.size.height - 150) / 290)))
            ZStack {
                warmth
                HeaterArt()
                    .scaleEffect(scale)
                    .frame(width: panel.size.width, height: panel.size.height)
                VStack(alignment: .leading, spacing: 3) {
                    Mark()
                    Spacer(minLength: 0)
                    Text("Menu bar controls")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.ink)
                    Text("Click the menu bar icon for quick controls. Right-click for Advanced Controls and Settings.")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Color.dim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(24)
            }
            .clipped()
        }
    }

    private func compactBranding(height: CGFloat) -> some View {
        ZStack {
            warmth
            HStack(spacing: 12) {
                Mark()
                Spacer(minLength: 0)
                HeaterArt()
                    .scaleEffect(height < 100 ? 0.26 : 0.39)
                    .frame(width: height < 100 ? 80 : 115, height: height)
                    .clipped()
            }
            .padding(.horizontal, 22)
        }
        .frame(height: height)
        .clipped()
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.signInHint == nil ? "Connect your Dreo" : "Sign in again")
                .font(.title.weight(.semibold))
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("Use the Dreo Home account linked to your heater or fan. Signing in only reads its current settings.")
                .font(.callout)
                .foregroundStyle(Color.dim)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            VStack(alignment: .leading, spacing: 8) {
                Text("Email").font(.callout.weight(.medium))
                TextField("you@example.com", text: $email)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.username)
                    .focused($focus, equals: .email)
                    .onSubmit { focus = .password }
                    .accessibilityLabel("Email")
                Text("Password")
                    .font(.callout.weight(.medium))
                    .padding(.top, 5)
                SecureField("Dreo password", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.password)
                    .focused($focus, equals: .password)
                    .onSubmit { submit() }
                    .accessibilityLabel("Password")
                HStack {
                    Text("Sign-in region").font(.callout.weight(.medium))
                    Spacer(minLength: 8)
                    Picker("Sign-in region", selection: $route) {
                        ForEach(LoginRoute.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.top, 5)
                Toggle("Keep me signed in using Keychain", isOn: $remember)
                    .toggleStyle(.checkbox)
                    .font(.callout)
                    .help("Saves the session token on this Mac. DrePilot never saves your password.")
                    .padding(.top, 4)
                RenewalOption(enabled: $autoRenew)
            }
            .padding(.top, 18)
            .disabled(model.busy || model.restoring)

            if model.restoring {
                Label("Waiting for access to the saved session in Keychain…", systemImage: "key")
                    .font(.callout)
                    .foregroundStyle(Color.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            } else if let issue = model.notice ?? model.warning {
                Text(issue)
                    .font(.callout)
                    .foregroundStyle(Color.copper)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }

            if model.canRetryKeychain {
                Button("Retry Keychain") { Task { await model.restoreSavedSession() } }
                    .disabled(model.busy || model.restoring)
                    .padding(.top, 8)
            }

            Button { submit() } label: {
                Text(model.busy ? "Connecting…" : "Sign in to Dreo")
                    .frame(maxWidth: .infinity)
            }
            .primaryAction()
            .keyboardShortcut(.defaultAction)
            .disabled(!ready)
            .padding(.top, 18)

            Button {
                password = ""
                model.startPreview()
            } label: {
                Text("Try offline preview")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderless)
            .disabled(model.busy || model.restoring)
            .padding(.top, 8)

            VStack(spacing: 4) {
                Text("Independent Mac app  ·  Requires Dreo cloud")
                    .foregroundStyle(Color.dim)
                Link("Privacy Policy", destination: DrePilotLinks.privacy)
            }
                .font(.caption)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .padding(.top, 10)
        }
    }

    private var ready: Bool {
        email.contains("@") && !password.isEmpty && !model.busy && !model.restoring
    }

    private func submit() {
        guard ready else { return }
        let entered = password
        let address = email
        let saveSession = remember
        let selectedRoute = route
        let renew = autoRenew
        password = ""
        Task { await model.login(email: address, password: entered, remember: saveSession, route: selectedRoute, autoRenew: renew) }
    }
}

struct RenewalOption: View {
    @Binding var enabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Renew automatically until I quit", isOn: $enabled)
                .toggleStyle(.checkbox)
            if enabled {
                Text("Keeps a reusable sign-in key in memory for this connection. Quitting or signing out removes it.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
    }
}
