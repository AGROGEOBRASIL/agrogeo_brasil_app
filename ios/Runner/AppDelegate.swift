import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  // Canal para arquivos abertos pelo "Abrir com" do sistema (PDF/KML).
  private let channelName = "agrogeo_brasil_app/incoming_files"
  private var methodChannel: FlutterMethodChannel?
  private var pendingFilePath: String?
  private var initialConsumed = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      let ch = FlutterMethodChannel(
        name: channelName, binaryMessenger: controller.binaryMessenger)
      ch.setMethodCallHandler { [weak self] call, result in
        if call.method == "getInitialFile" {
          self?.initialConsumed = true
          result(self?.pendingFilePath)
          self?.pendingFilePath = nil
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
      methodChannel = ch
    }

    // Cold start: alguns casos chegam pela launchOptions.
    if let url = launchOptions?[.url] as? URL, let path = copyToCache(url) {
      pendingFilePath = path
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // "Abrir em..." de outro app entrega o documento aqui (cold e warm).
  override func application(
    _ app: UIApplication, open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if let path = copyToCache(url) {
      if initialConsumed, let ch = methodChannel {
        // App já rodando: entrega direto ao Flutter.
        ch.invokeMethod("onFile", arguments: path)
      } else {
        // Cold start: o Flutter ainda vai chamar getInitialFile.
        pendingFilePath = path
      }
      return true
    }
    // Não é um arquivo que tratamos (ex.: deep link de plugin) — repassa.
    return super.application(app, open: url, options: options)
  }

  /// Copia o documento para `tmp/incoming/<nome>` e devolve o caminho.
  private func copyToCache(_ url: URL) -> String? {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }

    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("incoming", isDirectory: true)
    do {
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
      let dest = dir.appendingPathComponent(url.lastPathComponent)
      if fm.fileExists(atPath: dest.path) {
        try fm.removeItem(at: dest)
      }
      try fm.copyItem(at: url, to: dest)
      return dest.path
    } catch {
      return nil
    }
  }
}
