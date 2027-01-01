import Flutter
import UIKit
import AVKit
import MediaPlayer
import Accelerate

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private var hdr: NativeHDR?
  private var pip: StagePiP?

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "StagePiP") {
      let controls = StageLevels(registrar.messenger())
      pip = StagePiP(registrar.messenger(), levels: controls)
      hdr = NativeHDR(registrar.messenger())
      registrar.register(StageRouteFactory(), withId: "hyperstage/route")
    }
  }
}


private final class StageLevels: NSObject {
  private let channel: FlutterMethodChannel
  private var volume: MPVolumeView?
  private var readyAt = 0.0
  private var attached = false

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "hyperstage/levels", binaryMessenger: messenger)
    super.init()
    NotificationCenter.default.addObserver(self, selector: #selector(prepare),
      name: UIApplication.didBecomeActiveNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(suspend),
      name: UIApplication.willResignActiveNotification, object: nil)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      let level = (call.arguments as? NSNumber).map { min(1.0, max(0.0, $0.doubleValue)) }
      switch call.method {
      case "brightness":
        // Brightness belongs to the screen even while the key window changes.
        guard UIApplication.shared.applicationState != .background else { result(nil); return }
        let screen = self.window?.windowScene?.screen ?? UIScreen.main
        if let level = level { screen.brightness = CGFloat(level) }
        result(Double(screen.brightness))
      case "volume":
        self.prepare()
        guard let view = self.volume, view.window != nil,
              ProcessInfo.processInfo.systemUptime >= self.readyAt,
              let slider = view.subviews.compactMap({ $0 as? UISlider }).first, slider.isEnabled else {
          result(FlutterError(code: "unavailable", message: nil, details: nil)); return
        }
        // Read the same route's live slider on every gesture, including after hardware key changes.
        if let level = level {
          slider.setValue(Float(level), animated: false)
          slider.sendActions(for: .valueChanged)
          slider.sendActions(for: .touchUpInside)
        }
        result(Double(slider.value))
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private var window: UIWindow? {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
      .flatMap { $0.windows }
      .filter { !$0.isHidden && $0.windowLevel == .normal && $0.rootViewController != nil }
    return windows.first(where: { $0.isKeyWindow }) ?? windows.first
  }

  func setAttached(_ value: Bool) {
    attached = value
    if value { prepare() } else { suspend() }
  }

  @objc private func suspend() {
    volume?.removeFromSuperview()
    volume = nil
  }

  @objc private func prepare() {
    guard attached, UIApplication.shared.applicationState == .active,
          let host = window, volume?.window !== host else { return }
    suspend()
    let view = MPVolumeView(frame: CGRect(x: -300, y: 0, width: 240, height: 44))
    view.accessibilityElementsHidden = true
    host.addSubview(view)
    view.layoutIfNeeded()
    volume = view
    // UIKit synchronizes the initial slider value asynchronously.
    readyAt = ProcessInfo.processInfo.systemUptime + 0.08
  }
}

private final class StageRouteFactory: NSObject, FlutterPlatformViewFactory {
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    StageRoutePicker(frame: frame)
  }
}

private final class StageRoutePicker: NSObject, FlutterPlatformView {
  private let picker: AVRoutePickerView
  init(frame: CGRect) {
    picker = AVRoutePickerView(frame: frame)
    super.init()
    picker.tintColor = .white
    picker.activeTintColor = .systemBlue
    picker.accessibilityLabel = "选择播放设备"
  }
  func view() -> UIView { picker }
}

