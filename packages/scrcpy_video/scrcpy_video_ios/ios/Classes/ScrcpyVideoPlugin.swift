import CoreMedia
import CoreVideo
import Flutter
import UIKit
import VideoToolbox

public class ScrcpyVideoPlugin: NSObject, FlutterPlugin {
  private let textureRegistry: FlutterTextureRegistry
  private var sessions: [Int64: IosDecoderSession] = [:]

  init(textureRegistry: FlutterTextureRegistry) {
    self.textureRegistry = textureRegistry
    super.init()
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "dev.remotetv/scrcpy_video",
      binaryMessenger: registrar.messenger()
    )
    let instance = ScrcpyVideoPlugin(textureRegistry: registrar.textures())
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "create":
      let codec = (args?["codec"] as? String) ?? "h264"
      let session = IosDecoderSession(registry: textureRegistry, codec: codec)
      sessions[session.textureId] = session
      result(session.textureId)

    case "decode":
      guard let id = (args?["textureId"] as? NSNumber)?.int64Value,
            let typedData = args?["data"] as? FlutterStandardTypedData else {
        result(FlutterError(code: "INVALID_ARGS", message: "Missing textureId or data", details: nil))
        return
      }
      let ptsUs = (args?["ptsUs"] as? NSNumber)?.int64Value ?? 0
      let isConfig = (args?["isConfig"] as? Bool) ?? false
      sessions[id]?.decode(data: typedData.data, ptsUs: ptsUs, isConfig: isConfig)
      result(nil)

    case "resize":
      if let id = (args?["textureId"] as? NSNumber)?.int64Value {
        sessions[id]?.reset()
      }
      result(nil)

    case "getStats":
      if let id = (args?["textureId"] as? NSNumber)?.int64Value,
         let session = sessions[id] {
        result(session.stats())
      } else {
        result(nil)
      }

    case "dispose":
      if let id = (args?["textureId"] as? NSNumber)?.int64Value,
         let session = sessions.removeValue(forKey: id) {
        session.dispose()
      }
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

private final class IosDecoderSession: NSObject, FlutterTexture {
  private let registry: FlutterTextureRegistry
  private let isHevc: Bool
  private let decodeQueue = DispatchQueue(label: "dev.remotetv.scrcpy.vt.ios")
  private let bufferLock = NSLock()

  var textureId: Int64 = 0
  private var latestBuffer: CVPixelBuffer?
  private var formatDesc: CMVideoFormatDescription?
  private var session: VTDecompressionSession?
  private var vps: Data?
  private var sps: Data?
  private var pps: Data?

  private var inputPackets = 0
  private var configPackets = 0
  private var decodedFrames = 0
  private var presentedFrames = 0
  private var sendErrors = 0
  private var decodedWidth = 0
  private var decodedHeight = 0
  private var lastError = ""

  init(registry: FlutterTextureRegistry, codec: String) {
    self.registry = registry
    self.isHevc = (codec == "h265")
    super.init()
    self.textureId = registry.register(self)
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    bufferLock.lock()
    defer { bufferLock.unlock() }
    guard let pb = latestBuffer else { return nil }
    presentedFrames += 1
    return Unmanaged.passRetained(pb)
  }

  func decode(data: Data, ptsUs: Int64, isConfig: Bool) {
    decodeQueue.async { [weak self] in
      self?.processAnnexB(data: data, ptsUs: ptsUs, isConfig: isConfig)
    }
  }

  func reset() {
    decodeQueue.async { [weak self] in
      self?.teardownSession()
    }
  }

  func dispose() {
    registry.unregisterTexture(textureId)
    decodeQueue.sync {
      teardownSession()
      bufferLock.lock()
      latestBuffer = nil
      bufferLock.unlock()
    }
  }

  func stats() -> [String: Any] {
    bufferLock.lock()
    let presented = presentedFrames
    let decoded = decodedFrames
    let w = decodedWidth
    let h = decodedHeight
    let errs = sendErrors
    let errMsg = lastError
    let inp = inputPackets
    let cfg = configPackets
    bufferLock.unlock()
    return [
      "inputPackets": inp,
      "configPackets": cfg,
      "decodedFrames": decoded,
      "presentedFrames": presented,
      "sendErrors": errs,
      "decodedWidth": w,
      "decodedHeight": h,
      "nonBlack": decoded > 0,
      "codecReady": true,
      "lastError": errMsg,
    ]
  }

