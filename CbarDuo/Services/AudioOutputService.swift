import AudioToolbox
@preconcurrency import CoreAudio
import Foundation

@MainActor
final class AudioOutputService {
    var onStatusChange: ((AudioStatus) -> Void)?

    private typealias PropertyListener = AudioObjectPropertyListenerBlock

    private struct ListenerRegistration {
        let objectID: AudioObjectID
        let address: AudioObjectPropertyAddress
        let listener: PropertyListener
    }

    private static let systemObject = AudioObjectID(kAudioObjectSystemObject)

    private let listenerQueue = DispatchQueue(label: "com.cojonesnaut.cbarduo.audio-listeners", qos: .utility)
    private var systemListeners: [ListenerRegistration] = []
    private var deviceListeners: [ListenerRegistration] = []
    private var currentDefaultDeviceID = AudioDeviceID(kAudioObjectUnknown)
    private var currentVolumeAddresses: [AudioObjectPropertyAddress] = []
    private var currentMuteAddress: AudioObjectPropertyAddress?
    private var currentDefaultInputID = AudioDeviceID(kAudioObjectUnknown)
    private var currentInputVolumeAddresses: [AudioObjectPropertyAddress] = []
    private var inputDeviceListeners: [ListenerRegistration] = []
    private lazy var outputWriter = VolumeWriteCoalescer(label: "com.cojonesnaut.cbarduo.output-volume") { [weak self] in
        Task { @MainActor in self?.refreshVolumes() }
    }
    private lazy var inputWriter = VolumeWriteCoalescer(label: "com.cojonesnaut.cbarduo.input-volume") { [weak self] in
        Task { @MainActor in self?.refreshVolumes() }
    }
    private var lastStatus: AudioStatus?
    private var isStarted = false

    /// Stay on the current microphone when a Bluetooth headset connects.
    var keepsMicrophone = false
    private var micLock = MicLockPolicy()
    /// Microphones muted here, by UID, with their level before.
    private var mutedInputs: [String: Double] = [:]

    func start() {
        guard !isStarted else { return }
        isStarted = true

        registerSystemListener(selector: kAudioHardwarePropertyDefaultOutputDevice)
        registerSystemListener(selector: kAudioHardwarePropertyDefaultInputDevice)
        registerSystemListener(selector: kAudioHardwarePropertyDevices)
        refresh(rebindDeviceListeners: true)
    }

    func refresh() {
        refresh(rebindDeviceListeners: false)
    }

    /// Sets the output level. The write happens on a background queue (only
    /// the latest level is applied), so dragging never waits on the hardware.
    @discardableResult
    func setVolume(_ level: Double) -> Bool {
        guard currentDefaultDeviceID != kAudioObjectUnknown,
              !currentVolumeAddresses.isEmpty,
              lastStatus?.volume.isSettable
                ?? currentVolumeAddresses.allSatisfy({ isSettable(objectID: currentDefaultDeviceID, address: $0) })
        else { return false }

        let scalar = Float32(min(max(level, 0), 1))
        outputWriter.submit(.init(device: currentDefaultDeviceID, addresses: currentVolumeAddresses, level: scalar))

        // Raising the level unmutes, written once rather than on every step.
        if scalar > 0,
           lastStatus?.volume.isMuted == true,
           var muteAddress = currentMuteAddress,
           isSettable(objectID: currentDefaultDeviceID, address: muteAddress) {
            var unmuted: UInt32 = 0
            _ = AudioObjectSetPropertyData(
                currentDefaultDeviceID,
                &muteAddress,
                0,
                nil,
                UInt32(MemoryLayout<UInt32>.size),
                &unmuted
            )
        }
        return true
    }

