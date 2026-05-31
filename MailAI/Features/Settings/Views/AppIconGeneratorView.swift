import SwiftUI

// MARK: - App Icon 生成器视图

struct AppIconGeneratorView: View {
    @State private var selectedDesign = 0
    @State private var iconColor = Color.blue
    @State private var showExportOptions = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // 设计选择器
                designSelector

                // 图标预览
                iconPreview

                // 颜色选择器
                colorPicker

                // 尺寸信息
                sizeInfo

                // 导出按钮
                exportButton
            }
            .padding()
        }
        .navigationTitle("App Icon 设计")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - 设计选择器

    private var designSelector: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("选择设计风格")
                .font(.headline)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(0..<iconDesigns.count, id: \.self) { index in
                        DesignThumbnail(
                            design: iconDesigns[index],
                            isSelected: selectedDesign == index
                        ) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedDesign = index
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 图标预览

    private var iconPreview: some View {
        VStack(spacing: 16) {
            Text("预览")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)

            ZStack {
                // 背景
                RoundedRectangle(cornerRadius: 22)
                    .fill(Color(.systemBackground))
                    .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 5)

                // 图标
                AppIconDesign(design: iconDesigns[selectedDesign], color: iconColor, size: 180)
            }
            .frame(width: 200, height: 200)
        }
    }

    // MARK: - 颜色选择器

    private var colorPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("主题颜色")
                .font(.headline)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                ForEach(iconColors, id: \.self) { color in
                    Circle()
                        .fill(color)
                        .frame(width: 44, height: 44)
                        .overlay(
                            Circle()
                                .stroke(iconColor == color ? Color.primary : Color.clear, lineWidth: 3)
                        )
                        .overlay(
                            Circle()
                                .stroke(Color(.separator), lineWidth: 0.5)
                        )
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                iconColor = color
                            }
                        }
                }
            }
        }
    }

    // MARK: - 尺寸信息

    private var sizeInfo: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("所需尺寸")
                .font(.headline)

            VStack(alignment: .leading, spacing: 8) {
                sizeRow(name: "App Store", size: "1024 × 1024")
                sizeRow(name: "iPhone通知", size: "60 × 60 @3x")
                sizeRow(name: "iPhone设置", size: "58 × 58 @3x")
                sizeRow(name: "iPhone Spotlight", size: "80 × 80 @3x")
                sizeRow(name: "iPad App", size: "167 × 167 @2x")
            }
            .padding()
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private func sizeRow(name: String, size: String) -> some View {
        HStack {
            Text(name)
                .font(.subheadline)
            Spacer()
            Text(size)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - 导出按钮

    private var exportButton: some View {
        VStack(spacing: 12) {
            Button(action: { showExportOptions = true }) {
                HStack {
                    Image(systemName: "square.and.arrow.up")
                    Text("导出图标")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.accentColor)
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            Text("导出后请使用 Xcode 的 Asset Catalog 导入")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .sheet(isPresented: $showExportOptions) {
            IconExportView(design: iconDesigns[selectedDesign], color: iconColor)
        }
    }
}

// MARK: - 设计缩略图

struct DesignThumbnail: View {
    let design: IconDesign
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(.secondarySystemBackground))

                AppIconDesign(design: design, color: .blue, size: 60)
            }
            .frame(width: 80, height: 80)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 3)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - App Icon 设计

struct AppIconDesign: View {
    let design: IconDesign
    let color: Color
    let size: CGFloat

    var body: some View {
        ZStack {
            // 背景渐变
            LinearGradient(
                colors: [color, color.opacity(0.7)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // 形状
            design.shape(size)
                .foregroundColor(.white)
                .opacity(0.95)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.18))
    }
}

// MARK: - 导出视图

struct IconExportView: View {
    @Environment(\.dismiss) private var dismiss
    let design: IconDesign
    let color: Color

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                // 大预览
                ZStack {
                    RoundedRectangle(cornerRadius: 22)
                        .fill(Color(.systemBackground))
                        .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 5)

                    AppIconDesign(design: design, color: color, size: 200)
                }
                .frame(width: 240, height: 240)

                // 说明
                VStack(alignment: .leading, spacing: 16) {
                    Text("导出步骤")
                        .font(.headline)

                    exportStep(number: 1, text: "截图或右键保存上方图标")
                    exportStep(number: 2, text: "使用 Preview 或 Photoshop 调整尺寸")
                    exportStep(number: 3, text: "打开 Assets.xcassets → AppIcon")
                    exportStep(number: 4, text: "拖拽图片到对应尺寸位置")
                }
                .padding()
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))

                Spacer()
            }
            .padding()
            .navigationTitle("导出 App Icon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func exportStep(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(.white)
                .frame(width: 24, height: 24)
                .background(Color.accentColor)
                .clipShape(Circle())

            Text(text)
                .font(.subheadline)
        }
    }
}