private final class StagePiP: NSObject, AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
  private let channel: FlutterMethodChannel
  private let levels: StageLevels
  private let layer = AVSampleBufferDisplayLayer()
  private var controller: AVPictureInPictureController?
  private var playing = false
  private var starting = false
  private var attached = false
  private var startReply: FlutterResult?
  private var startID = 0
  private var restoring = false
  private var observer: NSObjectProtocol?
  private var generation = 0
  private let pending = DispatchSemaphore(value: 1)
  // The frame notification runs on the renderer thread, AVKit callbacks on main.
  private let frameLock = NSLock()
  private var liveFrames = false
  private var nextPreview: TimeInterval = 0

  private func setLiveFrames(_ live: Bool) {
    frameLock.lock()
    liveFrames = live
    nextPreview = 0
    frameLock.unlock()
  }

  private func wantsFrame() -> Bool {
    frameLock.lock()
    defer { frameLock.unlock() }
    if liveFrames { return true }
    let now = ProcessInfo.processInfo.systemUptime
    guard now >= nextPreview else { return false }
    nextPreview = now + 0.5
    return true
  }

  init(_ messenger: FlutterBinaryMessenger, levels: StageLevels) {
    self.levels = levels
    channel = FlutterMethodChannel(name: "hyperstage/pip", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(false); return }
      switch call.method {
      case "attach":
        self.attached = true
        self.attach()
        self.levels.setAttached(true)
      case "playing":
        self.playing = call.arguments as? Bool ?? false
        if self.playing && self.attached { self.attach() }
        self.controller?.canStartPictureInPictureAutomaticallyFromInline = self.playing
        self.controller?.invalidatePlaybackState()
      case "enter":
        guard self.attached, self.startReply == nil else { result(false); return }
        self.startReply = result
        self.startID += 1
        self.tryStart(self.startID, attempts: 30)
        return
      case "detach":
        self.detach()
      default: result(FlutterMethodNotImplemented); return
      }
      result(true)
    }
    NotificationCenter.default.addObserver(self, selector: #selector(background),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(active),
      name: UIApplication.didBecomeActiveNotification, object: nil)
  }

  @objc private func active() {
    if attached { attach() }
  }

  private func completeStart(_ success: Bool) {
    let reply = startReply
    startReply = nil
    setLiveFrames(success)
    starting = false
    reply?(success)
  }

  // AVKit becomes possible asynchronously after the first sample is displayed.
  private func tryStart(_ id: Int, attempts: Int) {
    guard id == startID, startReply != nil else { return }
    if controller == nil { attach() }
    if controller?.isPictureInPictureActive == true { completeStart(true); return }
    guard attempts > 0 else {
      completeStart(false)
      if UIApplication.shared.applicationState == .background { background() }
      return
    }
    if !starting, let pip = controller, pip.isPictureInPicturePossible {
      starting = true
      setLiveFrames(true)
      pip.startPictureInPicture()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
      self?.tryStart(id, attempts: attempts - 1)
    }
  }

  private func attach() {
    if controller != nil {
      layer.frame = layer.superlayer?.bounds ?? layer.frame
      return
    }
    do {
      let audio = AVAudioSession.sharedInstance()
      try audio.setCategory(.playback, mode: .moviePlayback)
      try audio.setActive(true)
    } catch { return }
    guard AVPictureInPictureController.isPictureInPictureSupported(),
      let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
        .flatMap({ $0.windows }).first(where: { $0.isKeyWindow }) else { return }
    layer.frame = window.bounds
    let clock = CMClockGetHostTimeClock()
    var timebase: CMTimebase?
    if CMTimebaseCreateWithSourceClock(allocator: nil, sourceClock: clock, timebaseOut: &timebase) == noErr,
       let base = timebase {
      CMTimebaseSetTime(base, time: CMClockGetTime(clock))
      CMTimebaseSetRate(base, rate: 1)
      layer.controlTimebase = base
    }
    layer.videoGravity = .resizeAspect
    window.layer.insertSublayer(layer, at: 0)
    let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer, playbackDelegate: self)
    let pip = AVPictureInPictureController(contentSource: source)
    pip.delegate = self
    pip.canStartPictureInPictureAutomaticallyFromInline = playing
    pip.requiresLinearPlayback = true
    controller = pip
    let token = generation
    observer = NotificationCenter.default.addObserver(forName: Notification.Name("StageRenderedFrame"),
      object: nil, queue: nil) { [weak self] note in
        guard let self = self, let object = note.object, self.wantsFrame(), self.pending.wait(timeout: .now()) == .success else { return }
        let input = object as! CVPixelBuffer
        // TextureSW already holds a write lock. Only lock the new GPU path for CPU reads.
        let gpu = note.userInfo?["gpu"] as? Bool == true
        if gpu && CVPixelBufferLockBaseAddress(input, .readOnly) != kCVReturnSuccess {
          self.pending.signal()
          return
        }
        defer { if gpu { CVPixelBufferUnlockBaseAddress(input, .readOnly) } }
        let frame = Self.copyFrame(input)
        DispatchQueue.main.async {
          defer { self.pending.signal() }
          guard self.generation == token, let frame = frame else { return }
          if self.layer.status == .failed { self.layer.flush() }
          if self.layer.isReadyForMoreMediaData { self.layer.enqueue(frame) }
        }
    }
  }

  private static func copyFrame(_ input: CVPixelBuffer) -> CMSampleBuffer? {
    let w = CVPixelBufferGetWidth(input), h = CVPixelBufferGetHeight(input)
    let scale = min(1.0, 960.0 / Double(max(w,h)))
    let width = max(1, Int(Double(w)*scale)), height = max(1, Int(Double(h)*scale))
    var copy: CVPixelBuffer?
    let attrs = [kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary] as CFDictionary
    guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attrs, &copy) == 0,
      let output = copy, let base = CVPixelBufferGetBaseAddress(input) else { return nil }
    CVPixelBufferLockBaseAddress(output, [])
    var src = vImage_Buffer(data: base, height: UInt(h), width: UInt(w), rowBytes: CVPixelBufferGetBytesPerRow(input))
    var dst = vImage_Buffer(data: CVPixelBufferGetBaseAddress(output), height: UInt(height),
      width: UInt(width), rowBytes: CVPixelBufferGetBytesPerRow(output))
    let status = vImageScale_ARGB8888(&src, &dst, nil, 0)
    var opaque = dst
    _ = vImageOverwriteChannelsWithScalar_ARGB8888(255, &dst, &opaque, 1, 0)
    CVPixelBufferUnlockBaseAddress(output, [])
    var format: CMVideoFormatDescription?
    guard status == 0, CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil,
      imageBuffer: output, formatDescriptionOut: &format) == 0, let description = format else { return nil }
    var timing = CMSampleTimingInfo(duration: .invalid,
      presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: output,
      formatDescription: description, sampleTiming: &timing, sampleBufferOut: &sample) == 0 else { return nil }
    if let sample = sample, let entries = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
       CFArrayGetCount(entries) > 0 {
      let flags = unsafeBitCast(CFArrayGetValueAtIndex(entries, 0), to: CFMutableDictionary.self)
      CFDictionarySetValue(flags, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                           Unmanaged.passUnretained(kCFBooleanTrue!).toOpaque())
    }
    return sample
  }

  private func detach() {
    levels.setAttached(false)
    attached = false
    completeStart(false)
    generation += 1
    if let observer = observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil
    controller?.delegate = nil
    controller?.stopPictureInPicture()
    controller = nil
    layer.flushAndRemoveImage()
    layer.removeFromSuperlayer()
    playing = false
    starting = false
    restoring = false
  }

  @objc private func background() {
    let token = generation
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
      guard let self = self, token == self.generation, self.playing, !self.starting, self.startReply == nil,
        UIApplication.shared.applicationState == .background,
        self.controller?.isPictureInPictureActive != true else { return }
      self.channel.invokeMethod("play", arguments: false)
    }
  }

  func pictureInPictureControllerWillStartPictureInPicture(_ pip: AVPictureInPictureController) {
    starting = true
    setLiveFrames(true)
  }
  func pictureInPictureControllerDidStartPictureInPicture(_ pip: AVPictureInPictureController) {
    guard pip === controller else { return }
    completeStart(true)
    channel.invokeMethod("changed", arguments: true)
  }
  func pictureInPictureController(_ pip: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
    guard pip === controller else { return }
    NSLog("StagePiP start failed: %@", error.localizedDescription)
    completeStart(false)
    channel.invokeMethod("changed", arguments: false)
    if UIApplication.shared.applicationState == .background { channel.invokeMethod("play", arguments: false) }
  }
  func pictureInPictureController(_ pip: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
    restoring = true
    channel.invokeMethod("restore", arguments: nil)
    completionHandler(true)
  }
  func pictureInPictureControllerDidStopPictureInPicture(_ pip: AVPictureInPictureController) {
    guard pip === controller else { return }
    setLiveFrames(false)
    channel.invokeMethod("changed", arguments: false)
    if !restoring && UIApplication.shared.applicationState != .active { channel.invokeMethod("play", arguments: false) }
    restoring = false
  }
  func pictureInPictureController(_ pip: AVPictureInPictureController, setPlaying value: Bool) {
    channel.invokeMethod("play", arguments: value)
  }
  func pictureInPictureControllerIsPlaybackPaused(_ pip: AVPictureInPictureController) -> Bool { !playing }
  func pictureInPictureControllerTimeRangeForPlayback(_ pip: AVPictureInPictureController) -> CMTimeRange {
    CMTimeRange(start: .zero, duration: .positiveInfinity)
  }
  func pictureInPictureController(_ pip: AVPictureInPictureController,
    didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
    layer.frame = layer.superlayer?.bounds ?? layer.frame
  }
  func pictureInPictureController(_ pip: AVPictureInPictureController,
    skipByInterval interval: CMTime, completion completionHandler: @escaping () -> Void) {
    completionHandler()
  }
}