    /// Sets the default input device's level (0–1), like the Input slider in
    /// Sound settings. Written on a background queue, latest level only.
    @discardableResult
    func setInputVolume(_ level: Double) -> Bool {
        guard currentDefaultInputID != kAudioObjectUnknown,
              !currentInputVolumeAddresses.isEmpty,
              lastStatus?.inputVolume.isSettable
                ?? currentInputVolumeAddresses.allSatisfy({ isSettable(objectID: currentDefaultInputID, address: $0) })
        else { return false }

        let scalar = Float32(min(max(level, 0), 1))
        inputWriter.submit(.init(device: currentDefaultInputID, addresses: currentInputVolumeAddresses, level: scalar))

        // Raising the level unmutes, as it does for the output.
        if scalar > 0,
           lastStatus?.inputVolume.isMuted == true,
           let address = muteAddress(deviceID: currentDefaultInputID, scope: kAudioDevicePropertyScopeInput) {
            _ = write(UInt32(0), to: currentDefaultInputID, address: address)
        }
        return true
    }

    /// Mutes the default microphone itself, so every app using it hears
    /// nothing. Like switching devices, this opens no capture stream and needs
    /// no microphone permission.
    @discardableResult
    func setInputMuted(_ muted: Bool) -> Bool {
        let result = setMuted(muted, microphone: currentDefaultInputID)
        refreshVolumes()
        return result
    }

    /// Unmutes what was muted here. macOS shows no mute for microphones, so one
    /// left muted after CbarDuo quits would be silent with nothing to say why.
    func unmuteInputs() {
        for uid in mutedInputs.keys {
            guard let deviceID = deviceID(forUID: uid) else { continue }
            setMuted(false, microphone: deviceID)
        }
    }

    @discardableResult
    private func setMuted(_ muted: Bool, microphone deviceID: AudioDeviceID) -> Bool {
        let status = readInputVolumeStatus(deviceID: deviceID)
        guard let uid = readString(objectID: deviceID, selector: kAudioDevicePropertyDeviceUID),
              let plan = MicMutePlan.make(muted: muted, microphone: status, levelBefore: mutedInputs[uid])
        else { return false }

        var succeeded = true
        if let mute = plan.mute,
           let address = muteAddress(deviceID: deviceID, scope: kAudioDevicePropertyScopeInput) {
            succeeded = write(UInt32(mute ? 1 : 0), to: deviceID, address: address)
        }
        if let level = plan.level {
            for address in volumeAddresses(deviceID: deviceID, scope: kAudioDevicePropertyScopeInput) {
                succeeded = write(Float32(level), to: deviceID, address: address) && succeeded
            }
        }
        if succeeded { mutedInputs[uid] = muted ? (status.level ?? 0) : nil }
        return succeeded
    }