// MARK: - 图标设计数据

struct IconDesign: Identifiable {
    let id = UUID()
    let name: String
    let shape: (CGFloat) -> AnyView

    init(name: String, @ViewBuilder shape: @escaping (CGFloat) -> some View) {
        self.name = name
        self.shape = { size in AnyView(shape(size)) }
    }
}

// 邮件 + AI 图标
func mailAIEnvelope(size: CGFloat) -> some View {
    let scale = size / 100
    return ZStack {
        // 信封
        Image(systemName: "envelope.fill")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 55 * scale, height: 40 * scale)

        // AI 脑形
        Image(systemName: "brain.head.profile")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 35 * scale, height: 30 * scale)
            .offset(x: 25 * scale, y: -25 * scale)
    }
}

// 邮件 + 星星图标
func mailStarEnvelope(size: CGFloat) -> some View {
    ZStack {
        Image(systemName: "envelope.fill")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size * 0.55, height: size * 0.4)

        Image(systemName: "star.fill")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size * 0.25, height: size * 0.25)
            .offset(x: size * 0.22, y: -size * 0.22)
    }
}

// 简洁信封图标
func simpleEnvelope(size: CGFloat) -> some View {
    Image(systemName: "envelope.badge.shield.half.filled")
        .resizable()
        .aspectRatio(contentMode: .fit)
        .frame(width: size * 0.6, height: size * 0.6)
}

// AI 邮件机器人图标
func aiRobotEnvelope(size: CGFloat) -> some View {
    ZStack {
        Image(systemName: "envelope.fill")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size * 0.55, height: size * 0.4)

        Image(systemName: "cpu")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size * 0.3, height: size * 0.3)
            .offset(x: size * 0.2, y: -size * 0.25)
    }
}

// 盾牌邮件图标
func shieldMailEnvelope(size: CGFloat) -> some View {
    ZStack {
        Image(systemName: "envelope.fill")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size * 0.5, height: size * 0.35)

        Image(systemName: "shield.lefthalf.filled")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size * 0.5, height: size * 0.5)
            .offset(x: -size * 0.1, y: size * 0.15)
            .opacity(0.3)
    }
}

// 极简邮件图标
func minimalEnvelope(size: CGFloat) -> some View {
    ZStack {
        RoundedRectangle(cornerRadius: size * 0.08)
            .stroke(lineWidth: size * 0.05)
            .frame(width: size * 0.55, height: size * 0.4)

        Image(systemName: "envelope")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size * 0.35, height: size * 0.25)
    }
}

// 图标设计列表
let iconDesigns: [IconDesign] = [
    IconDesign(name: "邮件 + AI") { size in mailAIEnvelope(size: size) },
    IconDesign(name: "邮件 + 星星") { size in mailStarEnvelope(size: size) },
    IconDesign(name: "盾牌邮件") { size in shieldMailEnvelope(size: size) },
    IconDesign(name: "AI 机器人") { size in aiRobotEnvelope(size: size) },
    IconDesign(name: "极简邮件") { size in minimalEnvelope(size: size) },
    IconDesign(name: "简洁图标") { size in simpleEnvelope(size: size) }
]

// 颜色列表
let iconColors: [Color] = [
    .blue,
    .purple,
    .green,
    .orange,
    .red,
    .pink,
    .indigo,
    .cyan,
    .mint,
    .teal,
    .brown,
    .gray
]

// MARK: - 预览

#Preview {
    NavigationStack {
        AppIconGeneratorView()
    }
}
