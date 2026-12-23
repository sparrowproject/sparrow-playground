#if os(macOS)
import Combine
import WebKit

final class WrappedDownload: NSObject, WebDownload {
  init(download: WKDownload) {
    self.download = download
    super.init()

    download.delegate = self

    setUpObservers()
  }

  let model = WebDownloadModel()

  func cancel() {
    guard model.status != .completed else { return }

    download.cancel()

    model.status = .cancelled
  }

  private let download: WKDownload
  private var bag = Set<AnyCancellable>()

  private func setUpObservers() {
    let progress = download.progress

    progress.publisher(for: \.completedUnitCount, options: [.initial, .new])
      .sink { [model] in
        model.bytesReceived = $0
      }
      .store(in: &bag)

    progress.publisher(for: \.totalUnitCount, options: [.initial, .new])
      .sink { [model] in
        print(">>> totalUnitCount: \($0)")
        model.totalBytesToReceive = $0
      }
      .store(in: &bag)
  }
}

extension WrappedDownload: WKDownloadDelegate {
  func download(
    _ download: WKDownload,
    decideDestinationUsing response: URLResponse,
    suggestedFilename: String,
    completionHandler: @escaping @MainActor @Sendable (URL?) -> Void
  ) {
    print(">>> download decideDestinationUsing, suggestedFilename: \(suggestedFilename)")

    let fileLocation: URL
    do {
      // TODO: Call this on a background thread instead!
      fileLocation = try buildFileLocation(using: suggestedFilename)
    } catch {
      completionHandler(nil)
      model.status = .failed
      return
    }

    completionHandler(fileLocation)

    model.status = .downloading
    model.fileLocation = fileLocation
  }

  func downloadDidFinish(_ download: WKDownload) {
    print(">>> downloadDidFinish")
    model.status = .completed
  }

  func download(
    _ download: WKDownload,
    didFailWithError error: any Error,
    resumeData: Data?
  ) {
    print(">>> download didFailWithError: \(error)")
    model.status = .failed
  }
}

final class DataDownload: WebDownload {
  init(
    data: Data,
    suggestedFilename: String,
    sourceURL: URL,
  ) {
    model.totalBytesToReceive = Int64(data.count)
    model.status = .downloading

    let complete = { @MainActor [weak self] (fileLocation: URL?) in
      guard let self else { return }
      guard model.status == .downloading else { return }

      if let fileLocation {
        model.fileLocation = fileLocation
        model.status = .completed
        model.bytesReceived = Int64(data.count)
      } else {
        model.status = .failed
      }
    }

    DispatchQueue.global().async {
      do {
        let url = try writeDataToDownloadsFile(data: data, suggestedFilename: suggestedFilename)
        Task { @MainActor in
          complete(url)
        }
      } catch {
        print(">>> writing data to downloads file failed, error: \(error)")
        Task { @MainActor in
          complete(nil)
        }
      }
    }
  }

  let model = WebDownloadModel()

  func cancel() {
    guard model.status != .completed else { return }

    model.status = .cancelled
  }
}

private func buildFileLocation(using suggestedFilename: String) throws -> URL {
  let fileManager = FileManager.default
  let downloadsURL = try fileManager.url(
    for: .downloadsDirectory,
    in: .userDomainMask,
    appropriateFor: nil,
    create: false
  )

  let originalURL = downloadsURL.appendingPathComponent(suggestedFilename)
  let fileExtension = originalURL.pathExtension
  let basename = originalURL.deletingPathExtension().lastPathComponent
  var result = originalURL
  var suffix = 1

  while fileManager.fileExists(atPath: result.path) {
    result = downloadsURL.appendingPathComponent("\(basename) (\(suffix))")
    if !fileExtension.isEmpty {
      result.appendPathExtension(fileExtension)
    }
    suffix += 1
  }

  return result
}

private func writeDataToDownloadsFile(data: Data, suggestedFilename: String) throws -> URL {
  let url = try buildFileLocation(using: suggestedFilename)
  try data.write(to: url)
  return url
}

#endif
