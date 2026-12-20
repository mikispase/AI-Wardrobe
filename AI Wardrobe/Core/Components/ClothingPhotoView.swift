import SwiftUI

struct ClothingPhotoView: View {
    let item: ClothingItem
    let images: any ImageStoring
    var showsOriginalWhenCutoutMissing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = ClothingPhotoModel()

    private var path: String? {
        item.cutoutPath ?? (showsOriginalWhenCutoutMissing ? item.imagePath : nil)
    }

    var body: some View {
        GeometryReader { geometry in
            Group {
                if let photo = model.photo, path != nil {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(systemName: "hanger")
                        .font(.title)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .background(.quaternary.opacity(0.6))
        .clipShape(.rect(cornerRadius: 16))
        .accessibilityHidden(true)
        .animation(reduceMotion ? nil : .easeIn(duration: 0.16), value: model.photo != nil)
        .task(id: path) { await model.load(path.map { images.url(for: $0) }) }
    }
}
