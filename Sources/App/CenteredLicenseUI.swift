import SwiftUI
import UIKit

// MARK: - 居中液态玻璃卡密激活卡片

struct CenteredActivationCard: View {
    @StateObject private var license = LicenseManager.shared
    @State private var code = ""
    @FocusState private var focused: Bool

    private var displayMessage: String? {
        if let error = license.errorText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !error.isEmpty {
            return error
        }
        if let message = license.message?.trimmingCharacters(in: .whitespacesAndNewlines),
           !message.isEmpty {
            return message
        }
        return nil
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.26)
                .background(.ultraThinMaterial.opacity(0.32))
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(red: 0.05, green: 0.48, blue: 1.0),
                                             Color(red: 0.10, green: 0.72, blue: 0.96)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        Image(systemName: "key.fill")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 46, height: 46)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("卡密激活")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text("输入购买的卡密后绑定本机")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)
                }

                TextField("请输入卡密", text: $code)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { submit() }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                    .facetGlassSurface(cornerRadius: 15, interactive: true)

                if let error = displayMessage, !error.isEmpty {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(action: submit) {
                    HStack(spacing: 8) {
                        if license.busy {
                            ProgressView().tint(.white)
                        }
                        Text(license.busy ? "激活中…" : "立即激活")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .disabled(license.busy || code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                HStack(spacing: 10) {
                    Button {
                        license.openShop()
                    } label: {
                        Text("购买卡密")
                            .font(.footnote.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    if TrialGate.shared.started, TrialGate.shared.available {
                        Button {
                            license.status = .trial
                        } label: {
                            Text("免费体验")
                                .font(.footnote.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: 340)
            .facetGlassSurface(cornerRadius: 28, interactive: true)
            .shadow(color: Color.black.opacity(0.20), radius: 30, y: 16)
            .padding(.horizontal, 28)
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    focused = true
                }
            }
        }
    }

    private func submit() {
        let value = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        focused = false
        Task { await license.activate(value) }
    }
}
