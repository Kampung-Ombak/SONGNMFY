/**
 * Local audio preparation for SONGNMFY Cover V8.
 * Decodes the selected audio in Web Audio, then sends stereo Float32 buffers
 * to a Web Worker for speed / pitch / tempo processing and MP3 encoding.
 */
export async function processCoverAudio(file, settings = {}) {
  if (!(file instanceof Blob) || file.size < 256) {
    throw new Error('File audio kosong atau tidak valid.');
  }

  const speed = clamp(Number(settings.speed ?? 1), 0.25, 1.75);
  const pitch = clamp(Number(settings.pitch ?? 0), -7, 7);
  const sourceBpm = clamp(Math.round(Number(settings.sourceBpm ?? 120)), 60, 200);
  const targetBpm = clamp(Math.round(Number(settings.targetBpm ?? 120)), 60, 200);

  // Keep the untouched original file when no effect was requested.
  if (Math.abs(speed - 1) < 0.001 && Math.abs(pitch) < 0.001 && sourceBpm === targetBpm) {
    return file;
  }

  const AudioContextClass = window.AudioContext || window.webkitAudioContext;
  if (!AudioContextClass) {
    throw new Error('Browser ini tidak mendukung pemrosesan audio. Gunakan Chrome atau Edge terbaru.');
  }

  let audioContext;
  let audioBuffer;
  try {
    audioContext = new AudioContextClass();
    const encoded = await file.arrayBuffer();
    audioBuffer = await audioContext.decodeAudioData(encoded.slice(0));
  } catch (error) {
    throw new Error(`Tidak dapat membaca audio: ${error instanceof Error ? error.message : String(error)}`);
  } finally {
    if (audioContext && audioContext.state !== 'closed') {
      try { await audioContext.close(); } catch {}
    }
  }

  if (!audioBuffer || !Number.isFinite(audioBuffer.duration) || audioBuffer.duration <= 0) {
    throw new Error('Durasi audio tidak dapat dibaca.');
  }
  if (audioBuffer.duration > 480) {
    throw new Error('Durasi audio maksimal 8 menit.');
  }

  const sourceDuration = audioBuffer.duration;
  const expectedDuration = sourceDuration / speed * (sourceBpm / targetBpm);
  const sampleRate = 44100;
  const targetSamples = Math.max(1, Math.round(sourceDuration * sampleRate));
  let sourceLeft = audioBuffer.getChannelData(0);
  let sourceRight = audioBuffer.numberOfChannels > 1
    ? audioBuffer.getChannelData(1)
    : sourceLeft;
  const left = resampleToLength(sourceLeft, targetSamples);
  const right = resampleToLength(sourceRight, targetSamples);
  sourceLeft = null;
  sourceRight = null;
  audioBuffer = null;

  const workerUrl = new URL('./cover-audio-fidelity-v8-worker.js', import.meta.url);
  const worker = new Worker(workerUrl, { name: 'songnmfy-cover-audio' });

  try {
    const processedResult = await new Promise((resolve, reject) => {
      const timeout = window.setTimeout(() => {
        worker.terminate();
        reject(new Error('Pemrosesan audio terlalu lama. Coba file yang lebih pendek.'));
      }, 180000);

      worker.onmessage = (event) => {
        const message = event.data || {};
        if (message.type === 'error') {
          window.clearTimeout(timeout);
          reject(new Error(message.message || 'Pemrosesan audio gagal.'));
        } else if (message.type === 'done') {
          window.clearTimeout(timeout);
          resolve({ buffer: message.buffer, duration: Number(message.duration) });
        }
      };
      worker.onerror = (event) => {
        window.clearTimeout(timeout);
        reject(new Error(event.message || 'Worker pemrosesan audio gagal dijalankan.'));
      };

      worker.postMessage({
        type: 'process',
        left: left.buffer,
        right: right.buffer,
        sampleRate,
        speed,
        pitch,
        sourceBpm,
        targetBpm,
      }, [left.buffer, right.buffer]);
    });

    const mp3Buffer = processedResult?.buffer;
    const actualDuration = Number(processedResult?.duration);
    if (!(mp3Buffer instanceof ArrayBuffer) || mp3Buffer.byteLength < 256) {
      throw new Error('Hasil pemrosesan audio kosong.');
    }
    if (!Number.isFinite(actualDuration) || actualDuration <= 0) {
      throw new Error('Durasi hasil pemrosesan audio tidak valid. Silakan ulangi.');
    }
    const durationTolerance = Math.max(0.35, expectedDuration * 0.015);
    if (Math.abs(actualDuration - expectedDuration) > durationTolerance) {
      throw new Error('Speed/Tempo belum berhasil diterapkan pada audio. Silakan tekan Terapkan & Upload Ulang sekali lagi.');
    }
    const baseName = String(file.name || 'audio-cover').replace(/\.[^.]+$/, '').slice(0, 100) || 'audio-cover';
    return new File([mp3Buffer], `${baseName}-SONGNMFY.mp3`, {
      type: 'audio/mpeg',
      lastModified: Date.now(),
    });
  } finally {
    worker.terminate();
  }
}

function clamp(value, min, max) {
  return Number.isFinite(value) ? Math.min(max, Math.max(min, value)) : min;
}

function resampleToLength(input, outputLength) {
  if (input.length === outputLength) return input.slice();
  const output = new Float32Array(outputLength);
  const ratio = input.length / outputLength;
  for (let i = 0; i < outputLength; i += 1) {
    const position = i * ratio;
    const index = Math.floor(position);
    const fraction = position - index;
    const a = input[Math.min(index, input.length - 1)] || 0;
    const b = input[Math.min(index + 1, input.length - 1)] || 0;
    output[i] = a + (b - a) * fraction;
  }
  return output;
}
