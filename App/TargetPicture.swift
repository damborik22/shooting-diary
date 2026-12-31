import SwiftUI

/// A target with the shots on it. Fills the width it is given.
struct TargetPicture: View {
    @Environment(Store.self) private var store
    let target: Target
    var shots: [Shot] = []
    var dot: CGFloat = 13
    var shows = true

    var body: some View {
        Group {
            if target.picture == .photo, let photo = target.photo {
                PhotoView(name: photo).overlay { marks }
            } else if target.canTap {
                Canvas { context, size in draw(context, size.width) }.overlay { marks }
            } else {
                ZStack {
                    Color.raised
                    Image(systemName: "target").font(.system(size: 34, weight: .light)).foregroundStyle(Color.dim)
                }
            }
        }
        .aspectRatio(1 / max(0.2, target.canTap ? target.aspect : 1), contentMode: .fit)
        .accessibilityHidden(true)
    }

    private var marks: some View {
        Canvas { context, size in
            for (i, shot) in shots.enumerated() {
                guard let x = shot.x, let y = shot.y else { continue }
                let spot = CGRect(x: x * size.width - dot / 2, y: y * size.height - dot / 2, width: dot, height: dot)
                context.fill(Path(ellipseIn: spot.insetBy(dx: -1.5, dy: -1.5)), with: .color(.white))
                context.fill(Path(ellipseIn: spot), with: .color(Color(hex: 0x1A0E03)))
                context.fill(Path(ellipseIn: spot.insetBy(dx: 1.5, dy: 1.5)), with: .color(i == shots.count - 1 && shows ? Color(hex: 0xFF5A1F) : Color.orange))
            }
        }
    }

    private func draw(_ context: GraphicsContext, _ w: CGFloat) {
        let black = Color(hex: 0x1C1C1A), paper = Color(hex: 0xEDEDE6)
        let middle = CGPoint(x: target.centerX * w, y: target.centerY * w * target.aspect)
        func circle(_ radius: Double) -> Path { Path(ellipseIn: CGRect(x: middle.x - radius * w, y: middle.y - radius * w, width: 2 * radius * w, height: 2 * radius * w)) }
        func fill(_ color: Color) { context.fill(Path(CGRect(x: 0, y: 0, width: w, height: w * target.aspect)), with: .color(color)) }
        func label(_ zone: Int, _ at: CGPoint, _ color: Color, _ size: CGFloat, _ turn: Double = 0) {
            guard w > 150 else { return }
            var context = context
            context.translateBy(x: at.x, y: at.y)
            context.rotate(by: .degrees(turn))
            context.draw(Text("\(zone)").font(.custom("Barlow-SemiBold", fixedSize: size * w)).foregroundStyle(color), at: .zero)
        }
        let line = max(0.5, w / 320), rings = target.rings
        switch target.picture {
        case .pistol, .pistolNegative:
            let (outer, inner) = target.picture == .pistol ? (paper, black) : (black, paper)
            fill(Color(hex: 0xD9D9D0))
            for ring in rings {
                context.fill(circle(ring.radius), with: .color(ring.zone >= 7 ? inner : outer))
                context.stroke(circle(ring.radius), with: .color(ring.zone >= 7 ? outer : inner), lineWidth: line)
            }
            context.stroke(circle(target.innerTen), with: .color(outer), lineWidth: line)
            for (ring, next) in zip(rings, rings.dropFirst()) {
                label(ring.zone, CGPoint(x: middle.x + (ring.radius + next.radius) / 2 * w, y: middle.y), ring.zone >= 7 ? outer : inner, 0.028)
            }
        case .prone:
            fill(Color(hex: 0xF4F4EE))
            var figure = Path()
            for part in Target.proneFigure { figure.addRect(CGRect(x: part.0 * w, y: part.1 * w, width: (part.2 - part.0) * w, height: (part.3 - part.1) * w)) }
            context.fill(figure, with: .color(Color(hex: 0x857B33)))
            var inside = context
            inside.clip(to: figure)
            for ring in rings { inside.stroke(circle(ring.radius), with: .color(.white), lineWidth: 1.5 * line) }
            var marks: [(Int, Double)] = zip(rings, rings.dropFirst()).map { ($0.zone, ($0.radius + $1.radius) / 2) }
            marks.append((target.topZone, 0))
            if let rest = target.restZone { marks.append((rest, 0.52)) }
            for (zone, away) in marks {
                label(zone, CGPoint(x: middle.x - away * 0.7071 * w, y: middle.y + away * 0.7071 * w), .white, 0.041, zone == target.topZone ? 0 : -45)
            }
        case .rifle:
            fill(paper)
            context.fill(circle(0.3412), with: .color(black))
            for ring in rings { context.stroke(circle(ring.radius), with: .color(ring.radius < 0.3412 ? paper : black), lineWidth: line) }
        case .photo, .none: break
        }
    }
}

/// A photo from the diary's folder
struct PhotoView: View {
    @Environment(Store.self) private var store
    let name: String
    var fills = false
    @State private var image: UIImage?

    var body: some View {
        Color.raised
            .overlay {
                if let image { Image(uiImage: image).resizable().aspectRatio(contentMode: fills ? .fill : .fit) }
            }
            .clipped()
            .task(id: "\(name) \(image == nil ? store.photosArrived : 0)") {
                let url = store.url(name)
                image = await Task.detached { UIImage(contentsOfFile: url.path)?.preparingForDisplay() }.value
            }
    }
}

/// Offers the camera and the photo library
struct PhotoButton<Label: View>: View {
    let add: (UIImage) -> Void
    @ViewBuilder var label: Label
    @State private var source: Source?
    enum Source: String, Identifiable { case camera, library; var id: String { rawValue } }

    var body: some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) { Button("Vyfotit", systemImage: "camera") { source = .camera } }
            Button("Vybrat z fotek", systemImage: "photo") { source = .library }
        } label: { label }
        .fullScreenCover(item: $source) { source in
            ImagePicker(source: source == .camera ? .camera : .photoLibrary, done: { image in
                self.source = nil
                if let image { add(image) }
            })
            .ignoresSafeArea()
        }
    }
}

private struct ImagePicker: UIViewControllerRepresentable {
    let source: UIImagePickerController.SourceType
    let done: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = source
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}

/// Small pictures in a line, each opens large and can be deleted
struct PhotoStrip: View {
    @Environment(Store.self) private var store
    @Binding var photos: [String]
    @State private var open: Shown?
    struct Shown: Identifiable { let id: String }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(photos, id: \.self) { name in
                    Button { open = Shown(id: name) } label: { PhotoView(name: name, fills: true).frame(width: 104, height: 76).clipShape(.rect(cornerRadius: 14)) }
                        .buttonStyle(.plain).accessibilityLabel("Fotka")
                }
                PhotoButton { image in if let name = store.add(image) { photos.append(name) } } label: {
                    VStack(spacing: 2) { Image(systemName: "camera"); Text("Přidat fotku").font(.text(14, .semibold)) }
                        .foregroundStyle(Color.link).frame(width: 116, height: 76)
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.hairline))
                }
            }
        }
        .sheet(item: $open) { shown in
            NavigationStack {
                PhotoView(name: shown.id).ignoresSafeArea(edges: .bottom).background(Color.ground)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Zavřít") { open = nil } }
                        ToolbarItem(placement: .destructiveAction) {
                            Button("Smazat", systemImage: "trash", role: .destructive) { photos.removeAll { $0 == shown.id }; open = nil }
                        }
                    }
            }
        }
    }
}