  private func processAnnexB(data: Data, ptsUs: Int64, isConfig: Bool) {
    if isConfig {
      bufferLock.lock()
      configPackets += 1
      bufferLock.unlock()
    } else {
      bufferLock.lock()
      inputPackets += 1
      bufferLock.unlock()
    }

    let nals = splitAnnexBNals(data)
    var frameNals: [Data] = []
    var paramsUpdated = false

    for nal in nals {
      guard !nal.isEmpty else { continue }
      if isHevc {
        let nalType = (nal[0] >> 1) & 0x3F
        if nalType == 32 { vps = nal; paramsUpdated = true }
        else if nalType == 33 { sps = nal; paramsUpdated = true }
        else if nalType == 34 { pps = nal; paramsUpdated = true }
        else if !isConfig { frameNals.append(nal) }
      } else {
        let nalType = nal[0] & 0x1F
        if nalType == 7 { sps = nal; paramsUpdated = true }
        else if nalType == 8 { pps = nal; paramsUpdated = true }
        else if !isConfig { frameNals.append(nal) }
      }
    }

    if paramsUpdated || session == nil {
      ensureDecompressionSession()
    }
    guard let session = session, let formatDesc = formatDesc, !frameNals.isEmpty else {
      return
    }

    var avcc = Data()
    for nal in frameNals {
      var len = UInt32(nal.count).bigEndian
      avcc.append(Data(bytes: &len, count: 4))
      avcc.append(nal)
    }

    var blockBuffer: CMBlockBuffer?
    let count = avcc.count
    let status = avcc.withUnsafeBytes { rawBuf -> OSStatus in
      guard let base = rawBuf.baseAddress else { return -1 }
      var bb: CMBlockBuffer?
      let s1 = CMBlockBufferCreateWithMemoryBlock(
        allocator: kCFAllocatorDefault,
        memoryBlock: nil,
        blockLength: count,
        blockAllocator: kCFAllocatorDefault,
        customBlockSource: nil,
        offsetToData: 0,
        dataLength: count,
        flags: 0,
        blockBufferOut: &bb
      )
      guard s1 == noErr, let created = bb else { return s1 }
      let s2 = CMBlockBufferReplaceDataBytes(
        with: base,
        destinationBuffer: created,
        offsetIntoDestination: 0,
        dataLength: count
      )
      blockBuffer = created
      return s2
    }
    guard status == noErr, let bb = blockBuffer else {
      recordError("CMBlockBuffer error \(status)")
      return
    }

    var sampleBuffer: CMSampleBuffer?
    var sampleSize = count
    var timing = CMSampleTimingInfo(
      duration: CMTime.invalid,
      presentationTimeStamp: CMTime(value: ptsUs, timescale: 1_000_000),
      decodeTimeStamp: CMTime.invalid
    )
    let sbStatus = CMSampleBufferCreateReady(
      allocator: kCFAllocatorDefault,
      dataBuffer: bb,
      formatDescription: formatDesc,
      sampleCount: 1,
      sampleTimingEntryCount: 1,
      sampleTimingArray: &timing,
      sampleSizeEntryCount: 1,
      sampleSizeArray: &sampleSize,
      sampleBufferOut: &sampleBuffer
    )
    guard sbStatus == noErr, let sb = sampleBuffer else {
      recordError("CMSampleBuffer error \(sbStatus)")
      return
    }

    var flagsOut = VTDecodeInfoFlags()
    let decStatus = VTDecompressionSessionDecodeFrame(
      session,
      sampleBuffer: sb,
      flags: [],
      infoFlagsOut: &flagsOut
    ) { [weak self] status, _, imageBuffer, _, _ in
      guard let self = self else { return }
      guard status == noErr, let pb = imageBuffer else {
        self.recordError("VTDecode callback error \(status)")
        return
      }
      self.bufferLock.lock()
      self.latestBuffer = pb
      self.decodedFrames += 1
      self.decodedWidth = CVPixelBufferGetWidth(pb)
      self.decodedHeight = CVPixelBufferGetHeight(pb)
      self.lastError = ""
      self.bufferLock.unlock()
      DispatchQueue.main.async {
        self.registry.textureFrameAvailable(self.textureId)
      }
    }
    if decStatus != noErr {
      recordError("VTDecompressionSessionDecodeFrame \(decStatus)")
    }
  }

