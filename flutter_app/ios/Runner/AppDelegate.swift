import Flutter
import PhotosUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let filesBridge = LedgerFilesBridge()
  private var fileChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "com.molvess.ledger/files",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.filesBridge.handle(call, result: result)
    }
    fileChannel = channel
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }
}

private enum LedgerOperation {
  case none
  case pickPhoto
  case save
  case open
  case processing
}

private enum LedgerFileError: Error {
  case unreadable
  case tooLarge
}

private enum LedgerReminderError: Error {
  case invalidData
}

private struct LedgerReminderPlan {
  let id: String
  let body: String
  let enabled: Bool
  let startDate: Date
  let startDay: Int
  let hour: Int
  let minute: Int
  let repeatMode: String
  let interval: Int
  let limitDate: Date?
}

private struct LedgerReminderCursor {
  let id: String
  let body: String
  let baseDate: Date
  let firstOfStartMonth: Date
  let startDay: Int
  let hour: Int
  let minute: Int
  let repeatMode: String
  let interval: Int
  let limitDate: Date?
  var nextIndex: Int
  var nextFireDate: Date?
}

private final class LedgerFilesBridge: NSObject,
  PHPickerViewControllerDelegate,
  UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate
{
  private static let maxDocumentBytes = 20_000_000
  private static let maxAvatarSide: CGFloat = 256
  private static let maxScheduledNotifications = 60
  private static let maxReminderIterations = 120_000
  private static let reminderPrefix = "ledger_reminder_"

  private static let busyMessage = "Başka bir dosya işlemi sürüyor."
  private static let pickerOpenErrorMessage = "Dosya seçici açılamadı."
  private static let fileIOErrorMessage = "Dosya okunamadı/yazılamadı."
  private static let photoErrorMessage = "Fotoğraf açılamadı. Başka bir JPEG/PNG fotoğraf seçin."
  private static let accessDeniedMessage =
    "Seçilen dosyaya erişim izni alınamadı veya süresi doldu. İşlemi yeniden başlatıp dosyayı tekrar seçin. Kayıtlarınız değiştirilmedi."
  private static let reminderParseErrorMessage = "Hatırlatıcı verisi okunamadı."
  private static let reminderScheduleErrorMessage = "Hatırlatıcı zamanlaması tamamlanamadı."

  private let reminderQueue = DispatchQueue(label: "com.molvess.ledger.reminders")
  private var pending: FlutterResult?
  private var activeOperation: LedgerOperation = .none
  private var tempExportDirectory: URL?

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "syncReminders" {
      handleSyncReminders(call, result: result)
      return
    }
    if call.method == "appVersion" {
      let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.2"
      result(version)
      return
    }
    if pending != nil {
      result(FlutterError(code: "BUSY", message: Self.busyMessage, details: nil))
      return
    }

    switch call.method {
    case "reminderStatus":
      pending = result
      UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
        let allowed = Self.isAuthorized(settings.authorizationStatus)
        self?.finishSuccess(["notifications": allowed, "exact": allowed])
      }
    case "requestNotifications":
      pending = result
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) {
        [weak self] _, _ in
        UNUserNotificationCenter.current().getNotificationSettings { settings in
          let effective = Self.isAuthorized(settings.authorizationStatus)
          self?.finishSuccess(["notifications": effective, "exact": effective])
        }
      }
    case "openNotificationSettings", "openAlarmSettings", "openSettings":
      openAppSettings(result: result)
    case "pickPhoto":
      pending = result
      activeOperation = .pickPhoto
      presentPhotoPicker()
    case "save":
      pending = result
      activeOperation = .save
      presentExportPicker(call)
    case "open":
      pending = result
      activeOperation = .open
      presentImportPicker()
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func openAppSettings(result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      guard let url = URL(string: UIApplication.openSettingsURLString) else {
        result(FlutterError(code: "FILES", message: Self.pickerOpenErrorMessage, details: nil))
        return
      }
      UIApplication.shared.open(url, options: [:], completionHandler: nil)
      result(nil)
    }
  }

  private func presentPhotoPicker() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, self.pending != nil else { return }
      guard let presenter = self.topViewController() else {
        self.finishError(code: "FILES", message: Self.pickerOpenErrorMessage)
        return
      }
      var configuration = PHPickerConfiguration()
      configuration.filter = .images
      configuration.selectionLimit = 1
      let picker = PHPickerViewController(configuration: configuration)
      picker.delegate = self
      picker.presentationController?.delegate = self
      presenter.present(picker, animated: true)
    }
  }

  private func presentExportPicker(_ call: FlutterMethodCall) {
    guard let args = call.arguments as? [String: Any],
          let text = args["text"] as? String else {
      finishError(code: "FILES", message: Self.pickerOpenErrorMessage)
      return
    }
    let rawName = (args["name"] as? String)?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let fallbackExt = (args["mime"] as? String) == "text/csv" ? "csv" : "json"
    let lastComponent = URL(fileURLWithPath: rawName).lastPathComponent
    let fileName =
      lastComponent.isEmpty || lastComponent == "/" || lastComponent == "." || lastComponent == ".."
      ? "para-defteri.\(fallbackExt)"
      : lastComponent

    DispatchQueue.main.async { [weak self] in
      guard let self = self, self.pending != nil else { return }
      guard let presenter = self.topViewController() else {
        self.finishError(code: "FILES", message: Self.pickerOpenErrorMessage)
        return
      }
      do {
        let dir = FileManager.default.temporaryDirectory
          .appendingPathComponent("para-defteri-export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileURL = dir.appendingPathComponent(fileName)
        try text.write(to: fileURL, atomically: true, encoding: .utf8)
        self.tempExportDirectory = dir

        let picker = UIDocumentPickerViewController(forExporting: [fileURL], asCopy: true)
        picker.delegate = self
        picker.presentationController?.delegate = self
        presenter.present(picker, animated: true)
      } catch {
        if Self.isAccessDenied(error) {
          self.finishError(code: "ACCESS_DENIED", message: Self.accessDeniedMessage)
        } else {
          self.finishError(code: "FILES", message: Self.fileIOErrorMessage)
        }
      }
    }
  }

  private func presentImportPicker() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, self.pending != nil else { return }
      guard let presenter = self.topViewController() else {
        self.finishError(code: "FILES", message: Self.pickerOpenErrorMessage)
        return
      }
      let types: [UTType] = [.json, .commaSeparatedText, .plainText, .data]
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
      picker.allowsMultipleSelection = false
      picker.delegate = self
      picker.presentationController?.delegate = self
      presenter.present(picker, animated: true)
    }
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    guard pending != nil else {
      picker.dismiss(animated: true)
      return
    }
    guard let provider = results.first?.itemProvider else {
      activeOperation = .processing
      picker.dismiss(animated: true)
      finishSuccess(nil)
      return
    }

    activeOperation = .processing
    picker.dismiss(animated: true)

    if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
      provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) {
        [weak self] url, error in
        guard let self = self else { return }
        if error == nil, let url = url {
          let encoded = autoreleasepool { () -> String? in
            guard let data = try? Data(contentsOf: url),
                  let image = UIImage(data: data) else {
              return nil
            }
            return Self.encodeAvatarBase64(from: image)
          }
          if let encoded = encoded {
            self.finishSuccess(encoded)
            return
          }
        }
        if provider.canLoadObject(ofClass: UIImage.self) {
          self.loadImageObject(from: provider)
        } else {
          self.finishError(code: "FILES", message: Self.photoErrorMessage)
        }
      }
    } else if provider.canLoadObject(ofClass: UIImage.self) {
      loadImageObject(from: provider)
    } else {
      finishError(code: "FILES", message: Self.photoErrorMessage)
    }
  }

  private func loadImageObject(from provider: NSItemProvider) {
    provider.loadObject(ofClass: UIImage.self) { [weak self] object, error in
      guard let self = self else { return }
      guard error == nil,
            let image = object as? UIImage,
            let encoded = autoreleasepool(invoking: { Self.encodeAvatarBase64(from: image) }) else {
        self.finishError(code: "FILES", message: Self.photoErrorMessage)
        return
      }
      self.finishSuccess(encoded)
    }
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    guard pending != nil else { return }
    switch activeOperation {
    case .save:
      finishSuccess(true)
    case .open:
      guard let url = urls.first else {
        finishSuccess(nil)
        return
      }
      activeOperation = .processing
      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        guard let self = self else { return }
        do {
          let text = try Self.readDocumentUTF8(from: url)
          self.finishSuccess(text)
        } catch {
          if Self.isAccessDenied(error) {
            self.finishError(code: "ACCESS_DENIED", message: Self.accessDeniedMessage)
          } else {
            self.finishError(code: "FILES", message: Self.fileIOErrorMessage)
          }
        }
      }
    case .pickPhoto, .processing, .none:
      break
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    guard pending != nil else { return }
    if activeOperation == .save {
      finishSuccess(false)
    } else if activeOperation == .open {
      finishSuccess(nil)
    }
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    guard pending != nil else { return }
    switch activeOperation {
    case .save:
      finishSuccess(false)
    case .open, .pickPhoto:
      finishSuccess(nil)
    case .processing, .none:
      break
    }
  }

  private func finishSuccess(_ value: Any?) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, let callback = self.pending else { return }
      self.pending = nil
      self.activeOperation = .none
      self.cleanupTempExport()
      callback(value)
    }
  }

  private func finishError(code: String, message: String) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, let callback = self.pending else { return }
      self.pending = nil
      self.activeOperation = .none
      self.cleanupTempExport()
      callback(FlutterError(code: code, message: message, details: nil))
    }
  }

  private func cleanupTempExport() {
    guard let dir = tempExportDirectory else { return }
    tempExportDirectory = nil
    try? FileManager.default.removeItem(at: dir)
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
    let activeScene = scenes.first { $0.activationState == .foregroundActive }
      ?? scenes.first { $0.activationState == .foregroundInactive }
      ?? scenes.first
    let window = activeScene?.windows.first(where: { $0.isKeyWindow })
      ?? activeScene?.windows.first
      ?? scenes.flatMap(\.windows).first(where: { $0.isKeyWindow })
      ?? scenes.flatMap(\.windows).first
    guard var current = window?.rootViewController else {
      return nil
    }
    while true {
      if let presented = current.presentedViewController, !presented.isBeingDismissed {
        current = presented
      } else if let nav = current as? UINavigationController, let visible = nav.visibleViewController {
        current = visible
      } else if let tab = current as? UITabBarController, let selected = tab.selectedViewController {
        current = selected
      } else {
        return current
      }
    }
  }

  private static func encodeAvatarBase64(from image: UIImage) -> String? {
    let srcWidth = image.size.width * image.scale
    let srcHeight = image.size.height * image.scale
    let side = min(srcWidth, srcHeight)
    guard srcWidth >= 1, srcHeight >= 1, side >= 1 else { return nil }

    let targetSide = max(1, min(side, maxAvatarSide).rounded(.down))
    let ratio = targetSide / side
    let drawWidth = srcWidth * ratio
    let drawHeight = srcHeight * ratio
    let drawRect = CGRect(
      x: (targetSide - drawWidth) / 2,
      y: (targetSide - drawHeight) / 2,
      width: drawWidth,
      height: drawHeight
    )

    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let size = CGSize(width: targetSide, height: targetSide)
    let rendered = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
      UIColor.white.setFill()
      ctx.fill(CGRect(origin: .zero, size: size))
      image.draw(in: drawRect)
    }
    return rendered.jpegData(compressionQuality: 0.88)?.base64EncodedString()
  }

  private static func readDocumentUTF8(from url: URL) throws -> String {
    let accessed = url.startAccessingSecurityScopedResource()
    defer {
      if accessed {
        url.stopAccessingSecurityScopedResource()
      }
    }

    if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
       let fileSize = values.fileSize,
       fileSize > maxDocumentBytes {
      throw LedgerFileError.tooLarge
    }

    guard let stream = InputStream(url: url) else {
      throw LedgerFileError.unreadable
    }
    stream.open()
    defer { stream.close() }

    var data = Data()
    let chunkSize = 64 * 1024
    var buffer = [UInt8](repeating: 0, count: chunkSize)
    while true {
      let readCount = buffer.withUnsafeMutableBytes { rawBuffer -> Int in
        guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
          return -1
        }
        return stream.read(base, maxLength: chunkSize)
      }
      if readCount < 0 {
        if let streamError = stream.streamError {
          throw streamError
        }
        throw LedgerFileError.unreadable
      }
      if readCount == 0 {
        break
      }
      if data.count + readCount > maxDocumentBytes {
        throw LedgerFileError.tooLarge
      }
      data.append(buffer, count: readCount)
    }

    guard let text = String(data: data, encoding: .utf8),
          text.count <= maxDocumentBytes else {
      throw LedgerFileError.unreadable
    }
    return text
  }

  private static func isAccessDenied(_ error: Error) -> Bool {
    if let cocoaError = error as? CocoaError {
      return cocoaError.code == .fileReadNoPermission || cocoaError.code == .fileWriteNoPermission
    }
    let nsError = error as NSError
    return nsError.domain == NSCocoaErrorDomain &&
      (nsError.code == NSFileReadNoPermissionError || nsError.code == NSFileWriteNoPermissionError)
  }

  private static func isAuthorized(_ status: UNAuthorizationStatus) -> Bool {
    switch status {
    case .authorized, .provisional, .ephemeral:
      return true
    case .notDetermined, .denied:
      return false
    @unknown default:
      return false
    }
  }

  private func handleSyncReminders(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let rawItems: String
    if call.arguments == nil {
      rawItems = "[]"
    } else if let args = call.arguments as? [String: Any] {
      if args["items"] == nil || args["items"] is NSNull {
        rawItems = "[]"
      } else if let text = args["items"] as? String {
        rawItems = text
      } else {
        result(FlutterError(code: "REMINDER", message: Self.reminderParseErrorMessage, details: nil))
        return
      }
    } else {
      result(FlutterError(code: "REMINDER", message: Self.reminderParseErrorMessage, details: nil))
      return
    }

    reminderQueue.async {
      let calendar = Self.gregorianCalendar()
      let plans: [LedgerReminderPlan]
      do {
        plans = try Self.parseReminderPlans(from: rawItems, calendar: calendar)
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "REMINDER", message: Self.reminderParseErrorMessage, details: nil))
        }
        return
      }

      let center = UNUserNotificationCenter.current()
      let pendingSemaphore = DispatchSemaphore(value: 0)
      var existingIds: [String] = []
      center.getPendingNotificationRequests { requests in
        existingIds = requests
          .map(\.identifier)
          .filter { $0.hasPrefix(Self.reminderPrefix) }
        pendingSemaphore.signal()
      }
      pendingSemaphore.wait()

      if !existingIds.isEmpty {
        center.removePendingNotificationRequests(withIdentifiers: existingIds)
      }

      let requests = Self.buildReminderRequests(from: plans, now: Date(), calendar: calendar)
      let lock = NSLock()
      var addFailed = false
      let group = DispatchGroup()
      for request in requests {
        group.enter()
        center.add(request) { error in
          if error != nil {
            lock.lock()
            addFailed = true
            lock.unlock()
          }
          group.leave()
        }
      }
      group.wait()

      if addFailed {
        DispatchQueue.main.async {
          result(FlutterError(code: "REMINDER", message: Self.reminderScheduleErrorMessage, details: nil))
        }
        return
      }

      let statusSemaphore = DispatchSemaphore(value: 0)
      var allowed = false
      center.getNotificationSettings { settings in
        allowed = Self.isAuthorized(settings.authorizationStatus)
        statusSemaphore.signal()
      }
      statusSemaphore.wait()

      DispatchQueue.main.async {
        result(["notifications": allowed, "exact": allowed])
      }
    }
  }

  private static func gregorianCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone.current
    return calendar
  }

  private static func parseReminderPlans(
    from jsonText: String,
    calendar: Calendar
  ) throws -> [LedgerReminderPlan] {
    guard let data = jsonText.data(using: .utf8),
          let rawArray = try JSONSerialization.jsonObject(with: data) as? [Any] else {
      throw LedgerReminderError.invalidData
    }

    var seenIds = Set<String>()
    var plans: [LedgerReminderPlan] = []
    plans.reserveCapacity(rawArray.count)

    for element in rawArray {
      guard let item = element as? [String: Any],
            let id = item["id"] as? String,
            !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !seenIds.contains(id),
            let body = item["body"] as? String,
            let reminder = item["reminder"] as? [String: Any],
            let startText = reminder["startDate"] as? String,
            let startParts = parseStrictDate(startText, calendar: calendar),
            let hour = exactInt(reminder["hour"]),
            (0...23).contains(hour),
            let minute = exactInt(reminder["minute"]),
            (0...59).contains(minute),
            let enabled = exactBool(reminder["enabled"], defaultValue: true) else {
        throw LedgerReminderError.invalidData
      }

      let repeatMode: String
      if reminder["repeat"] == nil || reminder["repeat"] is NSNull {
        repeatMode = "once"
      } else if let mode = reminder["repeat"] as? String {
        repeatMode = mode
      } else {
        throw LedgerReminderError.invalidData
      }
      guard ["once", "daily", "weekly", "monthly"].contains(repeatMode) else {
        throw LedgerReminderError.invalidData
      }

      let interval: Int
      if reminder["interval"] == nil || reminder["interval"] is NSNull {
        interval = 1
      } else if let parsedInterval = exactInt(reminder["interval"]) {
        interval = parsedInterval
      } else {
        throw LedgerReminderError.invalidData
      }
      guard (1...365).contains(interval) else {
        throw LedgerReminderError.invalidData
      }

      var baseComps = DateComponents()
      baseComps.year = startParts.year
      baseComps.month = startParts.month
      baseComps.day = startParts.day
      baseComps.hour = hour
      baseComps.minute = minute
      baseComps.second = 0
      guard let startDate = calendar.date(from: baseComps) else {
        throw LedgerReminderError.invalidData
      }

      var limitDate: Date?
      if let rawEnd = reminder["endDate"], !(rawEnd is NSNull) {
        guard let endText = rawEnd as? String,
              let endParts = parseStrictDate(endText, calendar: calendar) else {
          throw LedgerReminderError.invalidData
        }
        var endComps = DateComponents()
        endComps.year = endParts.year
        endComps.month = endParts.month
        endComps.day = endParts.day
        endComps.hour = 23
        endComps.minute = 59
        endComps.second = 59
        endComps.nanosecond = 999_000_000
        guard let parsedLimit = calendar.date(from: endComps),
              parsedLimit >= startDate else {
          throw LedgerReminderError.invalidData
        }
        limitDate = parsedLimit
      }

      seenIds.insert(id)
      plans.append(
        LedgerReminderPlan(
          id: id,
          body: body,
          enabled: enabled,
          startDate: startDate,
          startDay: startParts.day,
          hour: hour,
          minute: minute,
          repeatMode: repeatMode,
          interval: interval,
          limitDate: limitDate
        )
      )
    }

    return plans
  }

  private static func buildReminderRequests(
    from plans: [LedgerReminderPlan],
    now: Date,
    calendar: Calendar
  ) -> [UNNotificationRequest] {
    var requests: [UNNotificationRequest] = []
    var cursors: [LedgerReminderCursor] = []

    for plan in plans where plan.enabled {
      if requests.count >= maxScheduledNotifications {
        break
      }

      if plan.repeatMode == "once" {
        if plan.startDate > now && (plan.limitDate == nil || plan.startDate <= plan.limitDate!) {
          let comps = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: plan.startDate
          )
          let id = "\(reminderPrefix)r_\(plan.id)"
          requests.append(makeNotificationRequest(id: id, body: plan.body, components: comps, repeats: false))
        }
        continue
      }

      let canRepeatNatively =
        plan.interval == 1 &&
        plan.limitDate == nil &&
        (plan.repeatMode != "monthly" || plan.startDay <= 28)

      if canRepeatNatively {
        var comps = DateComponents()
        comps.hour = plan.hour
        comps.minute = plan.minute
        comps.second = 0
        switch plan.repeatMode {
        case "daily":
          break
        case "weekly":
          comps.weekday = calendar.component(.weekday, from: plan.startDate)
        case "monthly":
          comps.day = plan.startDay
        default:
          continue
        }
        let id = "\(reminderPrefix)r_\(plan.id)"
        requests.append(makeNotificationRequest(id: id, body: plan.body, components: comps, repeats: true))
        continue
      }

      var monthStartComps = calendar.dateComponents([.year, .month], from: plan.startDate)
      monthStartComps.day = 1
      monthStartComps.hour = 12
      monthStartComps.minute = 0
      monthStartComps.second = 0
      guard let firstOfStartMonth = calendar.date(from: monthStartComps) else {
        continue
      }

      var cursor = LedgerReminderCursor(
        id: plan.id,
        body: plan.body,
        baseDate: plan.startDate,
        firstOfStartMonth: firstOfStartMonth,
        startDay: plan.startDay,
        hour: plan.hour,
        minute: plan.minute,
        repeatMode: plan.repeatMode,
        interval: plan.interval,
        limitDate: plan.limitDate,
        nextIndex: 0,
        nextFireDate: nil
      )
      advanceCursor(&cursor, after: now, calendar: calendar)
      if cursor.nextFireDate != nil {
        cursors.append(cursor)
      }
    }

    while requests.count < maxScheduledNotifications {
      var bestIdx: Int?
      var bestDate: Date?
      for idx in cursors.indices {
        guard let fireDate = cursors[idx].nextFireDate else { continue }
        if bestDate == nil || fireDate < bestDate! {
          bestDate = fireDate
          bestIdx = idx
        }
      }
      guard let chosen = bestIdx, let fireDate = bestDate else {
        break
      }
      let cursor = cursors[chosen]
      let comps = calendar.dateComponents(
        [.year, .month, .day, .hour, .minute, .second],
        from: fireDate
      )
      let requestId = "\(reminderPrefix)e_\(requests.count)_\(cursor.id)"
      requests.append(makeNotificationRequest(id: requestId, body: cursor.body, components: comps, repeats: false))
      advanceCursor(&cursors[chosen], after: fireDate, calendar: calendar)
    }

    return requests
  }

  private static func advanceCursor(
    _ cursor: inout LedgerReminderCursor,
    after: Date,
    calendar: Calendar
  ) {
    while cursor.nextIndex <= maxReminderIterations {
      let idx = cursor.nextIndex
      cursor.nextIndex += 1

      let candidate: Date?
      if cursor.repeatMode == "monthly" {
        guard let monthDate = calendar.date(
          byAdding: .month,
          value: idx * cursor.interval,
          to: cursor.firstOfStartMonth
        ) else {
          cursor.nextFireDate = nil
          return
        }
        let maxDay = calendar.range(of: .day, in: .month, for: monthDate)?.count ?? 28
        var comps = calendar.dateComponents([.year, .month], from: monthDate)
        comps.day = min(cursor.startDay, maxDay)
        comps.hour = cursor.hour
        comps.minute = cursor.minute
        comps.second = 0
        candidate = calendar.date(from: comps)
      } else {
        let stepDays = idx * cursor.interval * (cursor.repeatMode == "weekly" ? 7 : 1)
        guard let shifted = calendar.date(byAdding: .day, value: stepDays, to: cursor.baseDate) else {
          cursor.nextFireDate = nil
          return
        }
        var comps = calendar.dateComponents([.year, .month, .day], from: shifted)
        comps.hour = cursor.hour
        comps.minute = cursor.minute
        comps.second = 0
        candidate = calendar.date(from: comps)
      }

      guard let date = candidate else { continue }
      if let limit = cursor.limitDate, date > limit {
        cursor.nextFireDate = nil
        return
      }
      if date > after {
        cursor.nextFireDate = date
        return
      }
    }
    cursor.nextFireDate = nil
  }

  private static func makeNotificationRequest(
    id: String,
    body: String,
    components: DateComponents,
    repeats: Bool
  ) -> UNNotificationRequest {
    let content = UNMutableNotificationContent()
    content.title = "Para Defteri"
    content.body = body
    content.sound = .default
    let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: repeats)
    return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
  }

  private static func parseStrictDate(
    _ text: String,
    calendar: Calendar
  ) -> (year: Int, month: Int, day: Int)? {
    let parts = text.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 3,
          parts[0].count == 2,
          parts[1].count == 2,
          parts[2].count == 4,
          parts.allSatisfy({ part in part.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 } }),
          let day = Int(parts[0]),
          let month = Int(parts[1]),
          let year = Int(parts[2]) else {
      return nil
    }
    var comps = DateComponents()
    comps.year = year
    comps.month = month
    comps.day = day
    comps.hour = 12
    guard let date = calendar.date(from: comps) else { return nil }
    let check = calendar.dateComponents([.year, .month, .day], from: date)
    guard check.year == year, check.month == month, check.day == day else { return nil }
    return (year, month, day)
  }

  private static func exactInt(_ value: Any?) -> Int? {
    guard let number = value as? NSNumber,
          CFGetTypeID(number) != CFBooleanGetTypeID() else {
      return nil
    }
    return Int(exactly: number.doubleValue)
  }

  private static func exactBool(_ value: Any?, defaultValue: Bool) -> Bool? {
    guard let value = value, !(value is NSNull) else {
      return defaultValue
    }
    guard let number = value as? NSNumber,
          CFGetTypeID(number) == CFBooleanGetTypeID() else {
      return nil
    }
    return number.boolValue
  }
}
