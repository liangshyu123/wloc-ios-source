//
//  RevokeNoticeView.swift
//  授权终止提示：第一层弹窗
//
//  规则：
//   · 显示终止原因（到期 / 删卡 / 封禁 / 踢下线）
//   · 显示后台配置的客服联系方式，可一键复制
//   · 可以关闭——关闭后自动弹出卡密验证页（不可关闭）
//

import SwiftUI
import UIKit

/// 授权终止原因
public enum RevokeReason: String, Sendable {
    case expired      = "卡密已到期"
    case keyDeleted   = "卡密已被删除"
    case banned       = "账号已被封禁"
    case kicked       = "账号已被下线"

    /// 副标题说明
    public var detail: String {
        switch self {
        case .expired:    return "当前卡密已到期，续费后可继续使用。"
        case .keyDeleted: return "该卡密已被管理员删除，请重新购买或联系客服。"
        case .banned:     return "账号因违规已被暂停使用，如有疑问请联系客服。"
        case .kicked:     return "账号已在其他设备登录，或被管理员强制下线。"
        }
    }

    public var icon: String {
        switch self {
        case .expired:    return "clock.badge.exclamationmark"
        case .keyDeleted: return "trash.fill"
        case .banned:     return "lock.shield.fill"
        case .kicked:     return "iphone.slash"
        }
    }

    /// 从服务端错误码映射
    public static func from(code: String) -> RevokeReason? {
        switch code {
        case "EXPIRED":                          return .expired
        case "KEY_NOT_FOUND", "KEY_REVOKED":     return .keyDeleted
        case "KEY_BANNED", "KEY_DISABLED":       return .banned
        case "SESSION_INVALID":                  return .kicked
        default:                                 return nil
        }
    }
}

public struct RevokeNoticeView: View {

    public let reason: RevokeReason
    public let serverMessage: String?
    public let onClose: () -> Void

    @ObservedObject private var gate = LicenseGate.shared

    public init(reason: RevokeReason, serverMessage: String? = nil, onClose: @escaping () -> Void) {
        self.reason = reason
        self.serverMessage = serverMessage
        self.onClose = onClose
    }

    // MARK: - 联系方式（后台配置优先）

    private var rawContact: String { gate.uiContact }

    private var qq: String {
        if let r = rawContact.range(of: #"\d{5,12}"#, options: .regularExpression) {
            return String(rawContact[r])
        }
        return "365326202"
    }

    private var wechat: String { "chendaliang99" }

    private var contactText: String {
        rawContact.isEmpty ? "客服 QQ：\(qq)" : rawContact
    }

    // MARK: - 视图

    public var body: some View {
        ZStack {
            Color.black.opacity(0.72)
                .ignoresSafeArea()
                .onTapGesture { }

            VStack(spacing: 0) {
                // 图标
                ZStack {
                    Circle()
                        .fill(Color(red: 1.0, green: 0.27, blue: 0.23).opacity(0.15))
                        .frame(width: 84, height: 84)
                    Image(systemName: reason.icon)
                        .font(.system(size: 38, weight: .semibold))
                        .foregroundStyle(Color(red: 1.0, green: 0.27, blue: 0.23))
                }
                .padding(.top, 28)

                Text(reason.rawValue)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.primary)
                    .padding(.top, 16)

                Text(serverMessage?.isEmpty == false ? serverMessage! : reason.detail)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(5)
                    .padding(.horizontal, 26)
                    .padding(.top, 10)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()
                    .padding(.horizontal, 26)
                    .padding(.top, 18)

                // 联系方式
                VStack(spacing: 10) {
                    contactRow(
                        icon: "message.fill",
                        label: "客服 QQ",
                        value: qq,
                        color: Color(red: 0.04, green: 0.52, blue: 1.0),
                        action: {
                            UIPasteboard.general.string = qq
                            if let url = URL(string: "mqq://im/chat?chat_type=wpa&uin=\(qq)&version=1&src_type=web") {
                                UIApplication.shared.open(url)
                            }
                        }
                    )

                    if !wechat.isEmpty {
                        contactRow(
                            icon: "bubble.left.and.bubble.right.fill",
                            label: "客服微信",
                            value: wechat,
                            color: Color(red: 0.19, green: 0.82, blue: 0.35),
                            action: {
                                UIPasteboard.general.string = wechat
                                if let url = URL(string: "weixin://") {
                                    UIApplication.shared.open(url)
                                }
                            }
                        )
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 16)

                Text("点击即可复制")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 8)

                // 关闭按钮
                Button {
                    
                    onClose()
                } label: {
                    Text("我知道了")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0.24, green: 0.42, blue: 0.95),
                                         Color(red: 0.45, green: 0.29, blue: 0.92)],
                                startPoint: .leading, endPoint: .trailing
                            ),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 22)
                .padding(.top, 20)
                .padding(.bottom, 24)
            }
            .frame(maxWidth: 340)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color(uiColor: .systemBackground))
            )
            .shadow(color: .black.opacity(0.2), radius: 24, y: 8)
            .padding(.horizontal, 28)
        }
        .contentShape(Rectangle())
        .onTapGesture { }   // 吞掉背景点击，避免误关
    }

    private func contactRow(icon: String, label: String, value: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(label)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.primary)
                }

                Spacer(minLength: 0)

                Image(systemName: "doc.on.doc")
                    .font(.system(size: 13))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemBackground))
            )
        }
        .buttonStyle(.plain)
    }
}
