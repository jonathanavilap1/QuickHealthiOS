import SwiftUI

struct ExamCaptureView: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject var viewModel: ExamCaptureViewModel
    let onFlowCompleted: () -> Void

    @State private var showCameraPicker = false
    @State private var showLibraryPicker = false
    @State private var navigateToReview = false
    @State private var showAnalyzingOverlay = false
    @State private var animatePulse = false
    @State private var shouldAnalyzeAfterImagePick = false
    @State private var captureUnlockPulse = false
    @State private var showUnlockFlash = false
    @State private var toggleHintTick = 0
    private let validationBoxHeight: CGFloat = 108

    var body: some View {
        ZStack {
            AppBackground(colorScheme: colorScheme)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                topSection
                contentCard
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 16)

            if showAnalyzingOverlay {
                analysisOverlay
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $navigateToReview) {
            ExamResultReviewView(
                viewModel: viewModel,
                onSaveSuccess: onFlowCompleted
            )
        }
        .sheet(isPresented: $showCameraPicker) {
            CameraImagePicker { image in
                if viewModel.hasExistingManualCapture {
                    viewModel.capturedImages = [image]
                    shouldAnalyzeAfterImagePick = true
                } else {
                    viewModel.addImage(image)
                }
            }
        }
        .sheet(isPresented: $showLibraryPicker) {
            PhotoLibraryPicker { images in
                guard !images.isEmpty else {
                    return
                }

                if viewModel.hasExistingManualCapture {
                    viewModel.capturedImages = images
                    shouldAnalyzeAfterImagePick = true
                } else {
                    viewModel.addImages(images)
                }
            }
        }
        .onChange(of: showCameraPicker) { isPresented in
            if !isPresented {
                triggerDeferredAnalysisIfNeeded()
            }
        }
        .onChange(of: showLibraryPicker) { isPresented in
            if !isPresented {
                triggerDeferredAnalysisIfNeeded()
            }
        }
        .onChange(of: viewModel.reviewAccepted) { isAccepted in
            handleCaptureUnlockStateChange(isAccepted)
        }
        .task(id: viewModel.reviewAccepted) {
            guard !viewModel.reviewAccepted else { return }

            var delay: UInt64 = 700_000_000
            while !Task.isCancelled && !viewModel.reviewAccepted {
                try? await Task.sleep(nanoseconds: delay)
                guard !viewModel.reviewAccepted else { break }

                await MainActor.run {
                    withAnimation(.easeInOut(duration: 0.45)) {
                        toggleHintTick += 1
                    }
                }

                delay = 2_400_000_000
            }
        }
    }

    private var topSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Paso 2 de 3")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.brandPrimaryText(for: colorScheme))

            stepHeader
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var contentCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            validationCard
            imagesCard

            if let error = viewModel.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(AppTheme.danger(for: colorScheme))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(contentBackground)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var stepHeader: some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(AppTheme.accent(for: colorScheme))
                .frame(height: 9)
            Capsule()
                .fill(AppTheme.accent(for: colorScheme))
                .frame(height: 9)
            Capsule()
                .fill(AppTheme.brandProgressTrack(for: colorScheme))
                .frame(height: 9)
        }
        .frame(maxWidth: .infinity)
    }

    private var validationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "person.text.rectangle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.accent(for: colorScheme))

                Text("Informacion del paciente")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText(for: colorScheme))

                Spacer()
            }

            VStack(spacing: 8) {
                infoRow("Paciente", viewModel.lookupResult.patient.name)
                infoRow("Paciente ID", viewModel.lookupResult.patient.patientId)
                infoRow("Estudio", viewModel.lookupResult.result.studyName ?? "-")
                infoRow("Folio", viewModel.lookupResult.result.resultFolio ?? "-")
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .center)
            .frame(height: validationBoxHeight)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppTheme.inputBackground(for: colorScheme))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(AppTheme.border(for: colorScheme), lineWidth: 1)
                    )
            )

            Toggle(
                isOn: $viewModel.reviewAccepted,
                label: {
                    Text("Confirmo que paciente y estudio son correctos")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppTheme.primaryText(for: colorScheme))
                }
            )
            .toggleStyle(AppCheckboxToggleStyle())
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .center)
            .frame(height: validationBoxHeight)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppTheme.surface(for: colorScheme).opacity(colorScheme == .dark ? 0.9 : 0.98))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(AppTheme.accent(for: colorScheme).opacity(0.08), lineWidth: 1)
                    )
            )
        }
        .padding(14)
        .background(cardBackground)
    }

    private var imagesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: viewModel.reviewAccepted ? "lock.open.fill" : "lock.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(
                            viewModel.reviewAccepted
                                ? AppTheme.accent(for: colorScheme)
                                : AppTheme.secondaryText(for: colorScheme)
                        )
                        .scaleEffect(captureUnlockPulse ? 1.2 : 1)
                        .rotationEffect(.degrees(captureUnlockPulse ? -12 : 0))

                    Text("Captura")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText(for: colorScheme))
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.72), value: captureUnlockPulse)

                Spacer()

                if !viewModel.capturedImages.isEmpty {
                    Text("\(viewModel.capturedImages.count) foto\(viewModel.capturedImages.count == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText(for: colorScheme))
                }
            }

            if viewModel.hasExistingManualCapture {
                existingManualCard
            } else {
                HStack(spacing: 10) {
                    Button {
                        showCameraPicker = true
                    } label: {
                        Label("Camara", systemImage: "camera")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!viewModel.reviewAccepted)

                    Button {
                        showLibraryPicker = true
                    } label: {
                        Label("Galeria", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!viewModel.reviewAccepted)
                }
                .opacity(viewModel.reviewAccepted ? 1 : 0.62)
                .offset(y: viewModel.reviewAccepted ? 0 : 4)
                .animation(.spring(response: 0.35, dampingFraction: 0.84), value: viewModel.reviewAccepted)

                if viewModel.capturedImages.isEmpty {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppTheme.inputBackground(for: colorScheme))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(
                                    AppTheme.border(for: colorScheme),
                                    style: StrokeStyle(lineWidth: 1, dash: [6, 6])
                                )
                        )
                        .frame(height: 108)
                        .overlay {
                            VStack(spacing: 6) {
                                Image(systemName: "photo.badge.plus")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(AppTheme.accent(for: colorScheme))

                                Text("Aun no hay fotos")
                                    .font(.footnote)
                                    .foregroundStyle(AppTheme.secondaryText(for: colorScheme))
                            }
                        }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(viewModel.capturedImages.enumerated()), id: \.offset) { index, image in
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 112, height: 94)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(alignment: .topTrailing) {
                                        Button {
                                            viewModel.removeImage(at: index)
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundStyle(.white, .red)
                                                .padding(4)
                                        }
                                    }
                            }
                        }
                    }
                }

                Button {
                    runAnalysisFlow()
                } label: {
                    if viewModel.isAnalyzing {
                        ProgressView()
                            .tint(.white)
                            .frame(maxWidth: .infinity)
                    } else {
                        Text("Analizar")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    viewModel.capturedImages.isEmpty ||
                    viewModel.isAnalyzing ||
                    !viewModel.reviewAccepted
                )
                .opacity(viewModel.reviewAccepted ? 1 : 0.62)
                .offset(y: viewModel.reviewAccepted ? 0 : 4)
                .animation(.spring(response: 0.35, dampingFraction: 0.84), value: viewModel.reviewAccepted)
            }
        }
        .padding(14)
        .background(cardBackground)
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(AppTheme.accent(for: colorScheme), lineWidth: 2)
                .opacity(showUnlockFlash ? 0.95 : 0)
        }
        .scaleEffect(captureUnlockPulse ? 1.015 : 1)
    }

    private var existingManualCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(AppTheme.accent(for: colorScheme))

                VStack(alignment: .leading, spacing: 4) {
                    Text("Ya existe una carga manual")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText(for: colorScheme))

                    Text("Para este estudio ya hay una captura manual guardada.")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.secondaryText(for: colorScheme))
                }
            }

            Button {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                    navigateToReview = true
                }
            } label: {
                Label("Editar captura manual", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!viewModel.reviewAccepted)

            Menu {
                Button {
                    showCameraPicker = true
                } label: {
                    Label("Tomar foto", systemImage: "camera")
                }

                Button {
                    showLibraryPicker = true
                } label: {
                    Label("Subir imagen", systemImage: "photo.on.rectangle")
                }
            } label: {
                Label("Subir imagen", systemImage: "arrow.up.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(!viewModel.reviewAccepted)

            if !viewModel.reviewAccepted {
                Text("Activa la confirmacion para editar la captura manual.")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.secondaryText(for: colorScheme))
            } else {
                Text("Puedes subir una nueva foto para re-analizar antes de editar.")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.secondaryText(for: colorScheme))
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.inputBackground(for: colorScheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppTheme.border(for: colorScheme), lineWidth: 1)
                )
        )
    }

    private var contentBackground: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(AppTheme.elevatedSurface(for: colorScheme).opacity(colorScheme == .dark ? 0.82 : 0.96))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(AppTheme.panelBorder(for: colorScheme), lineWidth: 1)
            )
            .shadow(color: AppTheme.cardShadow(for: colorScheme), radius: 12, x: 0, y: 8)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(AppTheme.surface(for: colorScheme).opacity(colorScheme == .dark ? 0.88 : 0.98))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(AppTheme.border(for: colorScheme), lineWidth: 1)
            )
            .shadow(color: AppTheme.cardShadow(for: colorScheme), radius: 6, x: 0, y: 3)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText(for: colorScheme))
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(AppTheme.primaryText(for: colorScheme))
        }
    }

    private var analysisOverlay: some View {
        ZStack {
            Color.black.opacity(0.38)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(AppTheme.accent(for: colorScheme))
                    .scaleEffect(animatePulse ? 1.08 : 0.92)
                    .animation(
                        .easeInOut(duration: 0.9).repeatForever(autoreverses: true),
                        value: animatePulse
                    )

                ProgressView()
                    .progressViewStyle(.circular)

                Text("Analizando imagenes...")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText(for: colorScheme))
            }
            .padding(24)
            .frame(maxWidth: 260)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(AppTheme.elevatedSurface(for: colorScheme))
                    .shadow(color: AppTheme.cardShadow(for: colorScheme), radius: 20, x: 0, y: 12)
            )
        }
        .transition(.opacity)
        .onAppear {
            animatePulse = true
        }
        .onDisappear {
            animatePulse = false
        }
    }

    private func handleCaptureUnlockStateChange(_ isAccepted: Bool) {
        guard isAccepted else {
            withAnimation(.easeOut(duration: 0.2)) {
                captureUnlockPulse = false
                showUnlockFlash = false
            }
            return
        }

        playCaptureUnlockAnimation()
    }

    private func playCaptureUnlockAnimation() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
            captureUnlockPulse = true
            showUnlockFlash = true
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            withAnimation(.easeOut(duration: 0.32)) {
                showUnlockFlash = false
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.72) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
                captureUnlockPulse = false
            }
        }
    }

    private func runAnalysisFlow() {
        Task {
            withAnimation(.easeInOut(duration: 0.2)) {
                showAnalyzingOverlay = true
            }

            let success = await viewModel.runOCR()

            withAnimation(.easeInOut(duration: 0.2)) {
                showAnalyzingOverlay = false
            }

            guard success else { return }
            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                navigateToReview = true
            }
        }
    }

    private func triggerDeferredAnalysisIfNeeded() {
        guard shouldAnalyzeAfterImagePick else { return }
        guard !showCameraPicker, !showLibraryPicker else { return }

        shouldAnalyzeAfterImagePick = false
        runAnalysisFlow()
    }
}

private struct ShakeEffect: GeometryEffect {
    var amplitude: CGFloat
    var shakesPerUnit: CGFloat
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let translationX = amplitude * sin(animatableData * .pi * shakesPerUnit)
        return ProjectionTransform(CGAffineTransform(translationX: translationX, y: 0))
    }
}
