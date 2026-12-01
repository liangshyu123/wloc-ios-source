//
//  LicenseView.swift
//  卡密验证界面（SwiftUI）—— 全部内容由后台 /card/x/ui 控制
//

import SwiftUI

struct LicenseView: View {
    @ObservedObject var gate: LicenseGate
    @State private var cardKey = ""
    @FocusState private var focused: Bool

    // 模板配色
    private var isLight: Bool { gate.uiTemplate == "white" }
    private var accent: Color {
        switch gate.uiTemplate {
        case "pink": return Color(red: 0.93, green: 0.30, blue: 0.52)
        default:     return Color(red: 0.15, green: 0.47, blue: 0.95)
        }
    }
    private var bgColor: Color {
        switch gate.uiTemplate {
        case "white": return Color(white: 0.97)
        case "pink":  return isLight ? Color(red: 1, green: 0.97, blue: 0.98)
                                     : Color(red: 0.13, green: 0.06, blue: 0.10)
        case "blue":  return Color(red: 0.05, green: 0.09, blue: 0.20)
        default:      return Color(red: 0.07, green: 0.07, blue: 0.09)
        }
    }
    private var textColor: Color { isLight ? .black : .white }
    private var subColor: Color { isLight ? Color(white: 0.35) : Color(white: 0.72) }
    private var boxColor: Color { isLight ? Color(white: 0.96) : Color(white: 0.18).opacity(0.85) }

