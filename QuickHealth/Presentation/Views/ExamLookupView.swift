import SwiftUI

struct ExamLookupView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var viewModel: ExamLookupViewModel

    @State private var showQRScanner = false
    @State private var navigateToCapture = false
    @State private var animateCoreFloat = false
    @State private var animateOrbit = false
    @State private var animateGlow = false

    init(environment: AppEnvironment) {
        _viewModel = StateObject(wrappedValue: ExamLookupViewModel(environment: environment))
    }

    var body: some View {
        ZStack {
            AppBackground(colorScheme: colorScheme)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                topSection
                codeCard
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .onAppear {
            startHeroAnimationIfNeeded()
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $navigateToCapture) {
            if let lookupResult = viewModel.lookupResult {
                ExamCaptureView(
                    viewModel: ExamCaptureViewModel(
                        lookupResult: lookupResult,
                        environment: environment
                    ),
                    onFlowCompleted: restartForNewStudy
                )
            } else {
                EmptyView()
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    environment.logout()
                } label: {
                    
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 16, weight: .semibold))
                    Text("Cerrar sesion")
                }
                .accessibilityLabel("Cerrar sesión")
            }
        }
        .sheet(isPresented: $showQRScanner) {
            QRScannerView(
                onCodeScanned: { code in
                    showQRScanner = false
                    viewModel.applyScannedCode(code)
                    lookupAndContinue()
                },
                onClose: {
                    showQRScanner = false
                }
            )
            .ignoresSafeArea()
        }
    }

    private var topSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Paso 1 de 3")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.brandPrimaryText(for: colorScheme))

            stepHeader
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var stepHeader: some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(AppTheme.accent(for: colorScheme))
                .frame(height: 9)
            Capsule()
                .fill(AppTheme.brandProgressTrack(for: colorScheme))
                .frame(height: 9)
            Capsule()
                .fill(AppTheme.brandProgressTrack(for: colorScheme))
                .frame(height: 9)
        }
        .frame(maxWidth: .infinity)
    }

    private var codeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Busca un resultado")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText(for: colorScheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Text("Escanea o escribe el codigo.")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(AppTheme.secondaryText(for: colorScheme))
            }

            heroIllustration

            TextField("Escribe el folio del estudio", text: $viewModel.examCode)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 14)
                .frame(height: 50)
                .background(AppTheme.inputBackground(for: colorScheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(AppTheme.border(for: colorScheme), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Spacer(minLength: 0)

            VStack(spacing: 10) {
                Button {
                    showQRScanner = true
                } label: {
                    Label("Escanear codigo de barras", systemImage: "barcode.viewfinder")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    lookupAndContinue()
                } label: {
                    if viewModel.isLoading {
                        ProgressView()
                            .tint(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 25)
                    } else {
                        Text("Buscar")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSearchDisabled)
            }

            if let error = viewModel.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(AppTheme.danger(for: colorScheme))
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(AppTheme.elevatedSurface(for: colorScheme).opacity(colorScheme == .dark ? 0.82 : 0.96))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(AppTheme.panelBorder(for: colorScheme), lineWidth: 1)
                )
                .shadow(color: AppTheme.cardShadow(for: colorScheme), radius: 12, x: 0, y: 8)
        )
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var heroIllustration: some View {
        ZStack {
            Circle()
                .fill(AppTheme.accent(for: colorScheme).opacity(animateGlow ? 0.16 : 0.09))
                .frame(width: 188, height: 188)
                .scaleEffect(animateGlow ? 1.04 : 0.94)

            Circle()
                .stroke(AppTheme.border(for: colorScheme), lineWidth: 1)
                .frame(width: 216, height: 216)

            ForEach(0..<6, id: \.self) { index in
                Circle()
                    .fill(AppTheme.accent(for: colorScheme).opacity(0.24))
                    .frame(
                        width: index % 2 == 0 ? 10 : 7,
                        height: index % 2 == 0 ? 10 : 7
                    )
                    .offset(y: -106)
                    .rotationEffect(.degrees(Double(index) * 60))
            }
            .rotationEffect(.degrees(animateOrbit ? 360 : 0))

            barcodeCore
                .offset(y: animateCoreFloat ? -7 : 7)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 230)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AppTheme.inputBackground(for: colorScheme).opacity(0.55))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(AppTheme.border(for: colorScheme), lineWidth: 1)
                )
        )
    }

    private var barcodeCore: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(barcodeHeights.enumerated()), id: \.offset) { index, height in
                RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                    .fill(AppTheme.accent(for: colorScheme).opacity(index % 3 == 0 ? 0.95 : 0.72))
                    .frame(width: index % 4 == 0 ? 4 : 2.6, height: height)
            }
        }
        .padding(.horizontal, 10)
        .frame(width: 162, height: 98)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AppTheme.surface(for: colorScheme).opacity(0.68))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(AppTheme.border(for: colorScheme), lineWidth: 1)
                )
        )
    }

    private var barcodeHeights: [CGFloat] {
        [34, 58, 45, 52, 38, 62, 41, 55, 36, 60, 44, 57, 39, 53, 47]
    }

    private var isSearchDisabled: Bool {
        viewModel.examCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            viewModel.isLoading
    }

    private func startHeroAnimationIfNeeded() {
        guard !animateOrbit else { return }

        withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
            animateCoreFloat = true
        }

        withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
            animateGlow = true
        }

        withAnimation(.linear(duration: 16).repeatForever(autoreverses: false)) {
            animateOrbit = true
        }
    }

    private func lookupAndContinue() {
        Task {
            await viewModel.lookupExam()
            guard viewModel.lookupResult != nil else { return }
            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                navigateToCapture = true
            }
        }
    }

    private func restartForNewStudy() {
        viewModel.resetForNewStudy()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) {
            navigateToCapture = false
        }
    }
}
