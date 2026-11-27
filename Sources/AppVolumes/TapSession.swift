import CoreAudio
import AudioToolbox
import Foundation
import Accelerate

/// Captures (and mutes) a set of processes, then plays them to the output device scaled by `gain`.
final class TapSession {
    let gain = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private(set) var processIDs: Set<AudioObjectID>
    let device: AudioObjectID
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var current: UnsafeMutablePointer<Float>?

    init?(processes: Set<AudioObjectID>, outputDevice: AudioObjectID, gain g: Float) {
        gain.initialize(to: g)
        processIDs = processes
        device = outputDevice
        guard let uid = CA.getString(outputDevice, kAudioDevicePropertyDeviceUID) else { return nil }

        let desc = CATapDescription(stereoMixdownOfProcesses: Array(processes))
        desc.uuid = UUID()
        desc.muteBehavior = .mutedWhenTapped
        desc.isPrivate = true
        desc.name = "AppVolumes tap"
        guard AudioHardwareCreateProcessTap(desc, &tapID) == noErr else { return nil }

        let dict: [String: Any] = [
            kAudioAggregateDeviceNameKey: "AppVolumes-\(desc.uuid.uuidString.prefix(8))",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: uid,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: desc.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        guard AudioHardwareCreateAggregateDevice(dict as CFDictionary, &aggID) == noErr else { stop(); return nil }

        let g = gain
        let cur = UnsafeMutablePointer<Float>.allocate(capacity: 1)
        cur.initialize(to: g.pointee)
        current = cur
        let st = AudioDeviceCreateIOProcIDWithBlock(&procID, aggID, nil) { _, inData, _, outData, _ in
            let target = g.pointee
            var start = cur.pointee
            let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inData))
            let outs = UnsafeMutableAudioBufferListPointer(outData)
            guard ins.count > 0 else { return }
            // Assumes interleaved Float32 (what the tap + output devices deliver).
            for i in 0..<outs.count {
                let ob = outs[i]
                guard let od = ob.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let ib = ins[min(i, ins.count - 1)]
                let oc = max(Int(ob.mNumberChannels), 1)
                let ic = max(Int(ib.mNumberChannels), 1)
                let outFrames = Int(ob.mDataByteSize) / (4 * oc)
                guard let id = ib.mData?.assumingMemoryBound(to: Float.self) else {
                    memset(od, 0, Int(ob.mDataByteSize)); continue
                }
                let n = min(outFrames, Int(ib.mDataByteSize) / (4 * ic))
                if n < outFrames { memset(od + n * oc, 0, (outFrames - n) * oc * 4) }
                if n == 0 { continue }
                if ic == oc {
                    let count = vDSP_Length(n * oc)
                    if abs(target - start) > 1e-4 {
                        // Smooth ramp across the buffer: no zipper noise when dragging the slider.
                        let step = (target - start) / Float(n)
                        var gf = start
                        for f in 0..<n {
                            for c in 0..<oc { od[f * oc + c] = id[f * oc + c] * gf }
                            gf += step
                        }
                        start = target
                    } else {
                        var gg = target
                        vDSP_vsmul(id, 1, &gg, od, 1, count)
                    }
                    var lo: Float = -1, hi: Float = 1
                    vDSP_vclip(od, 1, &lo, &hi, od, 1, count)
                } else {
                    // Channel-count mismatch (e.g. stereo tap -> multichannel device): map by clamping index.
                    memset(od, 0, n * oc * 4)
                    var gg = target
                    for c in 0..<oc {
                        let src = ic == 1 ? 0 : min(c, ic - 1)
                        vDSP_vsmul(id + src, vDSP_Stride(ic), &gg, od + c, vDSP_Stride(oc), vDSP_Length(n))
                    }
                    var lo: Float = -1, hi: Float = 1
                    vDSP_vclip(od, 1, &lo, &hi, od, 1, vDSP_Length(n * oc))
                    start = target
                }
            }
            cur.pointee = target
        }
        guard st == noErr, let procID, AudioDeviceStart(aggID, procID) == noErr else { stop(); return nil }
    }

    func stop() {
        if let procID, aggID != kAudioObjectUnknown {
            AudioDeviceStop(aggID, procID)
            AudioDeviceDestroyIOProcID(aggID, procID)
        }
        procID = nil
        if aggID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggID); aggID = AudioObjectID(kAudioObjectUnknown) }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID); tapID = AudioObjectID(kAudioObjectUnknown) }
    }

    deinit { stop(); gain.deallocate(); current?.deallocate() }
}
