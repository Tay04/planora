import AVFoundation
import Flutter
import PhotosUI
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, PHPickerViewControllerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
  private var pendingImageResult: FlutterResult?
  private let maxImageBytes = 8 * 1024 * 1024

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PlanoraMediaPicker")
    if let messenger = registrar?.messenger() {
      let channel = FlutterMethodChannel(name: "planora/media_picker", binaryMessenger: messenger)
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else { return }
        if call.method == "pickImage" {
          self.presentPhotoPicker(result: result)
        } else if call.method == "captureImage" {
          self.presentCameraCapture(result: result)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func keyRootViewController() -> UIViewController? {
    return UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first(where: { $0.isKeyWindow })?.rootViewController
  }

  private func presentPhotoPicker(result: @escaping FlutterResult) {
    if pendingImageResult != nil {
      result(FlutterError(code: "BUSY", message: "Another image picker request is already active.", details: nil))
      return
    }
    guard let rootVC = keyRootViewController() else {
      result(nil)
      return
    }
    pendingImageResult = result
    var config = PHPickerConfiguration(photoLibrary: .shared())
    config.filter = .images
    config.selectionLimit = 1
    let picker = PHPickerViewController(configuration: config)
    picker.delegate = self
    rootVC.present(picker, animated: true)
  }

  private func presentCameraCapture(result: @escaping FlutterResult) {
    if pendingImageResult != nil {
      result(FlutterError(code: "BUSY", message: "Another camera request is already active.", details: nil))
      return
    }
    guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
      result(FlutterError(code: "CAMERA_UNAVAILABLE", message: "Camera is not available on this device.", details: nil))
      return
    }

    let status = AVCaptureDevice.authorizationStatus(for: .video)
    switch status {
    case .authorized:
      openCameraController(result: result)
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
        DispatchQueue.main.async {
          guard let self = self else { return }
          if granted {
            self.openCameraController(result: result)
          } else {
            result(FlutterError(code: "CAMERA_PERMISSION_DENIED", message: "Camera permission was denied. Please enable camera access in Settings or upload a photo.", details: nil))
          }
        }
      }
    case .denied, .restricted:
      result(FlutterError(code: "CAMERA_PERMISSION_DENIED", message: "Camera permission was denied. Please enable camera access in Settings or upload a photo.", details: nil))
    @unknown default:
      result(FlutterError(code: "CAMERA_UNAVAILABLE", message: "Camera is not available on this device.", details: nil))
    }
  }

  private func openCameraController(result: @escaping FlutterResult) {
    guard let rootVC = keyRootViewController() else {
      result(nil)
      return
    }
    pendingImageResult = result
    let picker = UIImagePickerController()
    picker.sourceType = .camera
    picker.cameraCaptureMode = .photo
    picker.allowsEditing = false
    picker.delegate = self
    rootVC.present(picker, animated: true)
  }

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    picker.dismiss(animated: true)
    let callback = pendingImageResult
    pendingImageResult = nil
    callback?(nil)
  }

  func imagePickerController(
    _ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
  ) {
    picker.dismiss(animated: true)
    let callback = pendingImageResult
    pendingImageResult = nil
    guard let callback = callback else { return }

    guard let image = info[.originalImage] as? UIImage,
          let jpegData = image.jpegData(compressionQuality: 0.85) else {
      callback(nil)
      return
    }
    if jpegData.count > maxImageBytes {
      callback(FlutterError(code: "FILE_TOO_LARGE", message: "Captured photo exceeds 8 MB. Please try again.", details: nil))
      return
    }
    callback([
      "bytes": FlutterStandardTypedData(bytes: jpegData),
      "mimeType": "image/jpeg",
      "fileName": "camera_\(Int(Date().timeIntervalSince1970)).jpg",
    ])
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    let callback = pendingImageResult
    pendingImageResult = nil
    guard let callback = callback else { return }

    guard let provider = results.first?.itemProvider,
          provider.canLoadObject(ofClass: UIImage.self) else {
      callback(nil)
      return
    }

    provider.loadObject(ofClass: UIImage.self) { [weak self] object, error in
      guard let self = self else { return }
      DispatchQueue.main.async {
        if let error = error {
          callback(FlutterError(code: "READ_FAILED", message: error.localizedDescription, details: nil))
          return
        }
        guard let image = object as? UIImage,
              let jpegData = image.jpegData(compressionQuality: 0.88) else {
          callback(nil)
          return
        }
        if jpegData.count > self.maxImageBytes {
          callback(FlutterError(code: "FILE_TOO_LARGE", message: "Please select an image smaller than 8 MB.", details: nil))
          return
        }
        callback([
          "bytes": FlutterStandardTypedData(bytes: jpegData),
          "mimeType": "image/jpeg",
          "fileName": "photo.jpg",
        ])
      }
    }
  }
}
