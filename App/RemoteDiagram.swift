import SwiftUI

extension RemoteKey.Role {
    var color: Color {
        switch self {
        case .voice: return .purple
        case .send: return .orange
        case .navigation: return .blue
        case .editing: return Color(red: 0.10, green: 0.62, blue: 0.50)
        case .native: return .secondary
        }
    }

    func label(_ language: InterfaceLanguage) -> String {
        switch self {
        case .voice: return language.text("语音", "Voice")
        case .send: return language.text("发送", "Send")
        case .navigation: return language.text("导航", "Move")
        case .editing: return language.text("编辑", "Edit")
        case .native: return language.text("原功能", "Native")
        }
    }
}

extension RemoteKey {
    func name(_ language: InterfaceLanguage, _ profile: RemoteProfile) -> String {
        switch self {
        case .voice: return language.text("语音键", "Voice")
        case .center: return "OK"
        case .direction(.up): return language.text("上键", "Up")
        case .direction(.down): return language.text("下键", "Down")
        case .direction(.left): return language.text("左键", "Left")
        case .direction(.right): return language.text("右键", "Right")
        case .mapped(let button): return button.label(in: language, chromecast: profile == .chromecast)
        }
    }

    func symbol(_ profile: RemoteProfile) -> String {
        switch self {
        case .voice: return "mic.fill"
        case .center: return "return"
        case .direction(.up): return "chevron.up"
        case .direction(.down): return "chevron.down"
        case .direction(.left): return "chevron.left"
        case .direction(.right): return "chevron.right"
        case .mapped(.home): return "house.fill"
        case .mapped(.back): return "arrow.uturn.backward"
        case .mapped(.menu): return profile == .chromecast ? "speaker.slash.fill" : "line.3.horizontal"
        case .mapped(.tv): return "tv"
        case .mapped(.volumeUp): return "plus"
        case .mapped(.volumeDown): return "minus"
        }
    }
}

struct RemoteDiagram: View {
    let profile: RemoteProfile
    let language: InterfaceLanguage
    let settings: ButtonSettings
    let pressed: RemoteKey?
    @Binding var selected: RemoteKey
    @Environment(\.colorScheme) private var scheme

    private func key(_ key: RemoteKey, size: CGFloat = 39) -> some View {
        let color = key.role(settings).color
        let active = pressed == key
        return Button {
            selected = key
        } label: {
            Group {
                if key == .center { Text("OK").font(.system(size: 15, weight: .bold, design: .rounded)) }
                else { Image(systemName: key.symbol(profile)).font(.system(size: 16, weight: .semibold)) }
            }
            .foregroundStyle(active ? Color.white : color)
            .frame(width: size, height: size)
            .background(color.opacity(active ? 1 : 0.13), in: Circle())
            .overlay(Circle().stroke(color, lineWidth: selected == key ? 2 : 0))
            .shadow(color: color.opacity(active ? 0.55 : 0), radius: 7)
            .scaleEffect(active ? 0.93 : 1)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(key.name(language, profile))
        .accessibilityAddTraits(selected == key ? .isSelected : [])
        .help(key.name(language, profile))
    }

    private var pad: some View {
        ZStack {
            Circle().fill(Color.secondary.opacity(0.08))
            key(.direction(.up), size: 32).offset(y: -42)
            key(.direction(.down), size: 32).offset(y: 42)
            key(.direction(.left), size: 32).offset(x: -42)
            key(.direction(.right), size: 32).offset(x: 42)
            key(.center, size: 46)
        }.frame(width: 124, height: 124)
    }

    private func caption(_ key: RemoteKey, leading: Bool) -> some View {
        let color = key.role(settings).color
        let title: String
        if case .mapped(let button) = key { title = settings[button].label(in: language) }
        else { title = language.text("按住说话", "Speak") }
        return HStack(spacing: 4) {
            if !leading { Rectangle().fill(color.opacity(0.55)).frame(width: 13, height: 1) }
            Text(title).font(.caption.weight(.medium)).lineLimit(2)
                .multilineTextAlignment(leading ? .trailing : .leading)
                .minimumScaleFactor(0.85)
            if leading { Rectangle().fill(color.opacity(0.55)).frame(width: 13, height: 1) }
        }
        .frame(width: 84, alignment: leading ? .trailing : .leading)
        .offset(x: leading ? -108 : 108)
        .allowsHitTesting(false)
    }

    var body: some View {
        VStack(spacing: 12) {
            if profile.centerKey != nil { pad }
            ForEach(profile.keyRows.indices, id: \.self) { index in
                let row = profile.keyRows[index]
                HStack(spacing: 21) {
                    ForEach(row, id: \.self) { item in key(item) }
                }
                .frame(width: 124)
                .overlay {
                    if let first = row.first { caption(first, leading: true) }
                    if row.count > 1, let last = row.last { caption(last, leading: false) }
                }
            }
        }
        .padding(.horizontal, 11).padding(.vertical, 16)
        .background {
            Capsule(style: .circular)
                .fill(LinearGradient(colors: scheme == .dark ? [Color(white: 0.24), Color(white: 0.15)] :
                                     [.white, Color(white: 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.13), radius: 12, y: 6)
        }
        .overlay(Capsule(style: .circular).stroke(.primary.opacity(0.08)))
        .animation(.easeOut(duration: 0.12), value: pressed)
    }
}
