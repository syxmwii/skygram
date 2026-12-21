import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext
import ChatInterfaceState
import AudioWaveform
import VoiceEffects

// Voice effects: the input panel's button picks one for the voice message being recorded (locked) or reviewed. A voice
// message sent from the recording is changed before it is sent; a reviewed one is changed at once, so it can be listened
// to, and a send waits until it is. The effect is always made from the original recording, which is what recording more
// goes on from and what is saved with the chat; no effect gives it back.
extension ChatControllerImpl {
    func updateVoiceEffect(_ effect: VoiceEffect) {
        self.voiceEffect = effect
        if case .audio? = self.presentationInterfaceState.interfaceState.mediaDraftState {
            self.applyVoiceEffectToDraft()
        } else {
            // No reviewed voice message (deleted, sent, recording again): nothing waits to be sent either.
            self.cancelVoiceEffectProcessing()
            self.voiceEffectPendingSend = nil
            self.voiceEffectOriginalDraft = nil
        }
    }

    /// A recording just stopped for review: it is the original from now on, and gets the picked effect.
    func voiceDraftRecorded() {
        self.voiceEffectPendingSend = nil
        self.voiceEffectOriginalDraft = nil
        if self.voiceEffect != .none {
            self.applyVoiceEffectToDraft()
        }
    }

    /// The chat has changed under the controller: nothing of the voice effect goes with it.
    func resetVoiceEffect() {
        self.cancelVoiceEffectProcessing()
        self.voiceEffectPendingSend = nil
        self.voiceEffectOriginalDraft = nil
        self.voiceEffect = .none
        self.chatDisplayNode.textInputPanelNode?.resetVoiceEffect()
    }

    /// Whether a send of the reviewed voice message has to wait for its effect, which then sends it (`send`).
    func voiceEffectDefersSend(_ send: @escaping () -> Void) -> Bool {
        guard self.voiceEffectIsProcessing else {
            return false
        }
        self.voiceEffectPendingSend = send
        return true
    }

    /// The interface state as it is saved with the chat: a reviewed voice message as recorded, not with its effect, so
    /// that recording more and the effect button match it when the chat is opened again.
    func interfaceStateForSaving(_ interfaceState: ChatInterfaceState) -> ChatInterfaceState {
        guard let original = self.voiceEffectOriginalDraft, case let .audio(shown)? = interfaceState.mediaDraftState else {
            return interfaceState
        }
        let trimRange = mappedVoiceTrimRange(shown.trimRange, from: shown.duration, to: original.duration)
        return interfaceState.withUpdatedMediaDraftState(.audio(ChatInterfaceMediaDraftState.Audio(resource: original.resource, fileSize: original.fileSize, duration: original.duration, waveform: original.waveform, trimRange: trimRange, resumeData: original.resumeData)))
    }

    /// A trim of a reviewed voice message shown with its voice effect, made without a recorder (it is released while the
    /// app is in the background, or the chat was reopened): the trim is of the changed voice and stays on it. True if
    /// handled.
    func updateVoiceEffectDraftTrim(start: Double, end: Double) -> Bool {
        guard self.audioRecorderValue == nil, self.voiceEffectOriginalDraft != nil, case let .audio(shown)? = self.presentationInterfaceState.interfaceState.mediaDraftState else {
            return false
        }
        let trimRange: Range<Double>? = start < end ? start ..< end : nil
        self.setVoiceDraft(shown, trimRange: trimRange)
        return true
    }

