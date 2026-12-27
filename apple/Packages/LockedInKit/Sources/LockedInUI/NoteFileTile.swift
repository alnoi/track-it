import Foundation
import LockedInDomain
import LockedInData
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct NoteFileTile: View {
  let model: AppModel
  let attachment: NoteImage
  let commentID: UUID?
  @State private var loading = false
  @State private var interaction = NoteAttachmentInteraction()
  @State private var previewFile: URL?
  @State private var exportData: Data?
  @State private var exporting = false
  @State private var error: String?
  @ViewBuilder private var label: some View {
    if attachment.isPreviewImage {
      NoteImageThumbnail(model: model, image: attachment, commentID: commentID)
    } else {
      HStack(spacing: 8) {
        if loading { ProgressView().controlSize(.small) }
        else { Image(systemName: "doc.fill").font(.title3).foregroundStyle(Color.accent) }
        VStack(alignment: .leading, spacing: 3) {
          Text(attachment.fileName).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.middle)
          Text(ByteCountFormatter.string(fromByteCount: Int64(attachment.byteSize), countStyle: .file))
            .font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.padding(10).padding(.trailing, 10).frame(width: 190, height: 66)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
        .contentShape(RoundedRectangle(cornerRadius: 9))
    }
  }

  var body: some View {
    Button { load(export: false) } label: { label }
      .buttonStyle(.plain).disabled(loading).help(attachment.fileName)
      .contextMenu {
        Button("Сохранить файл…", systemImage: "square.and.arrow.down") { load(export: true) }
      }
      #if os(macOS)
      .quickLookPreview($previewFile)
      #else
      .sheet(isPresented: Binding(get: { previewFile != nil }, set: { if !$0 { previewFile = nil } })) {
        if let previewFile {
          AttachmentQuickLook(url: previewFile)
            .presentationDragIndicator(.visible)
            .presentationContentInteraction(.resizes)
        }
      }
      #endif
      .onChange(of: previewFile) { _, value in if value == nil && !exporting { interaction.end() } }
      .onChange(of: exporting) { _, value in if !value && previewFile == nil { interaction.end() } }
      .onDisappear { interaction.end() }
      .fileExporter(isPresented: $exporting, document: NoteFileDocument(data: exportData ?? Data()),
        contentType: .data, defaultFilename: attachment.fileName) { result in
          if case .failure(let failure) = result { error = UserFacingErrors.message(failure) }
          exportData = nil
        }
      .alert("Не удалось открыть вложение", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
        Button("Закрыть", role: .cancel) { error = nil }
      } message: { Text(error ?? "") }
  }
  private func load(export: Bool) {
    guard !loading else { return }
    loading = true
    interaction.begin()
    Task {
      defer { loading = false; if !exporting && previewFile == nil { interaction.end() } }
      do {
        let data = try await model.noteImageData(attachment, commentID: commentID)
        if export { exportData = data; exporting = true; return }
        let directory = FileManager.default.temporaryDirectory
          .appendingPathComponent("TrackIt/NoteAttachments/" + attachment.id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
          attributes: [.posixPermissions: 0o700])
        let name = (attachment.fileName as NSString).lastPathComponent
        let url = directory.appendingPathComponent(name.isEmpty || name == "." || name == ".." ? "attachment" : name)
        try data.write(to: url, options: .atomic)
        previewFile = url
      } catch { self.error = UserFacingErrors.message(error) }
    }
  }
}

private struct NoteFileDocument: FileDocument {
  static var readableContentTypes: [UTType] { [.data] }
  let data: Data
  init(data: Data) { self.data = data }
  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents else { throw RequestFailure.invalidAttachment }
    self.data = data
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}

#if os(iOS)
private struct AttachmentQuickLook: UIViewControllerRepresentable {
  let url: URL
  @Environment(\.dismiss) private var dismiss

  func makeCoordinator() -> Coordinator { Coordinator(url: url) }

  func makeUIViewController(context: Context) -> UINavigationController {
    let viewer = QLPreviewController()
    viewer.dataSource = context.coordinator
    viewer.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .done,
      primaryAction: UIAction { _ in dismiss() })
    return UINavigationController(rootViewController: viewer)
  }

  func updateUIViewController(_ controller: UINavigationController, context: Context) {}

  final class Coordinator: NSObject, QLPreviewControllerDataSource {
    let url: URL
    init(url: URL) { self.url = url }
    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
      url as NSURL
    }
  }
}
#endif
