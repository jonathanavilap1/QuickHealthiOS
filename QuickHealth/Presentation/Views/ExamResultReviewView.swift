import SwiftUI

struct ExamResultReviewView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var viewModel: ExamCaptureViewModel
    let onSaveSuccess: () -> Void

    @State private var showStateOverlay = false
    @State private var saveOutcome: ExamCaptureViewModel.SaveOutcome?
    @State private var animateIcon = false

    var body: some View {
        ZStack {
            AppBackground(colorScheme: colorScheme)
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 14) {
                    topSection
                    customRowsCard
                    detectedRowsCard

                    if let error = viewModel.errorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(AppTheme.danger(for: colorScheme))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal)
                .padding(.top)
                .padding(.bottom, 110)
            }

            if showStateOverlay {
                saveStateOverlay
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            saveBar
        }
    }

    private var topSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Paso 3 de 3")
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
                .frame(height: 8)
            Capsule()
                .fill(AppTheme.accent(for: colorScheme))
                .frame(height: 8)
            Capsule()
                .fill(AppTheme.accent(for: colorScheme))
                .frame(height: 8)
        }
        .padding(.horizontal, 6)
    }

    private var customRowsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Parametro personalizado")
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText(for: colorScheme))
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                        viewModel.addCustomRow()
                    }
                } label: {
                    Label("Agregar", systemImage: "plus")
                }
                .buttonStyle(.bordered)
            }

            if viewModel.customRows.isEmpty {
                Text("Aun no hay elementos custom. Agrega uno para capturar parametros extra.")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.secondaryText(for: colorScheme))
            } else {
                VStack(spacing: 10) {
                    ForEach($viewModel.customRows) { $row in
                        rowEditor(row: $row, collection: .custom) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                                viewModel.removeCustomRow(row)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    private var detectedRowsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Precargados del analisis")
                .font(.headline)
                .foregroundStyle(AppTheme.primaryText(for: colorScheme))

            if viewModel.detectedRows.isEmpty {
                Text("No se detectaron parametros. Agrega elementos custom arriba.")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.secondaryText(for: colorScheme))
            } else {
                VStack(spacing: 10) {
                    ForEach($viewModel.detectedRows) { $row in
                        rowEditor(row: $row, collection: .detected) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                                viewModel.removeDetectedRow(row)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    private func rowEditor(
        row: Binding<EditableManualRow>,
        collection: ExamCaptureViewModel.RowCollection,
        onDelete: @escaping () -> Void
    ) -> some View {
        let metadataLocked = row.wrappedValue.isMetadataLocked
        let outOfRange = isValueOutOfRange(row.wrappedValue)
        let suggestions = viewModel.parameterSuggestions(for: row.wrappedValue.id)
        let duplicateMessage = viewModel.duplicateParameterMessage(for: row.wrappedValue.id)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("Parametro", text: row.parameter)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .disabled(metadataLocked)
                    .onChange(of: row.wrappedValue.parameter) { _, _ in
                        viewModel.handleParameterInputChange(
                            for: row.wrappedValue.id,
                            collection: collection
                        )
                    }

                if metadataLocked {
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
                            viewModel.unlockMetadataEditing(for: row.wrappedValue.id)
                        }
                    } label: {
                        Image(systemName: "pencil.circle")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Editar campos bloqueados")
                }

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
            }

            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions) { suggestion in
                            Button {
                                viewModel.applySuggestion(
                                    suggestion,
                                    to: row.wrappedValue.id,
                                    collection: collection
                                )
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(suggestion.parameter)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AppTheme.primaryText(for: colorScheme))

                                    let metadataText = viewModel.suggestionMetadataText(suggestion)
                                    if !metadataText.isEmpty {
                                        Text(metadataText)
                                            .font(.caption2)
                                            .foregroundStyle(AppTheme.secondaryText(for: colorScheme))
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(AppTheme.surface(for: colorScheme))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .stroke(AppTheme.border(for: colorScheme), lineWidth: 1)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("Valor", text: row.value)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .font(outOfRange ? .body.bold() : .body)

                TextField("Unidad", text: row.unit)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .disabled(metadataLocked)
            }

            HStack(spacing: 8) {
                TextField("LI", text: row.lowerLimit)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .disabled(metadataLocked)

                TextField("LS", text: row.upperLimit)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .disabled(metadataLocked)
            }

            if let duplicateMessage {
                Text(duplicateMessage)
                    .font(.caption)
                    .foregroundStyle(AppTheme.danger(for: colorScheme))
            }

            if metadataLocked {
                Text("Parametro, unidad, LI y LS bloqueados por plantilla. Usa el lapiz para editar.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText(for: colorScheme))
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.inputBackground(for: colorScheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppTheme.border(for: colorScheme), lineWidth: 1)
                )
        )
    }

    private func isValueOutOfRange(_ row: EditableManualRow) -> Bool {
        guard let value = firstNumericValue(in: row.value) else {
            return false
        }

        if let lowerLimit = firstNumericValue(in: row.lowerLimit), value < lowerLimit {
            return true
        }

        if let upperLimit = firstNumericValue(in: row.upperLimit), value > upperLimit {
            return true
        }

        return false
    }

    private func firstNumericValue(in text: String) -> Double? {
        allNumericValues(in: text).first
    }

    private func allNumericValues(in text: String) -> [Double] {
        let pattern = "[-+]?(?:\\d+\\.\\d+|\\d+|\\.\\d+)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return []
        }

        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)

        return regex
            .matches(in: text, range: range)
            .compactMap { match in
                guard match.numberOfRanges > 0 else { return nil }
                let token = nsText.substring(with: match.range)
                return Double(token)
            }
    }

    private var saveBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(AppTheme.border(for: colorScheme))
                .frame(height: 1)

            HStack {
                Button {
                    runSaveFlow()
                } label: {
                    if viewModel.isSaving {
                        ProgressView()
                            .tint(.white)
                            .frame(maxWidth: .infinity)
                    } else {
                        Text("Guardar resultado")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isSaving)
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(AppTheme.elevatedSurface(for: colorScheme))
        }
    }

    private var saveStateOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                if viewModel.isSaving && saveOutcome == nil {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .scaleEffect(1.2)
                    Text("Guardando resultado...")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText(for: colorScheme))
                } else if case .success(let message) = saveOutcome {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 54, weight: .bold))
                        .foregroundStyle(AppTheme.accent(for: colorScheme))
                        .scaleEffect(animateIcon ? 1.0 : 0.72)
                        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: animateIcon)

                    Text("Listo")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText(for: colorScheme))

                    Text(message)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AppTheme.secondaryText(for: colorScheme))
                        .multilineTextAlignment(.center)

                    Button("Finalizar") {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showStateOverlay = false
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                            onSaveSuccess()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                } else if case .failure(let message) = saveOutcome {
                    Image(systemName: "xmark.octagon.fill")
                        .font(.system(size: 54, weight: .bold))
                        .foregroundStyle(AppTheme.danger(for: colorScheme))
                        .scaleEffect(animateIcon ? 1.0 : 0.72)
                        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: animateIcon)

                    Text("No se pudo guardar")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText(for: colorScheme))

                    Text(message)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AppTheme.secondaryText(for: colorScheme))
                        .multilineTextAlignment(.center)

                    HStack(spacing: 10) {
                        Button("Cerrar") {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showStateOverlay = false
                            }
                        }
                        .buttonStyle(.bordered)

                        Button("Reintentar") {
                            runSaveFlow()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 320)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(AppTheme.elevatedSurface(for: colorScheme))
                    .shadow(color: AppTheme.cardShadow(for: colorScheme), radius: 24, x: 0, y: 12)
            )
            .onAppear {
                animateIcon = true
            }
            .onChange(of: saveOutcome == nil) { _, _ in
                animateIcon = true
            }
        }
        .transition(.opacity)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(AppTheme.elevatedSurface(for: colorScheme).opacity(colorScheme == .dark ? 0.82 : 0.96))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(AppTheme.panelBorder(for: colorScheme), lineWidth: 1)
            )
            .shadow(color: AppTheme.cardShadow(for: colorScheme), radius: 10, x: 0, y: 5)
    }

    private func runSaveFlow() {
        saveOutcome = nil
        withAnimation(.easeInOut(duration: 0.2)) {
            showStateOverlay = true
        }

        Task {
            let outcome = await viewModel.saveManualResult()
            withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                saveOutcome = outcome
                animateIcon = true
            }
        }
    }
}