    var body: some View {
        ZStack {
            // ---- 背景：封面图 或 纯色 ----
            if !gate.uiCoverUrl.isEmpty {
                CoverImageView(urlString: gate.uiCoverUrl)
                    .ignoresSafeArea()
                bgColor.opacity(isLight ? 0.72 : 0.62).ignoresSafeArea()
            } else {
                bgColor.ignoresSafeArea()
            }

            ScrollView {
                VStack(spacing: 18) {
                    Spacer(minLength: 36)

                    // ---- 到期徽章 ----
                    if gate.expiresAt > 0 {
                        expiryBadge.padding(.bottom, 4)
                    }

                    Image(systemName: "location.north.circle.fill")
                        .font(.system(size: 58))
                        .foregroundStyle(accent.gradient)

                    // ---- 标题 / 副标题 ----
                    VStack(spacing: 6) {
                        Text(gate.uiTitle)
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(textColor)
                            .multilineTextAlignment(.center)

                        Text(gate.uiSubtitle)
                            .font(.system(size: 13))
                            .foregroundStyle(subColor)
                            .multilineTextAlignment(.center)
                    }

                    // ---- 公告 ----
                    if !gate.uiNotice.isEmpty {
                        Text(gate.uiNotice)
                            .font(.system(size: 12.5))
                            .foregroundStyle(subColor)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 30)
                            .padding(.top, 2)
                    }

                    // ---- 联系方式 ----
                    if !gate.uiContact.isEmpty {
                        Text(gate.uiContact)
                            .font(.system(size: 12.5))
                            .foregroundStyle(subColor)
                            .multilineTextAlignment(.center)
                    }

                    // ---- 状态提示 ----
                    if !gate.lastMessage.isEmpty {
                        Text(gate.lastMessage)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(gate.isVerified ? .green : .orange)
                    }

                    // ---- 输入框 ----
                    HStack(spacing: 10) {
                        TextField("", text: $cardKey,
                                  prompt: Text("输入卡密").foregroundStyle(subColor.opacity(0.6)))
                            .focused($focused)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.system(size: 15, design: .monospaced))
                            .foregroundStyle(textColor)
                            .padding(.horizontal, 14)
                            .frame(height: 50)
                            .background(boxColor)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(accent.opacity(0.25), lineWidth: 1)
                            )

                        if gate.uiPasteEnabled {
                        Button {
                            if let s = UIPasteboard.general.string {
                                cardKey = s.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                                .font(.system(size: 17))
                                .foregroundStyle(textColor.opacity(0.75))
                                .frame(width: 50, height: 50)
                                .background(boxColor)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        }
                    }
                    .padding(.horizontal, 26)
                    .padding(.top, 6)

                    // ---- 激活按钮 ----
                    Button {
                        focused = false
                        gate.activate(cardKey: cardKey)
                    } label: {
                        HStack(spacing: 8) {
                            if gate.busy { ProgressView().tint(.white) }
                            Text(gate.busy ? "验证中…" : "激活并进入")
                                .font(.system(size: 16.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(accent)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(gate.busy)
                    .padding(.horizontal, 26)

                    // ---- 试用按钮（后台开关）----
                    if gate.uiTrialEnabled {
                        Button {
                            focused = false
                            gate.startTrial()
                        } label: {
                            Text(LicenseGate.trialUsed() ? "本机已试用过" : gate.uiTrialBtnText)
                                .font(.system(size: 15.5, weight: .medium))
                                .foregroundStyle(LicenseGate.trialUsed() ? subColor : accent)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(boxColor)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .disabled(gate.busy || LicenseGate.trialUsed())
                        .padding(.horizontal, 26)
                    }

                    // ---- 后台配置的自定义按钮 ----
                    ForEach(Array(gate.uiCustomButtons.enumerated()), id: \.offset) { _, item in
                        CustomButtonRow(item: item, accent: accent, box: boxColor, text: textColor)
                            .padding(.horizontal, 26)
                    }

                    Spacer(minLength: 30)
                }
                .padding(.bottom, 40)
            }
        }
    }

    // MARK: 到期徽章

    private var expiryBadge: some View {
        let now = Date().timeIntervalSince1970
        let left = gate.expiresAt - now
        let isPermanent = left > 3650 * 86400.0
        let urgent = left < 86400 && left > 0

        let text: String = {
            if left <= 0 { return "已到期" }
            if isPermanent { return "永久有效" }
            let d = Int(left) / 86400
            let h = (Int(left) % 86400) / 3600
            let m = (Int(left) % 3600) / 60
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd"
            let dateStr = df.string(from: Date(timeIntervalSince1970: gate.expiresAt))
            let leftStr = d > 0 ? "\(d)天\(h)小时" : (h > 0 ? "\(h)小时\(m)分" : "\(m)分钟")
            return "到期 \(dateStr) · 剩余 \(leftStr)"
        }()

        return Text(text)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(urgent ? Color(red: 0.85, green: 0.28, blue: 0.24)
                                 : accent.opacity(0.92))
            )
    }
}

// MARK: - 封面图

struct CoverImageView: View {
    let urlString: String
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geo in
            Group {
                if let img = image {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.black.opacity(0.3)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .onAppear(perform: load)
    }

    private func load() {
        // base64
        if urlString.hasPrefix("data:image") {
            if let r = urlString.range(of: "base64,") {
                let b64 = String(urlString[r.upperBound...])
                if let d = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
                   let img = UIImage(data: d) {
                    image = img
                }
            }
            return
        }
        // http：相对路径要补全域名
        var full = urlString
        if full.hasPrefix("/") {
            full = "https://www.liangshukeji.uno" + full
        }
        guard let u = URL(string: full) else { return }
        URLSession.shared.dataTask(with: u) { data, _, _ in
            guard let data = data, let img = UIImage(data: data) else { return }
            DispatchQueue.main.async { image = img }
        }.resume()
    }
}

// MARK: - 自定义按钮

struct CustomButtonRow: View {
    let item: [String: String]
    let accent: Color
    let box: Color
    let text: Color

    var body: some View {
        Button {
            guard let urlStr = item["url"], !urlStr.isEmpty,
                  let url = URL(string: urlStr) else {
                // 没配链接：复制文字
                if let t = item["text"] { UIPasteboard.general.string = t }
                return
            }
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        } label: {
            Text(item["text"] ?? "")
                .font(.system(size: 15.5, weight: .medium))
                .foregroundStyle(accent)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(box)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }
}
