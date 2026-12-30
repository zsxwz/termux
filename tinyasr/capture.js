// Only audio is received. No microphone signal is sent to the speaker.
class MicrophoneInput extends AudioWorkletProcessor {
  process(inputs) {
    const samples = inputs[0][0];
    if (samples) this.port.postMessage(samples);
    return true;
  }
}

registerProcessor('microphone-input', MicrophoneInput);