// 直接交给 AVKit 解封装、解码和显示，保留原始 HEVC 样本与逐帧元数据。
private final class NativeHDR {
  private let channel: FlutterMethodChannel
  private var reply: FlutterResult?
  private var host: UIViewController?
  private var player: AVPlayer?
  private var observation: NSKeyValueObservation?
  private var videoObservation: NSKeyValueObservation?
  private var timer: Any?
  private var observers: [NSObjectProtocol] = []
  private var timeout: DispatchWorkItem?
  private var credits: Double = 0
  private var start: Int64 = 0
  private var ready = false
  private var positioned = false

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "hyperstage/hdr", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(FlutterMethodNotImplemented); return }
      if call.method == "close" { self.finish(); result(nil); return }
      guard call.method == "play" else { result(FlutterMethodNotImplemented); return }
      guard self.reply == nil,
            let args = call.arguments as? [String: Any],
            let path = args["url"] as? String, let url = URL(string: path),
            let root = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
              .filter({ $0.activationState == .foregroundActive }).flatMap({ $0.windows })
              .first(where: { $0.isKeyWindow })?.rootViewController,
            root.presentedViewController == nil else {
        result(["error": "无法启动原生播放"]); return
      }
      guard AVPlayer.eligibleForHDRPlayback else {
        result(["error": "当前设备或显示状态不支持 HDR"]); return
      }
      self.reply = result
      self.credits = ((args["credits"] as? NSNumber)?.doubleValue ?? 0) / 1000
      self.start = (args["ms"] as? NSNumber)?.int64Value ?? 0
      self.open(url, agent: args["agent"] as? String, root: root)
    }
  }

  private func open(_ url: URL, agent: String?, root: UIViewController) {
    ready = false
    positioned = false
    var options: [String: Any] = [:]
    if #available(iOS 16.0, *), let agent = agent { options[AVURLAssetHTTPUserAgentKey] = agent }
    let item = AVPlayerItem(asset: AVURLAsset(url: url, options: options))
    let av = AVPlayer(playerItem: item)
    av.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
    player = av
    let screen = UIViewController()
    screen.modalPresentationStyle = .fullScreen
    screen.view.backgroundColor = .black
    host = screen
    let view = AVPlayerViewController()
    view.allowsPictureInPicturePlayback = true
    view.canStartPictureInPictureAutomaticallyFromInline = true
    view.player = av
    screen.addChild(view)
    view.view.frame = screen.view.bounds
    view.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    screen.view.addSubview(view.view)
    view.didMove(toParent: screen)
    let back = UIButton(type: .system)
    back.setImage(UIImage(systemName: "chevron.down.circle.fill"), for: .normal)
    back.tintColor = .white
    back.accessibilityLabel = "返回兼容播放器"
    back.addAction(UIAction { [weak self] _ in self?.finish() }, for: .touchUpInside)
    back.translatesAutoresizingMaskIntoConstraints = false
    screen.view.addSubview(back)
    NSLayoutConstraint.activate([
      back.leadingAnchor.constraint(equalTo: screen.view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
      back.topAnchor.constraint(equalTo: screen.view.safeAreaLayoutGuide.topAnchor, constant: 4),
      back.widthAnchor.constraint(equalToConstant: 44), back.heightAnchor.constraint(equalToConstant: 44)
    ])
    root.present(screen, animated: false)
    let deadline = DispatchWorkItem { [weak self, weak av] in
      guard let self = self, let av = av, self.player === av else { return }
      if !self.ready || !self.positioned { self.finish("原生播放超时，已返回兼容模式") }
    }
    timeout = deadline
    DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: deadline)
    videoObservation = view.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self, weak av] controller, _ in
      guard controller.isReadyForDisplay else { return }
      DispatchQueue.main.async {
        guard let self = self, let av = av, self.player === av else { return }
        self.ready = true
      }
    }
    observation = item.observe(\.status, options: [.initial, .new]) { [weak self, weak av] item, _ in
      DispatchQueue.main.async {
        guard let self = self, let av = av, self.player === av else { return }
        if item.status == .failed { self.finish("系统无法解码此片源，已返回兼容模式"); return }
        guard item.status == .readyToPlay, !self.positioned else { return }
        self.observation = nil
        av.seek(to: CMTime(value: self.start, timescale: 1000)) { [weak self, weak av] ok in
          DispatchQueue.main.async {
            guard let self = self, let av = av, self.player === av else { return }
            guard ok else { self.finish("原生播放器无法定位到当前进度"); return }
            self.positioned = true
            av.play()
          }
        }
      }
    }
    timer = av.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) {
      [weak self, weak av] time in
      guard let self = self, let av = av, self.player === av, self.ready, self.positioned,
            time.seconds.isFinite else { return }
      if self.credits > 0, item.duration.seconds.isFinite, item.duration.seconds > self.credits,
         time.seconds >= item.duration.seconds - self.credits, av.timeControlStatus == .playing {
        self.finish(ended: true)
        return
      }
      self.channel.invokeMethod("progress", arguments: ["ms": Int64(time.seconds * 1000),
        "playing": av.timeControlStatus == .playing])
    }
    for name in [NSNotification.Name.AVPlayerItemDidPlayToEndTime, .AVPlayerItemFailedToPlayToEndTime] {
      observers.append(NotificationCenter.default.addObserver(forName: name, object: item, queue: .main) {
        [weak self] note in
        if note.name == .AVPlayerItemDidPlayToEndTime { self?.finish(ended: true) }
        else { self?.finish("原生播放中断，已返回兼容模式") }
      })
    }
  }

  private func finish(_ error: String? = nil, ended: Bool = false) {
    guard let result = reply else { return }
    reply = nil
    timeout?.cancel()
    timeout = nil
    observation = nil
    videoObservation = nil
    observers.forEach { NotificationCenter.default.removeObserver($0) }
    observers.removeAll()
    if let timer = timer { player?.removeTimeObserver(timer) }
    timer = nil
    player?.pause()
    var ms = start
    if ready, positioned, let seconds = player?.currentTime().seconds, seconds.isFinite {
      ms = Int64(max(0, seconds) * 1000)
    }
    player?.replaceCurrentItem(with: nil)
    player = nil
    host?.dismiss(animated: false)
    host = nil
    var response: [String: Any] = ["ms": ms, "ended": ended]
    if let error = error { response["error"] = error }
    result(response)
  }
}
