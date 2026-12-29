import SwiftUI
import PhotosUI
import ImageIO
import UniformTypeIdentifiers

private enum Animal: String, CaseIterable {
    case momo, penguin, shark, bee, caterpillar, frog, rooster, goat

    var name: String {
        switch self {
        case .momo: "黑猩猩"
        case .penguin: "企鹅"
        case .shark: "鲨鱼"
        case .bee: "蜜蜂"
        case .caterpillar: "毛毛虫"
        case .frog: "青蛙"
        case .rooster: "公鸡"
        case .goat: "山羊"
        }
    }
}

private enum AvatarPhoto {
    static let prefix = "data:image/jpeg;base64,"

    // Downsample before drawing. A fresh square bitmap omits the original photo's metadata.
    static func prepare(_ item: PhotosPickerItem) async throws -> String {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024
        ]
        guard let data = try await item.loadTransferable(type: Data.self),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let context = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw AccountError.rejected }
        let scale = 256 / CGFloat(min(image.width, image.height))
        let width = CGFloat(image.width) * scale, height = CGFloat(image.height) * scale
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: (256 - width) / 2, y: (256 - height) / 2, width: width, height: height))
        guard let square = context.makeImage() else { throw AccountError.rejected }
        for quality in [0.82, 0.65, 0.45] {
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw AccountError.rejected }
            CGImageDestinationAddImage(destination, square, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(destination), output.length <= 48 * 1024 {
                return prefix + output.base64EncodedString(options: [])
            }
        }
        throw AccountError.rejected
    }
}

struct MemberAvatar: View {
    let value: String?

    private var image: Image {
        if let value, value.hasPrefix(AvatarPhoto.prefix),
           let data = Data(base64Encoded: String(value.dropFirst(AvatarPhoto.prefix.count))),
           let photo = UIImage(data: data) {
            return Image(uiImage: photo)
        }
        let animal = Animal(rawValue: value ?? "") ?? .momo
        return Image("Avatar-\(animal.rawValue)")
    }

    var body: some View {
        image.resizable().scaledToFill().aspectRatio(1, contentMode: .fit)
            .clipShape(Circle()).accessibilityHidden(true)
    }
}

struct MemberEditor: View {
    @EnvironmentObject private var store: WorkoutStore
    @Environment(\.dismiss) private var dismiss
    let session: LoginSession
    let onboarding: Bool
    @State private var draft: MemberProfile
    @State private var photo: PhotosPickerItem?
    @State private var saving = false
    @State private var message: String?
    @FocusState private var editing: Bool

    init(session: LoginSession, member: MemberProfile, onboarding: Bool = false) {
        self.session = session
        self.onboarding = onboarding
        var draft = member
        if onboarding { draft.nickname = "" }
        if Animal(rawValue: member.avatar ?? "") == nil && member.avatar?.hasPrefix(AvatarPhoto.prefix) != true {
            draft.avatar = Animal.momo.rawValue
        }
        _draft = State(initialValue: draft)
    }

    private var canSave: Bool {
        guard !saving, photo == nil, draft.hasValidNickname else { return false }
        let current = store.accounts.active.member
        return onboarding || draft.normalizedNickname != current?.nickname || draft.avatar != current?.avatar
    }

    var body: some View {
        Page(title: onboarding ? "完善个人资料" : "编辑个人资料") {
            avatarPicker
            VStack(alignment: .leading, spacing: Spacing.related) {
                Subhead(title: "昵称（必填）", code: "\(draft.normalizedNickname.unicodeScalars.count) / 16")
                TextField("请输入昵称", text: $draft.nickname)
                    .textContentType(.nickname).autocorrectionDisabled()
                    .focused($editing).submitLabel(.done).fieldSurface()
                Note("1–16 个字符，至少包含一个文字或数字，也可使用空格、下划线、短横线和间隔号。")
            }
            VStack(spacing: Spacing.related) {
                Button(saving ? "正在保存…" : (onboarding ? "保存并进入蹲蹲" : "保存")) {
                    editing = false
                    Task { await save() }
                }.buttonStyle(PillStyle(fill: .volt)).disabled(!canSave)
                if onboarding {
                    Button("退出登录") { store.signOut() }
                        .frame(minHeight: 44).foregroundStyle(Color.muted)
                    if let error = store.accountMessage { Note(error) }
                }
            }.frame(maxWidth: .infinity)
        }
        .disabled(saving)
        .navigationBarBackButtonHidden(saving)
        .alert("个人资料", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var avatarPicker: some View {
        VStack(spacing: Spacing.related) {
            PhotosPicker(selection: $photo, matching: .images) {
                VStack(spacing: 0) {
                    MemberAvatar(value: draft.avatar).frame(width: 104, height: 104)
                    Label(photo == nil ? "从相册上传头像" : "正在处理…", systemImage: "photo")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
            }
            .buttonStyle(.plain)
            .task(id: photo) {
                guard let photo else { return }
                do {
                    let value = try await AvatarPhoto.prepare(photo)
                    guard !Task.isCancelled else { return }
                    draft.avatar = value
                } catch {
                    guard !Task.isCancelled else { return }
                    message = "无法读取这张照片，请重新选择。"
                }
                self.photo = nil
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 8) {
                ForEach(Animal.allCases, id: \.self) { animal in
                    let selected = draft.avatar == animal.rawValue
                    Button {
                        draft.avatar = animal.rawValue
                        editing = false
                    } label: {
                        MemberAvatar(value: animal.rawValue).padding(5)
                            .overlay {
                                if selected { Circle().strokeBorder(Color.ink, lineWidth: 2) }
                            }
                            .overlay(alignment: .bottomTrailing) {
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .symbolRenderingMode(.palette).foregroundStyle(Color.canvas, Color.ink)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(animal.name)头像")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.frame(maxWidth: 324)
        }
        .frame(maxWidth: .infinity)
        .disabled(photo != nil)
    }

    private func save() async {
        guard canSave else { return }
        saving = true
        defer { saving = false }
        draft.nickname = draft.normalizedNickname
        do {
            try await store.saveMember(draft, for: session)
            if !onboarding { dismiss() }
        } catch AccountError.conflict {
            message = onboarding ? "其他设备已更新资料，正在重新获取。" : "资料已在其他设备更新，请返回后重新编辑。"
        } catch AccountError.expired {
            return
        } catch AccountError.rejected {
            message = "未能保存头像和昵称，请稍后重试。"
        } catch {
            message = "请检查网络后重试。"
        }
    }
}
