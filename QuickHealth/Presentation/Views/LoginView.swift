import SwiftUI

private enum LoginInputFocus: Hashable {
    case username
    case password
}

struct LoginView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var focusedField: LoginInputFocus?
    @StateObject private var viewModel: LoginViewModel
    @State private var contentVisible = false
    @State private var logoOutlineActive = false

    init(environment: AppEnvironment) {
        _viewModel = StateObject(wrappedValue: LoginViewModel(environment: environment))
    }

    var body: some View {
        ZStack {
            LoginBlueBackground()
                .ignoresSafeArea()

            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 26) {
                        Spacer(minLength: 28)

                        LoginBrandHeader(
                            colorScheme: colorScheme,
                            isOutlineActive: logoOutlineActive && !reduceMotion
                        )
                        .opacity(contentVisible ? 1 : 0)
                        .offset(y: contentVisible ? 0 : 18)
                        .scaleEffect(contentVisible ? 1 : 0.94)

                        loginCard
                            .opacity(contentVisible ? 1 : 0)
                            .offset(y: contentVisible ? 0 : 22)
                            .scaleEffect(contentVisible ? 1 : 0.98)

                        Spacer(minLength: 28)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 28)
                    .frame(maxWidth: 460)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geometry.size.height)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .onAppear(perform: startAnimations)
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: viewModel.errorMessage)
    }

    private var loginCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Inicia sesion")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText(for: colorScheme))
            }

            VStack(spacing: 12) {
                LoginCredentialField(
                    title: "Usuario",
                    systemImage: "person.fill",
                    text: $viewModel.username,
                    isSecure: false,
                    focus: $focusedField,
                    focusValue: .username,
                    isFocused: focusedField == .username,
                    submitLabel: .next
                ) {
                    focusedField = .password
                }

                LoginCredentialField(
                    title: "Contrasena",
                    systemImage: "lock.fill",
                    text: $viewModel.password,
                    isSecure: true,
                    focus: $focusedField,
                    focusValue: .password,
                    isFocused: focusedField == .password,
                    submitLabel: .go
                ) {
                    submitLogin()
                }
            }

            if let errorMessage = viewModel.errorMessage {
                LoginErrorBanner(message: errorMessage, colorScheme: colorScheme)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            Button {
                submitLogin()
            } label: {
                HStack(spacing: 10) {
                    if viewModel.isLoading {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                    }

                    Text(viewModel.isLoading ? "Ingresando..." : "Iniciar sesion")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(AppTheme.primaryActionGradient(for: colorScheme))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.16),
                    radius: 12,
                    x: 0,
                    y: 8
                )
                .opacity(viewModel.isLoading ? 0.78 : 1)
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isLoading)
            .accessibilityLabel(viewModel.isLoading ? "Ingresando" : "Iniciar sesion")
        }
        .padding(22)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(AppTheme.elevatedSurface(for: colorScheme).opacity(colorScheme == .dark ? 0.76 : 0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(AppTheme.panelBorder(for: colorScheme), lineWidth: 1)
        )
        .shadow(color: AppTheme.cardShadow(for: colorScheme), radius: 28, x: 0, y: 18)
    }

    private func submitLogin() {
        focusedField = nil

        Task {
            await viewModel.login()
        }
    }

    private func startAnimations() {
        withAnimation(.spring(response: 0.58, dampingFraction: 0.86)) {
            contentVisible = true
        }

        guard !reduceMotion else { return }

        withAnimation(.linear(duration: 2.6).delay(0.35).repeatForever(autoreverses: false)) {
            logoOutlineActive = true
        }
    }
}

private struct LoginBrandHeader: View {
    let colorScheme: ColorScheme
    let isOutlineActive: Bool

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                LogoOutlineAnimation(isActive: isOutlineActive, colorScheme: colorScheme)
                    .frame(width: 128, height: 128)

                Image("QuickHealthLogo")
                    .resizable()
                    .renderingMode(.original)
                    .scaledToFit()
                    .frame(width: 112, height: 112)

            }
            .frame(width: 128, height: 128)

            VStack(spacing: 6) {
                Text("Quick Health Scanner")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white)

                Text("Captura inteligente de estudios")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.82))
            }
        }
        .multilineTextAlignment(.center)
    }
}

private struct LoginBlueBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.02, green: 0.18, blue: 0.55),
                    Color(red: 0.04, green: 0.38, blue: 0.93),
                    Color(red: 0.20, green: 0.66, blue: 0.96)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            LinearGradient(
                colors: [
                    Color.white.opacity(0.18),
                    Color.clear,
                    Color(red: 0.01, green: 0.10, blue: 0.32).opacity(0.24)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

private struct LogoOutlineAnimation: View {
    let isActive: Bool
    let colorScheme: ColorScheme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(Color.white.opacity(0.34), lineWidth: 1.2)

            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(
                    AngularGradient(
                        gradient: Gradient(
                            colors: [
                                Color.white.opacity(0.22),
                                Color(red: 0.58, green: 0.88, blue: 1.0),
                                Color.white,
                                Color(red: 0.08, green: 0.38, blue: 0.96),
                                Color(red: 0.25, green: 0.72, blue: 1.0),
                                Color.white.opacity(0.22)
                            ]
                        ),
                        center: .center
                    ),
                    style: StrokeStyle(
                        lineWidth: 2.6,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
                .rotationEffect(.degrees(isActive ? 360 : 0))

            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.72),
                            Color(red: 0.45, green: 0.82, blue: 1.0).opacity(0.42)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(
                        lineWidth: 0.8,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
        }
        .allowsHitTesting(false)
    }
}

private struct LoginCredentialField: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let systemImage: String
    @Binding var text: String
    let isSecure: Bool
    let focus: FocusState<LoginInputFocus?>.Binding
    let focusValue: LoginInputFocus
    let isFocused: Bool
    let submitLabel: SubmitLabel
    let onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.accent(for: colorScheme))
                .frame(width: 22)

            Group {
                if isSecure {
                    SecureField(title, text: $text)
                        .textContentType(.password)
                } else {
                    TextField(title, text: $text)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                }
            }
            .focused(focus, equals: focusValue)
            .foregroundStyle(AppTheme.primaryText(for: colorScheme))
            .font(.system(size: 16, weight: .medium))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(submitLabel)
            .onSubmit(onSubmit)
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AppTheme.inputBackground(for: colorScheme).opacity(colorScheme == .dark ? 0.78 : 1))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    isFocused ? AppTheme.accent(for: colorScheme) : AppTheme.border(for: colorScheme),
                    lineWidth: isFocused ? 1.6 : 1
                )
        )
        .animation(.easeOut(duration: 0.16), value: isFocused)
    }
}

private struct LoginErrorBanner: View {
    let message: String
    let colorScheme: ColorScheme

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))

            Text(message)
                .font(.system(size: 13, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(AppTheme.danger(for: colorScheme))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AppTheme.danger(for: colorScheme).opacity(colorScheme == .dark ? 0.15 : 0.10))
        )
    }
}
