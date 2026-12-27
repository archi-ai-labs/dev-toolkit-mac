import CoreAudio
import Foundation

/// Tells when the Mac's volume is changed, whoever does it. Only listens: no permission, nothing runs in between.
final class VolumeWatch {
    private var device = AudioObjectID(kAudioObjectUnknown), changed: AudioObjectPropertyListenerBlock!
    private static var output = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    /// The volume for the whole device, or for its first two channels where it has none.
    private static let volumes = [(kAudioDevicePropertyVolumeScalar, 0), (kAudioDevicePropertyVolumeScalar, 1), (kAudioDevicePropertyMute, 0)]
        .map { AudioObjectPropertyAddress(mSelector: $0.0, mScope: kAudioDevicePropertyScopeOutput, mElement: AudioObjectPropertyElement($0.1)) }
    private lazy var moved: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.follow() }

    init(_ heard: @escaping () -> Void) {
        changed = { _, _ in heard() }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.output, .main, moved)
        follow()
    }
    func stop() {
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.output, .main, moved)
        listen(false)
    }
    /// Another loudspeaker or headphones became the output.
    private func follow() {
        listen(false)
        var size = UInt32(MemoryLayout<AudioObjectID>.size), next = AudioObjectID(kAudioObjectUnknown)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &Self.output, 0, nil, &size, &next) == noErr else { return }
        device = next; listen(true)
    }
    private func listen(_ on: Bool) {
        guard device != kAudioObjectUnknown else { return }
        for var a in Self.volumes where AudioObjectHasProperty(device, &a) {
            if on { AudioObjectAddPropertyListenerBlock(device, &a, .main, changed) } else { AudioObjectRemovePropertyListenerBlock(device, &a, .main, changed) }
        }
        if !on { device = AudioObjectID(kAudioObjectUnknown) }
    }
}
