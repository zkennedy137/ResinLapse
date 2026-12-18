import SwiftUI

enum ImageSort: String, CaseIterable, Identifiable {
    case newest = "Newest to oldest"
    case oldest = "Oldest to newest"
    case name = "Name"

    var id: String { rawValue }
}

/// The sidebar of images captured so far (a side column on iPad, a sheet on iPhone).
struct ImagesPanel: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("imageSort") private var sortRaw = ImageSort.newest.rawValue
    @State private var selected: CapturedImage?

    private var sort: ImageSort { ImageSort(rawValue: sortRaw) ?? .newest }

    private var sorted: [CapturedImage] {
        switch sort {
        case .newest: return model.images.sorted { ($0.mtime, $0.id) > ($1.mtime, $1.id) }
        case .oldest: return model.images.sorted { ($0.mtime, $0.id) < ($1.mtime, $1.id) }
        case .name: return model.images.sorted { $0.id < $1.id }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Images").font(.headline)
                if !model.images.isEmpty {
                    Text("(\(model.images.count))").foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Sort images", selection: $sortRaw) {
                    ForEach(ImageSort.allCases) { option in
                        Text(option.rawValue).tag(option.rawValue)
                    }
                }
                .pickerStyle(.menu)
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            Divider()

            if model.images.isEmpty {
                Text("No images yet. Images appear here while a time lapse is recording.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 10) {
                        ForEach(sorted) { image in
                            Button {
                                selected = image
                            } label: {
                                thumbnail(image)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(10)
                }
            }
        }
        .sheet(item: $selected) { image in
            ImageViewer(image: image)
        }
    }

    private func thumbnail(_ image: CapturedImage) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Color(.secondarySystemFill)
                .aspectRatio(4.0 / 3.0, contentMode: .fit)
                .overlay {
                    if let server = model.server {
                        AsyncImage(url: server.thumbnailURL(image)) { loaded in
                            loaded.resizable().scaledToFill()
                        } placeholder: {
                            Color.clear
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
            Text(image.name)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityLabel("\(image.name), \(image.date.formatted(date: .abbreviated, time: .shortened))")
    }
}

/// One captured image at full size.
struct ImageViewer: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let image: CapturedImage

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let server = model.server {
                    AsyncImage(url: server.imageURL(image)) { phase in
                        switch phase {
                        case .success(let loaded):
                            loaded.resizable().scaledToFit()
                        case .failure:
                            Text("This image is no longer available. It may have been deleted after the video was built.")
                                .font(.subheadline)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.white)
                                .padding()
                        default:
                            ProgressView().tint(.white)
                        }
                    }
                }
            }
            .navigationTitle(image.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
