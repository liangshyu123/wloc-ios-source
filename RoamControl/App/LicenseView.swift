//
//  LicenseView.swift
//  卡密验证界面（SwiftUI）
//

import SwiftUI

struct LicenseView: View {
    @ObservedObject var gate: LicenseGate
    @State private var cardKey = ""
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.06, green: 0.07, blue: 0.12),
                         Color(red: 0.10, green: 0.12, blue: 0.20)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 22) {
                    Spacer(minLength: 40)

                    Image(systemName: "location.north.circle.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(.blue.gradient)
                        .padding(.bottom, 4)

                    VStack(spacing: 8) {
                        Text("软件")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.white)

                        Text("卡密验证 · 一机一码")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.6))
                    }

                    if !gate.lastMessage.isEmpty {
                        Text(gate.lastMessage)
                            .font(.system(size: 13))
                            .foregroundStyle(gate.isVerified ? .green : .orange)
                            .padding(.top, 2)
                    }

                    HStack(spacing: 10) {
                        TextField("", text: $cardKey, prompt: Text("输入卡密").foregroundStyle(.white.opacity(0.35)))
                            .focused($focused)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.system(size: 16, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 52)
                            .background(Color.white.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
                            )

                        Button {
                            if let s = UIPasteboard.general.string {
                                cardKey = s.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                                .font(.system(size: 18))
                                .foregroundStyle(.white.opacity(0.75))
                                .frame(width: 52, height: 52)
                                .background(Color.white.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(.horizontal, 26)

                    Button {
                        focused = false
                        gate.activate(cardKey: cardKey)
                    } label: {
                        HStack {
                            if gate.busy {
                                ProgressView().tint(.white)
                            }
                            Text(gate.busy ? "验证中…" : "激活并进入")
                                .font(.system(size: 17, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Color.blue)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(gate.busy)
                    .padding(.horizontal, 26)

                    if !LicenseGate.trialUsed() {
                        Button {
                            focused = false
                            gate.startTrial()
                        } label: {
                            Text("免费试用 1 小时")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.blue)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .background(Color.white.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .disabled(gate.busy)
                        .padding(.horizontal, 26)
                    }

                    Spacer(minLength: 24)

                    VStack(spacing: 6) {
                        Text("客服QQ：365326202")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.45))
                        Text("客服微信：chendaliang99")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    .padding(.bottom, 28)
                }
            }
        }
    }
}
