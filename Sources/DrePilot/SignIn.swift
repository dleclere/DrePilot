import SwiftUI
import ThermalCore

struct SolidButton: ButtonStyle {
    var color: Color = .copper
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(color.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 12))
            .opacity(enabled ? 1 : 0.52).contentShape(Rectangle())
    }
}

struct SignIn: View {
    @ObservedObject var model: Controller
    @State private var email = ""
    @State private var password = ""
    @State private var remember = false
    @State private var route: LoginRoute = TimeZone.current.identifier.hasPrefix("Europe/") ? .europe : .automatic
    @FocusState private var focus: Field?
    enum Field { case email, password }
    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 760
            let compactHeight = geometry.size.height < 500
            Group {
                if wide {
                    HStack(spacing: 0) {
                        artwork(height: geometry.size.height)
                            .frame(width: min(geometry.size.width * 0.42, geometry.size.width - 410))
                        ScrollView {
                            form
                                .frame(maxWidth: 430)
                                .frame(maxWidth: .infinity, minHeight: max(0, geometry.size.height - 48), alignment: .center)
                                .padding(.horizontal, 28)
                                .padding(.vertical, 24)
                        }.scrollBounceBehavior(.basedOnSize)
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            compactBranding(height: compactHeight ? 88 : 138)
                            form
                                .frame(maxWidth: 440)
                                .padding(.horizontal, 24)
                                .padding(.top, compactHeight ? 20 : 28)
                                .padding(.bottom, 24)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func artwork(height: CGFloat) -> some View {
        ZStack {
            RadialGradient(colors: [.init(hex: 0xffc18e), .init(hex: 0xffe9cf), .init(hex: 0xf4e6d9)],
                           center: .center, startRadius: 0, endRadius: 275)
            HeaterArt().scaleEffect(min(1.45, max(0.68, (height - 144) / 350)))
            VStack(alignment: .leading) {
                Mark()
                Spacer()
                Text("Dreo Atom 316S").font(.system(size: 19, weight: .semibold))
                Text("DR-HSH006S").font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundStyle(Color.dim)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(30)
        }
        .clipped()
    }

    private func compactBranding(height: CGFloat) -> some View {
        ZStack {
            RadialGradient(colors: [.init(hex: 0xffc18e), .init(hex: 0xffe9cf), .init(hex: 0xf4e6d9)],
                           center: .center, startRadius: 0, endRadius: 200)
            HStack(spacing: 14) {
                Mark()
                Spacer(minLength: 0)
                HeaterArt().scaleEffect(height < 100 ? 0.31 : 0.43)
                    .frame(width: height < 100 ? 90 : 125, height: height)
                    .clipped()
            }
            .padding(.horizontal, 22)
        }
        .frame(height: height)
        .clipped()
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 0) {
                Text("Connect your heater").font(.system(size: 28, weight: .semibold)).tracking(-0.6).lineLimit(1).minimumScaleFactor(0.83)
                Text("Use the Dreo Home account linked to your heater. Signing in only reads its current settings.")
                    .font(.system(size: 14)).lineSpacing(3).foregroundStyle(Color.dim).padding(.top, 9).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Email").fontWeight(.medium)
                    TextField("you@example.com", text: $email).textContentType(.username)
                        .focused($focus, equals: .email).onSubmit { focus = .password }
                        .modifier(FieldStyle(active: focus == .email))
                    Text("Password").fontWeight(.medium).padding(.top, 6)
                    SecureField("Dreo password", text: $password).textContentType(.password)
                        .focused($focus, equals: .password).onSubmit { submit() }
                        .modifier(FieldStyle(active: focus == .password))
                    HStack {
                        Text("Sign-in region").fontWeight(.medium)
                        Spacer()
                        Picker("Sign-in region", selection: $route) {
                            ForEach(LoginRoute.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.labelsHidden().frame(width: 166)
                    }.padding(.top, 4)
                    Toggle("Keep me signed in using Keychain", isOn: $remember)
                        .toggleStyle(.checkbox).padding(.top, 6).help("Saves the session token on this Mac. DrePilot never saves your password.")
                }.padding(.top, 17).disabled(model.busy)
                if model.restoring {
                    Label("Waiting for access to the saved session in Keychain…", systemImage: "key")
                        .font(.system(size: 12.5)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                } else if let issue = model.notice ?? model.warning {
                    Text(issue).font(.system(size: 12.5)).foregroundStyle(Color.copper).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
                }
                Button(model.busy ? "Connecting…" : "Sign in to Dreo") { submit() }
                    .buttonStyle(SolidButton()).disabled(!ready).padding(.top, 16)
                Button { password = ""; model.startPreview() } label: {
                    Text("Try offline preview").fontWeight(.medium).foregroundStyle(Color.copper)
                        .frame(maxWidth: .infinity, minHeight: 36).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(model.busy).padding(.top, 5)
                Text("Independent Mac app  ·  Requires Dreo cloud")
                    .font(.system(size: 11.5)).foregroundStyle(Color.dim).frame(maxWidth: .infinity).padding(.top, 7)
            }
    }
    var ready: Bool { email.contains("@") && !password.isEmpty && !model.busy && !model.restoring }
    private func submit() {
        guard ready else { return }
        let entered = password
        password = ""
        Task { await model.login(email: email, password: entered, remember: remember, route: route) }
    }
}

private struct FieldStyle: ViewModifier {
    var active: Bool
    func body(content: Content) -> some View {
        content.textFieldStyle(.plain).font(.system(size: 14)).padding(.horizontal, 12).frame(height: 39)
            .background(.white, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? Color.copper : .line, lineWidth: active ? 1.5 : 1))
    }
}