  private func recordError(_ msg: String) {
    bufferLock.lock()
    sendErrors += 1
    lastError = msg
    bufferLock.unlock()
  }

  private func ensureDecompressionSession() {
    var newDesc: CMVideoFormatDescription?
    if isHevc {
      guard let v = vps, let s = sps, let p = pps else { return }
      let status = v.withUnsafeBytes { vb in
        s.withUnsafeBytes { sb in
          p.withUnsafeBytes { pb in
            let ptrs: [UnsafePointer<UInt8>] = [
              vb.bindMemory(to: UInt8.self).baseAddress!,
              sb.bindMemory(to: UInt8.self).baseAddress!,
              pb.bindMemory(to: UInt8.self).baseAddress!,
            ]
            let sizes = [v.count, s.count, p.count]
            return CMVideoFormatDescriptionCreateFromHEVCParameterSets(
              allocator: kCFAllocatorDefault,
              parameterSetCount: 3,
              parameterSetPointers: ptrs,
              parameterSetSizes: sizes,
              nalUnitHeaderLength: 4,
              extensions: nil,
              formatDescriptionOut: &newDesc
            )
          }
        }
      }
      if status != noErr {
        recordError("HEVC format desc error \(status)")
        return
      }
    } else {
      guard let s = sps, let p = pps else { return }
      let status = s.withUnsafeBytes { sb in
        p.withUnsafeBytes { pb in
          let ptrs: [UnsafePointer<UInt8>] = [
            sb.bindMemory(to: UInt8.self).baseAddress!,
            pb.bindMemory(to: UInt8.self).baseAddress!,
          ]
          let sizes = [s.count, p.count]
          return CMVideoFormatDescriptionCreateFromH264ParameterSets(
            allocator: kCFAllocatorDefault,
            parameterSetCount: 2,
            parameterSetPointers: ptrs,
            parameterSetSizes: sizes,
            nalUnitHeaderLength: 4,
            formatDescriptionOut: &newDesc
          )
        }
      }
      if status != noErr {
        recordError("H264 format desc error \(status)")
        return
      }
    }

    guard let desc = newDesc else { return }
    teardownSession()
    formatDesc = desc

    let attrs: [CFString: Any] = [
      kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
      kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
      kCVPixelBufferMetalCompatibilityKey: kCFBooleanTrue as Any,
    ]
    var newSession: VTDecompressionSession?
    let st = VTDecompressionSessionCreate(
      allocator: kCFAllocatorDefault,
      formatDescription: desc,
      decoderSpecification: nil,
      imageBufferAttributes: attrs as CFDictionary,
      outputCallback: nil,
      decompressionSessionOut: &newSession
    )
    if st == noErr, let s = newSession {
      session = s
      VTSessionSetProperty(s, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
    } else {
      recordError("VTDecompressionSessionCreate error \(st)")
    }
  }

  private func teardownSession() {
    if let s = session {
      VTDecompressionSessionInvalidate(s)
      session = nil
    }
    formatDesc = nil
  }

  private func splitAnnexBNals(_ data: Data) -> [Data] {
    var result: [Data] = []
    let bytes = [UInt8](data)
    let n = bytes.count
    var start = -1
    var i = 0
    while i < n {
      let scLen: Int
      if i + 3 < n && bytes[i] == 0 && bytes[i + 1] == 0 && bytes[i + 2] == 0 && bytes[i + 3] == 1 {
        scLen = 4
      } else if i + 2 < n && bytes[i] == 0 && bytes[i + 1] == 0 && bytes[i + 2] == 1 {
        scLen = 3
      } else {
        i += 1
        continue
      }
      if start >= 0 && i > start {
        result.append(Data(bytes[start..<i]))
      }
      i += scLen
      start = i
    }
    if start >= 0 && start < n {
      result.append(Data(bytes[start..<n]))
    }
    return result
  }
}