    private func write<T: BitwiseCopyable>(
        _ value: T,
        to deviceID: AudioDeviceID,
        address: AudioObjectPropertyAddress
    ) -> Bool {
        var address = address
        var value = value
        return AudioObjectSetPropertyData(deviceID, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    @discardableResult
    func setMuted(_ muted: Bool) -> Bool {
        guard currentDefaultDeviceID != kAudioObjectUnknown,
              var address = currentMuteAddress,
              isSettable(objectID: currentDefaultDeviceID, address: address)
        else { return false }

        var value: UInt32 = muted ? 1 : 0
        let result = AudioObjectSetPropertyData(
            currentDefaultDeviceID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &value
        )
        refreshVolumes()
        return result == noErr
    }

    @discardableResult
    func setDefaultOutput(uid: String) -> Bool {
        guard let deviceID = deviceID(forUID: uid), deviceID != kAudioObjectUnknown else {
            return false
        }
        if deviceID == currentDefaultDeviceID {
            return true
        }

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard isSettable(objectID: Self.systemObject, address: address) else {
            return false
        }

        // Read before the switch; afterwards the two never match.
        let effectsFollow = Self.soundEffectsFollow(
            effects: readUInt32(
                objectID: Self.systemObject,
                selector: kAudioHardwarePropertyDefaultSystemOutputDevice
            ) ?? kAudioObjectUnknown,
            output: readDefaultOutputDeviceID()
        )
        var value = deviceID
        let result = AudioObjectSetPropertyData(
            Self.systemObject,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &value
        )
        if result == noErr, effectsFollow {
            moveSoundEffects(to: deviceID)
        }
        refresh(rebindDeviceListeners: true)
        return result == noErr && currentDefaultDeviceID == deviceID
    }

    /// Whether alert sounds play through the selected output. macOS exposes no
    /// readable flag for that choice in Sound settings, which simply moves both
    /// devices at once, so equal devices are read as it. Alert sounds the user
    /// sent to another device are left alone.
    nonisolated static func soundEffectsFollow(effects: AudioDeviceID, output: AudioDeviceID) -> Bool {
        effects != kAudioObjectUnknown && effects == output
    }

    /// Some outputs (AirPlay, aggregates) refuse the role; alert sounds then
    /// stay where they are.
    private func moveSoundEffects(to deviceID: AudioDeviceID) {
        var eligible: UInt32 = 0
        try? deviceID.read(
            kAudioDevicePropertyDeviceCanBeDefaultSystemDevice,
            scope: kAudioDevicePropertyScopeOutput,
            into: &eligible
        )
        guard eligible != 0 else { return }
        try? Self.systemObject.write(kAudioHardwarePropertyDefaultSystemOutputDevice, value: deviceID)
    }

    /// Switches the system default input device. Reading and switching the
    /// default input only touches Core Audio device properties; it never opens
    /// a capture stream, so it does not trigger the microphone permission prompt.
    @discardableResult
    func setDefaultInput(uid: String) -> Bool {
        guard let deviceID = deviceID(forUID: uid), deviceID != kAudioObjectUnknown else {
            return false
        }
        if deviceID == readDefaultInputDeviceID() {
            micLock.userChose(uid)
            return true
        }

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard isSettable(objectID: Self.systemObject, address: address) else {
            return false
        }

        var value = deviceID
        let result = AudioObjectSetPropertyData(
            Self.systemObject,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &value
        )
        if result == noErr { micLock.userChose(uid) }
        refresh()
        return result == noErr && readDefaultInputDeviceID() == deviceID
    }

    /// Puts the input back when a Bluetooth headset took it by connecting.
    private func applyMicLock(current: AudioDeviceStatus?, inputs: [AudioDeviceStatus]) {
        let lidIsClosed = keepsMicrophone && LidState.isClosed
        guard let microphone = micLock.update(
            current: current,
            // Nothing to go back to: the lid turns the built-in microphone off.
            inputs: lidIsClosed ? inputs.filter { $0.transport != .builtIn } : inputs,
            isEnabled: keepsMicrophone,
            at: ProcessInfo.processInfo.systemUptime
        ) else { return }

        // The headset is still being set up, and a switch made in the middle
        // of that is sometimes taken straight back.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, keepsMicrophone, micLock.kept == microphone else { return }
            setDefaultInput(uid: microphone)
        }
    }

    /// Re-reads only the output and input levels. Used while a slider is
    /// dragged and for volume/mute notifications, so each step does not
    /// re-enumerate every audio device.
    private func refreshVolumes() {
        guard var status = lastStatus else {
            refresh()
            return
        }
        status.volume = readVolumeStatus(deviceID: currentDefaultDeviceID)
        status.inputVolume = readInputVolumeStatus(deviceID: currentDefaultInputID)
        publish(status)
    }

    /// Re-reads only the call mode when the headset changes format. Not a full
    /// refresh: mid-switch it can report no channels, which would briefly drop
    /// it from the device list.
    private func refreshCallMode() {
        guard var status = lastStatus else { return }
        status.outputIsInCallMode = readIsInCallMode(deviceID: currentDefaultDeviceID)
        publish(status)
    }

    private func readIsInCallMode(deviceID: AudioDeviceID) -> Bool {
        let transport = transport(of: deviceID)
        guard transport.isBluetooth else { return false }
        var sampleRate: Float64 = 0
        try? deviceID.read(kAudioDevicePropertyNominalSampleRate, into: &sampleRate)
        return AudioStatus.isCallMode(
            transport: transport,
            outputChannels: deviceID.readOutputChannelCount(),
            sampleRate: sampleRate
        )
    }

    private func transport(of deviceID: AudioDeviceID) -> AudioDeviceTransport {
        transport(from: readUInt32(objectID: deviceID, selector: kAudioDevicePropertyTransportType)
            ?? kAudioDeviceTransportTypeUnknown)
    }

    private func refresh(rebindDeviceListeners: Bool) {
        let defaultDeviceID = readDefaultOutputDeviceID()
        if rebindDeviceListeners || defaultDeviceID != currentDefaultDeviceID {
            currentDefaultDeviceID = defaultDeviceID
            bindDefaultDeviceListeners()
        }

        let outputDevices = selectableOutputDevices()
        let defaultOutput = outputDevices.first { $0.uid == makeDeviceStatus(defaultDeviceID)?.uid }
            ?? makeDeviceStatus(defaultDeviceID)
        let bluetoothOutputs = outputDevices
            .filter { $0.isAlive && $0.transport.isBluetooth }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        let volume = readVolumeStatus(deviceID: defaultDeviceID)
        let inputDevices = selectableInputDevices()
        let defaultInputID = readDefaultInputDeviceID()
        if rebindDeviceListeners || defaultInputID != currentDefaultInputID {
            currentDefaultInputID = defaultInputID
            bindDefaultInputListeners()
        }
        let inputVolume = readInputVolumeStatus(deviceID: defaultInputID)
        let currentInput = makeDeviceStatus(defaultInputID)
        let defaultInput = inputDevices.first { $0.uid == currentInput?.uid }
        publish(
            AudioStatus(
                isAvailable: defaultOutput != nil || !outputDevices.isEmpty,
                defaultOutput: defaultOutput,
                volume: volume,
                connectedBluetoothOutputs: bluetoothOutputs,
                availableOutputs: outputDevices,
                defaultInput: defaultInput,
                availableInputs: inputDevices,
                inputVolume: inputVolume,
                outputIsInCallMode: readIsInCallMode(deviceID: defaultDeviceID)
            )
        )
        applyMicLock(current: currentInput, inputs: inputDevices)
    }

    private func registerSystemListener(selector: AudioObjectPropertySelector) {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let listener: PropertyListener = { [weak self] _, _ in
            Task { @MainActor in self?.refresh(rebindDeviceListeners: true) }
        }
        guard AudioObjectAddPropertyListenerBlock(Self.systemObject, &address, listenerQueue, listener) == noErr else {
            return
        }
        systemListeners.append(ListenerRegistration(objectID: Self.systemObject, address: address, listener: listener))
    }

    private func bindDefaultDeviceListeners() {
        removeListeners(&deviceListeners)
        currentVolumeAddresses = []
        currentMuteAddress = nil

        guard currentDefaultDeviceID != kAudioObjectUnknown else { return }
        currentVolumeAddresses = volumeAddresses(deviceID: currentDefaultDeviceID)
        currentMuteAddress = muteAddress(deviceID: currentDefaultDeviceID)

        var addresses = currentVolumeAddresses
        if let currentMuteAddress { addresses.append(currentMuteAddress) }
        let aliveAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsAlive,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        addresses.append(aliveAddress)
        if transport(of: currentDefaultDeviceID).isBluetooth {
            addresses.append(AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyNominalSampleRate,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            ))
            addresses.append(AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreamConfiguration,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ))
        }

