import AVFoundation
import MediaToolbox
import TranscribeKit

/// Playback of a recording with computer audio: the file keeps the microphone left and the call right, but you hear
/// both in both ears, each a little toward its own side (`Stereo.spread`). Mono files and other formats play as they are.
enum PlaybackMix {
    /// The mix for a two-channel file, or nil. The file and transcription never change; only what you hear does.
    static func audioMix(for asset: AVAsset) async -> AVAudioMix? {
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let format = try? await track.load(.formatDescriptions).first,
              format.audioStreamBasicDescription?.mChannelsPerFrame == 2 else { return nil }
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0, clientInfo: nil,
            init: { _, _, storage in
                let stereo = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
                stereo.initialize(to: false)
                storage.pointee = UnsafeMutableRawPointer(stereo)
            },
            finalize: { tap in MTAudioProcessingTapGetStorage(tap).assumingMemoryBound(to: Bool.self).deallocate() },
            // The tap hands us 32-bit float; anything else passes through untouched.
            prepare: { tap, _, format in
                let f = format.pointee
                MTAudioProcessingTapGetStorage(tap).assumingMemoryBound(to: Bool.self).pointee =
                    f.mFormatID == kAudioFormatLinearPCM && f.mFormatFlags & kAudioFormatFlagIsFloat != 0
                    && f.mBitsPerChannel == 32 && f.mChannelsPerFrame == 2
            },
            unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr,
                      MTAudioProcessingTapGetStorage(tap).assumingMemoryBound(to: Bool.self).pointee else { return }
                let list = UnsafeMutableAudioBufferListPointer(buffers)
                let count = Int(framesOut.pointee)
                if list.count == 2, let l = list[0].mData, let r = list[1].mData {
                    Stereo.spread(left: l.assumingMemoryBound(to: Float.self), right: r.assumingMemoryBound(to: Float.self),
                                  stride: 1, frames: count, near: Stereo.playbackNear)
                } else if list.count == 1, list[0].mNumberChannels == 2, let lr = list[0].mData?.assumingMemoryBound(to: Float.self) {
                    Stereo.spread(left: lr, right: lr + 1, stride: 2, frames: count, near: Stereo.playbackNear)
                }
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr,
              let tap else { return nil }
        let input = AVMutableAudioMixInputParameters(track: track)
        input.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [input]
        return mix
    }
}