    /// A voice sent straight from the recording whose effect could not be made (too long, or unreadable): it is not sent
    /// with a voice the user did not pick, but opened for review with no effect.
    func reviewRecordedVoiceWithoutEffect(_ data: RecordedAudioData) {
        self.recorderDataDisposable.set(nil)
        self.audioRecorder.set(.single(nil))
        self.recorderFeedback?.error()
        self.recorderFeedback = nil
        self.cancelVoiceEffectProcessing()
        self.voiceEffectPendingSend = nil
        self.voiceEffectOriginalDraft = nil
        self.voiceEffect = .none
        self.chatDisplayNode.textInputPanelNode?.resetVoiceEffect()

        let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max), size: Int64(data.compressedData.count))
        self.context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data.compressedData, synchronous: true)
        let waveform = data.waveform.flatMap { AudioWaveform(bitstream: $0, bitsPerSample: 5) } ?? AudioWaveform(samples: Data(count: 100 * 2), peak: 31)
        let draft = ChatInterfaceMediaDraftState.Audio(resource: resource, fileSize: Int32(data.compressedData.count), duration: data.duration, waveform: waveform, trimRange: nil, resumeData: data.resumeData)
        self.updateChatPresentationInterfaceState(animated: true, interactive: true, {
            $0.updatedInterfaceState {
                $0.withUpdatedMediaDraftState(.audio(draft))
            }.updatedInputTextPanelState { panelState in
                return panelState.withUpdatedMediaRecordingState(nil)
            }
        })
        self.updateDownButtonVisibility()
    }

    private func cancelVoiceEffectProcessing() {
        self.voiceEffectDisposable.set(nil)
        self.voiceEffectIsProcessing = false
    }

    /// The reviewed voice message with the picked effect, made from its original recording.
    private func applyVoiceEffectToDraft() {
        guard case let .audio(current)? = self.presentationInterfaceState.interfaceState.mediaDraftState else {
            return
        }
        let effect = self.voiceEffect
        let original = self.voiceEffectOriginalDraft ?? current
        self.cancelVoiceEffectProcessing()

        if effect == .none {
            self.voiceEffectOriginalDraft = nil
            if original.resource.id != current.resource.id {
                self.setVoiceDraft(original, trimRange: mappedVoiceTrimRange(current.trimRange, from: current.duration, to: original.duration))
            }
            self.finishVoiceEffectProcessing(sendPending: true)
            return
        }

        self.voiceEffectOriginalDraft = original
        self.voiceEffectIsProcessing = true
        let currentResourceId = current.resource.id
        // The recording may still be on its way to the disk: its data once it is all there.
        let originalData: Signal<Data?, NoError> = self.context.engine.resources.data(id: EngineMediaResource.Id(original.resource.id))
        |> filter { $0.isComplete }
        |> take(1)
        |> deliverOn(Queue.concurrentDefaultQueue())
        |> map { data -> Data? in
            return try? Data(contentsOf: URL(fileURLWithPath: data.path), options: [.mappedIfSafe])
        }
        self.voiceEffectDisposable.set((originalData
        |> timeout(12, queue: .mainQueue(), alternate: .single(nil))
        |> mapToSignal { data -> Signal<ProcessedVoice?, NoError> in
            guard let data else {
                return .single(nil)
            }
            return processVoice(effect, data: data)
        }
        |> deliverOnMainQueue).startStrict(next: { [weak self] processed in
            guard let self else {
                return
            }
            // A newer pick cancels this one, so this is the latest; but the voice message may have changed meanwhile
            // (sent, deleted, recorded on): then there is nothing to put it on.
            guard self.voiceEffect == effect, self.voiceEffectOriginalDraft?.resource.id == original.resource.id, case let .audio(latest)? = self.presentationInterfaceState.interfaceState.mediaDraftState, latest.resource.id == currentResourceId else {
                self.voiceEffectPendingSend = nil
                self.voiceEffectIsProcessing = false
                return
            }
            guard let processed else {
                // It could not be made (or the voice is too long): back to no effect, and a waiting send is dropped, so
                // the voice does not go out as the user did not pick it.
                self.voiceEffectPendingSend = nil
                self.voiceEffectIsProcessing = false
                self.voiceEffect = .none
                self.voiceEffectOriginalDraft = nil
                if original.resource.id != latest.resource.id {
                    self.setVoiceDraft(original, trimRange: mappedVoiceTrimRange(latest.trimRange, from: latest.duration, to: original.duration))
                }
                self.chatDisplayNode.textInputPanelNode?.resetVoiceEffect()
                return
            }
            let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max), size: Int64(processed.data.count))
            self.context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: processed.data, synchronous: true)
            // Recording more goes on from the original (`withAudioRecorder`), not from this.
            let draft = ChatInterfaceMediaDraftState.Audio(resource: resource, fileSize: Int32(processed.data.count), duration: processed.duration, waveform: AudioWaveform(bitstream: processed.waveform, bitsPerSample: 5), trimRange: nil, resumeData: nil)
            self.setVoiceDraft(draft, trimRange: mappedVoiceTrimRange(latest.trimRange, from: latest.duration, to: processed.duration))
            self.finishVoiceEffectProcessing(sendPending: true)
        }))
    }

    private func finishVoiceEffectProcessing(sendPending: Bool) {
        self.voiceEffectIsProcessing = false
        if sendPending, let send = self.voiceEffectPendingSend {
            self.voiceEffectPendingSend = nil
            send()
        }
    }

    private func setVoiceDraft(_ draft: ChatInterfaceMediaDraftState.Audio, trimRange: Range<Double>?) {
        let value = ChatInterfaceMediaDraftState.Audio(resource: draft.resource, fileSize: draft.fileSize, duration: draft.duration, waveform: draft.waveform, trimRange: trimRange, resumeData: draft.resumeData)
        self.updateChatPresentationInterfaceState(animated: true, interactive: true, {
            $0.updatedInterfaceState { $0.withUpdatedMediaDraftState(.audio(value)) }
        })
    }
}

/// The recorded voice with `effect`, to be sent (as it is with no effect), and whether the effect could not be made (too
/// long, or unreadable): then the recorded voice comes back as it is, not to be sent.
func recordedVoiceWithEffect(_ data: RecordedAudioData?, effect: VoiceEffect) -> Signal<(RecordedAudioData?, Bool), NoError> {
    guard let data, effect != .none, data.duration >= 0.5 else {
        return .single((data, false))
    }
    return processVoice(effect, data: data.compressedData)
    |> map { processed -> (RecordedAudioData?, Bool) in
        guard let processed else {
            return (data, true)
        }
        return (RecordedAudioData(compressedData: processed.data, resumeData: nil, duration: processed.duration, waveform: processed.waveform, trimRange: nil), false)
    }
}

/// A trim stays as it was; one that reached the end of the recording reaches the end of the changed one (an echo and a
/// cave add a tail).
func mappedVoiceTrimRange(_ range: Range<Double>?, from oldDuration: Double, to newDuration: Double) -> Range<Double>? {
    guard let range else {
        return nil
    }
    let lower = min(range.lowerBound, max(0.0, newDuration - 0.5))
    let upper = range.upperBound >= oldDuration - 0.05 ? newDuration : min(range.upperBound, newDuration)
    if upper <= lower {
        return nil
    }
    return lower ..< upper
}