        for var address in addresses {
            let selector = address.mSelector
            let listener: PropertyListener = { [weak self] _, _ in
                Task { @MainActor in
                    switch selector {
                    case kAudioDevicePropertyDeviceIsAlive: self?.refresh()
                    case kAudioDevicePropertyNominalSampleRate, kAudioDevicePropertyStreamConfiguration:
                        self?.refreshCallMode()
                    default: self?.refreshVolumes()
                    }
                }
            }
            guard AudioObjectAddPropertyListenerBlock(currentDefaultDeviceID, &address, listenerQueue, listener) == noErr else {
                continue
            }
            deviceListeners.append(
                ListenerRegistration(objectID: currentDefaultDeviceID, address: address, listener: listener)
            )
        }
    }

    /// Keeps the input level and mute current when they change elsewhere
    /// (Sound settings, another app).
    private func bindDefaultInputListeners() {
        removeListeners(&inputDeviceListeners)
        currentInputVolumeAddresses = []
        guard currentDefaultInputID != kAudioObjectUnknown else { return }
        currentInputVolumeAddresses = volumeAddresses(deviceID: currentDefaultInputID, scope: kAudioDevicePropertyScopeInput)
        let muteAddress = muteAddress(deviceID: currentDefaultInputID, scope: kAudioDevicePropertyScopeInput)
        for var address in currentInputVolumeAddresses + [muteAddress].compactMap({ $0 }) {
            let listener: PropertyListener = { [weak self] _, _ in
                Task { @MainActor in self?.refreshVolumes() }
            }
            guard AudioObjectAddPropertyListenerBlock(currentDefaultInputID, &address, listenerQueue, listener) == noErr else {
                continue
            }
            inputDeviceListeners.append(
                ListenerRegistration(objectID: currentDefaultInputID, address: address, listener: listener)
            )
        }
    }

    private func readDefaultOutputDeviceID() -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return readUInt32(objectID: Self.systemObject, address: &address) ?? kAudioObjectUnknown
    }

    private func readDefaultInputDeviceID() -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return readUInt32(objectID: Self.systemObject, address: &address) ?? kAudioObjectUnknown
    }

    private func readAudioDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(Self.systemObject, &address, 0, nil, &dataSize) == noErr,
              dataSize >= MemoryLayout<AudioDeviceID>.size else { return [] }

        var devices = [AudioDeviceID](
            repeating: kAudioObjectUnknown,
            count: Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        )
        let result = devices.withUnsafeMutableBytes { bytes in
            AudioObjectGetPropertyData(Self.systemObject, &address, 0, nil, &dataSize, bytes.baseAddress!)
        }
        // Per-app volume's private taps and aggregates are not devices to offer.
        return result == noErr ? devices.filter { !Self.isOwnPlumbing($0) } : []
    }

    private static func isOwnPlumbing(_ deviceID: AudioDeviceID) -> Bool {
        var transport: UInt32 = 0
        try? deviceID.read(kAudioDevicePropertyTransportType, into: &transport)
        guard transport == kAudioDeviceTransportTypeAggregate else { return false }
        return (try? deviceID.readString(kAudioObjectPropertyName))?.hasPrefix(PerAppAudio.plumbingNamePrefix) == true
    }

    private func selectableOutputDevices() -> [AudioDeviceStatus] {
        var seen = Set<String>()
        return readAudioDeviceIDs()
            .filter(isOutputDevice)
            .filter { !isHidden($0) }
            .filter(canBeDefaultOutput)
            .compactMap(makeDeviceStatus)
            .filter(\.isAlive)
            .filter { seen.insert($0.uid).inserted }
            .sorted(by: Self.compareForPicker)
    }

    private func selectableInputDevices() -> [AudioDeviceStatus] {
        var seen = Set<String>()
        return readAudioDeviceIDs()
            .filter(isInputDevice)
            .filter { !isHidden($0) }
            .filter(canBeDefaultInput)
            .compactMap(makeDeviceStatus)
            .filter(\.isAlive)
            .filter { seen.insert($0.uid).inserted }
            .sorted(by: Self.compareForPicker)
    }

    private func isInputDevice(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        return AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize) == noErr
            && dataSize >= MemoryLayout<AudioStreamID>.size
    }

    private func canBeDefaultInput(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceCanBeDefaultDevice,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        return readUInt32(objectID: deviceID, address: &address).map { $0 != 0 } ?? true
    }

    private func deviceID(forUID uid: String) -> AudioDeviceID? {
        readAudioDeviceIDs().first { makeDeviceStatus($0)?.uid == uid }
    }

    private func isHidden(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyIsHidden,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return readUInt32(objectID: deviceID, address: &address).map { $0 != 0 } ?? false
    }

    private func canBeDefaultOutput(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceCanBeDefaultDevice,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        return readUInt32(objectID: deviceID, address: &address).map { $0 != 0 } ?? true
    }

    private static func compareForPicker(_ lhs: AudioDeviceStatus, _ rhs: AudioDeviceStatus) -> Bool {
        let leftRank = sortRank(lhs.transport)
        let rightRank = sortRank(rhs.transport)
        if leftRank != rightRank { return leftRank < rightRank }
        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }

    private static func sortRank(_ transport: AudioDeviceTransport) -> Int {
        switch transport {
        case .builtIn: 0
        case .bluetooth, .bluetoothLE: 1
        case .usb: 2
        case .hdmi, .displayPort: 3
        case .airPlay: 4
        case .virtual: 5
        case .other: 6
        }
    }

    private func isOutputDevice(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        return AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize) == noErr
            && dataSize >= MemoryLayout<AudioStreamID>.size
    }

    private func makeDeviceStatus(_ deviceID: AudioDeviceID) -> AudioDeviceStatus? {
        guard deviceID != kAudioObjectUnknown else { return nil }

        let name = readString(
            objectID: deviceID,
            selector: kAudioObjectPropertyName
        ) ?? localized("Audio Device")
        let uid = readString(
            objectID: deviceID,
            selector: kAudioDevicePropertyDeviceUID
        ) ?? "audio-device-\(deviceID)"
        let alive = readUInt32(
            objectID: deviceID,
            selector: kAudioDevicePropertyDeviceIsAlive
        ).map { $0 != 0 } ?? true

        return AudioDeviceStatus(
            uid: uid,
            name: name,
            transport: transport(of: deviceID),
            isAlive: alive,
            modelUID: readString(objectID: deviceID, selector: kAudioDevicePropertyModelUID),
            manufacturer: readString(objectID: deviceID, selector: kAudioObjectPropertyManufacturer),
            terminalType: readTerminalType(deviceID: deviceID)
        )
    }

    private func readTerminalType(deviceID: AudioDeviceID) -> AudioDeviceTerminalType {
        var streamsAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &streamsAddress, 0, nil, &dataSize) == noErr,
              dataSize >= MemoryLayout<AudioStreamID>.size else { return .unavailable }

        var streams = [AudioStreamID](
            repeating: kAudioObjectUnknown,
            count: Int(dataSize) / MemoryLayout<AudioStreamID>.size
        )
        let result = streams.withUnsafeMutableBytes { bytes in
            AudioObjectGetPropertyData(deviceID, &streamsAddress, 0, nil, &dataSize, bytes.baseAddress!)
        }
        guard result == noErr else { return .unavailable }

        for stream in streams {
            guard let value = readUInt32(objectID: stream, selector: kAudioStreamPropertyTerminalType) else {
                continue
            }
            return value == kAudioStreamTerminalTypeHeadphones ? .headphones : .other(value)
        }
        return .unavailable
    }

    private func readVolumeStatus(
        deviceID: AudioDeviceID,
        scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput
    ) -> OutputVolumeStatus {
        guard deviceID != kAudioObjectUnknown else { return .unavailable }
        let addresses = volumeAddresses(deviceID: deviceID, scope: scope)
        let levels = addresses.compactMap { address -> Float32? in
            var address = address
            return readFloat32(objectID: deviceID, address: &address)
        }
        guard !levels.isEmpty else { return .unavailable }

        let level = levels.reduce(0, +) / Float32(levels.count)
        let muted: Bool
        if var address = muteAddress(deviceID: deviceID, scope: scope) {
            muted = readUInt32(objectID: deviceID, address: &address).map { $0 != 0 } ?? false
        } else {
            muted = false
        }

        return OutputVolumeStatus(
            level: min(max(Double(level), 0), 1),
            isMuted: muted,
            isSettable: addresses.allSatisfy { isSettable(objectID: deviceID, address: $0) },
            isMuteSettable: muteAddress(deviceID: deviceID, scope: scope).map {
                isSettable(objectID: deviceID, address: $0)
            } ?? false
        )
    }

    /// Some USB microphones can be muted but have no level to read.
    private func readInputVolumeStatus(deviceID: AudioDeviceID) -> OutputVolumeStatus {
        var status = readVolumeStatus(deviceID: deviceID, scope: kAudioDevicePropertyScopeInput)
        if status.level == nil, deviceID != kAudioObjectUnknown,
           var address = muteAddress(deviceID: deviceID, scope: kAudioDevicePropertyScopeInput) {
            status.isMuted = readUInt32(objectID: deviceID, address: &address).map { $0 != 0 } ?? false
            status.isMuteSettable = isSettable(objectID: deviceID, address: address)
        }
        return status
    }

    private func volumeAddresses(
        deviceID: AudioDeviceID,
        scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput
    ) -> [AudioObjectPropertyAddress] {
        // The virtual main volume is what Control Center and the volume keys
        // use: a single continuous control that preserves left/right balance.
        let virtualMain = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        if hasProperty(objectID: deviceID, address: virtualMain) { return [virtualMain] }

        let main = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        if hasProperty(objectID: deviceID, address: main) { return [main] }

        var channelElements = preferredStereoChannels(deviceID: deviceID, scope: scope)
        if channelElements.isEmpty { channelElements = Array(1...32) }
        var seen: Set<UInt32> = []
        return channelElements.compactMap { element in
            guard element > 0, seen.insert(element).inserted else { return nil }
            let address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: scope,
                mElement: element
            )
            return hasProperty(objectID: deviceID, address: address) ? address : nil
        }
    }

    private func preferredStereoChannels(
        deviceID: AudioDeviceID,
        scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput
    ) -> [UInt32] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyPreferredChannelsForStereo,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var channels: [UInt32] = [0, 0]
        var dataSize = UInt32(MemoryLayout<UInt32>.size * channels.count)
        let result = channels.withUnsafeMutableBytes { bytes in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, bytes.baseAddress!)
        }
        return result == noErr ? channels : []
    }

    private func muteAddress(
        deviceID: AudioDeviceID,
        scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput
    ) -> AudioObjectPropertyAddress? {
        let address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        return hasProperty(objectID: deviceID, address: address) ? address : nil
    }

    private func transport(from value: UInt32) -> AudioDeviceTransport {
        switch value {
        case kAudioDeviceTransportTypeBuiltIn: return .builtIn
        case kAudioDeviceTransportTypeBluetooth: return .bluetooth
        case kAudioDeviceTransportTypeBluetoothLE: return .bluetoothLE
        case kAudioDeviceTransportTypeAirPlay: return .airPlay
        case kAudioDeviceTransportTypeUSB: return .usb
        case kAudioDeviceTransportTypeHDMI: return .hdmi
        case kAudioDeviceTransportTypeDisplayPort: return .displayPort
        case kAudioDeviceTransportTypeVirtual: return .virtual
        default: return .other
        }
    }

    private func readString(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector
    ) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var dataSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &dataSize, &value) == noErr else {
            return nil
        }
        return value?.takeRetainedValue() as String?
    }

    private func readUInt32(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector
    ) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return readUInt32(objectID: objectID, address: &address)
    }

    private func readUInt32(
        objectID: AudioObjectID,
        address: inout AudioObjectPropertyAddress
    ) -> UInt32? {
        var value: UInt32 = 0
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(objectID, &address, 0, nil, &dataSize, &value) == noErr ? value : nil
    }

    private func readFloat32(
        objectID: AudioObjectID,
        address: inout AudioObjectPropertyAddress
    ) -> Float32? {
        var value: Float32 = 0
        var dataSize = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(objectID, &address, 0, nil, &dataSize, &value) == noErr ? value : nil
    }

    private func hasProperty(objectID: AudioObjectID, address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        return AudioObjectHasProperty(objectID, &address)
    }

    private func isSettable(objectID: AudioObjectID, address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(objectID, &address, &settable) == noErr && settable.boolValue
    }

    private func publish(_ status: AudioStatus) {
        guard status != lastStatus else { return }
        lastStatus = status
        onStatusChange?(status)
    }

    private func removeListeners(_ listeners: inout [ListenerRegistration]) {
        for registration in listeners {
            var address = registration.address
            AudioObjectRemovePropertyListenerBlock(
                registration.objectID,
                &address,
                listenerQueue,
                registration.listener
            )
        }
        listeners.removeAll()
    }

    deinit {
        for registration in deviceListeners + inputDeviceListeners + systemListeners {
            var address = registration.address
            AudioObjectRemovePropertyListenerBlock(
                registration.objectID,
                &address,
                listenerQueue,
                registration.listener
            )
        }
    }
}
