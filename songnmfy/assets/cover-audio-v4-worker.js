/* SONGNMFY Cover audio DSP worker V4. LAME is loaded as a separate LGPL library. */
self.onmessage = (event) => {
  const message = event.data || {};
  if (message.type !== 'process') return;

  try {
    ensureMp3Encoder();

    let left = new Float32Array(message.left);
    let right = new Float32Array(message.right);
    const sampleRate = clamp(message.sampleRate, 8000, 96000);
    const speed = clamp(message.speed, 0.25, 1.75);
    const pitch = clamp(message.pitch, -7, 7);
    const sourceBpm = clamp(message.sourceBpm, 60, 200);
    const targetBpm = clamp(message.targetBpm, 60, 200);
    if (!left.length || !right.length || left.length !== right.length) {
      throw new Error('Data audio kiri/kanan tidak valid. Pilih ulang file audio sumber.');
    }
    if (!Number.isFinite(sampleRate) || sampleRate < 8000) {
      throw new Error('Sample rate audio tidak valid.');
    }

    // Speed intentionally changes both playback duration and pitch, like normal playback-rate control.
    if (Math.abs(speed - 1) >= 0.001) {
      const length = Math.max(1, Math.round(left.length / speed));
      left = resampleRate(left, speed, length);
      right = resampleRate(right, speed, length);
    }

    // Pitch is shifted independently while restoring the previous duration.
    if (Math.abs(pitch) >= 0.001) {
      const pitchRatio = Math.pow(2, pitch / 12);
      const currentLength = left.length;
      const shiftedLength = Math.max(1, Math.round(currentLength / pitchRatio));
      left = resampleRate(left, pitchRatio, shiftedLength);
      right = resampleRate(right, pitchRatio, shiftedLength);
      [left, right] = wsolaStretchPair(left, right, currentLength);
    }

    // Target BPM changes duration while preserving the pitch produced above.
    if (sourceBpm !== targetBpm) {
      const tempoRatio = sourceBpm / targetBpm;
      const targetLength = Math.max(1, Math.round(left.length * tempoRatio));
      [left, right] = wsolaStretchPair(left, right, targetLength);
    }

    const outputDuration = left.length / sampleRate;
    if (outputDuration > 720) {
      throw new Error('Hasil audio melebihi batas 12 menit. Kurangi perubahan Speed atau Tempo.');
    }

    const encoder = new self.lamejs.Mp3Encoder(2, sampleRate, 128);
    const blockSize = 1152;
    const chunks = [];
    let totalBytes = 0;

    for (let offset = 0; offset < left.length; offset += blockSize) {
      const end = Math.min(offset + blockSize, left.length);
      const leftPcm = toInt16(left.subarray(offset, end));
      const rightPcm = toInt16(right.subarray(offset, end));
      const encoded = encoder.encodeBuffer(leftPcm, rightPcm);
      if (encoded && encoded.length) {
        const chunk = new Uint8Array(encoded);
        chunks.push(chunk);
        totalBytes += chunk.length;
      }
    }
    const finalChunk = encoder.flush();
    if (finalChunk && finalChunk.length) {
      const chunk = new Uint8Array(finalChunk);
      chunks.push(chunk);
      totalBytes += chunk.length;
    }

    if (!totalBytes) throw new Error('Encoder tidak menghasilkan file MP3.');
    const output = new Uint8Array(totalBytes);
    let cursor = 0;
    for (const chunk of chunks) {
      output.set(chunk, cursor);
      cursor += chunk.length;
    }
    if (output.byteLength > 12 * 1024 * 1024) {
      throw new Error('Ukuran hasil MP3 lebih dari 12 MB. Kurangi durasi atau perubahan Tempo.');
    }
    self.postMessage({
      type: 'done',
      buffer: output.buffer,
      duration: outputDuration,
      sampleCount: left.length,
      sampleRate,
    }, [output.buffer]);
  } catch (error) {
    self.postMessage({
      type: 'error',
      message: error instanceof Error ? error.message : String(error),
    });
  }
};


function ensureMp3Encoder() {
  if (self.lamejs && typeof self.lamejs.Mp3Encoder === 'function') return;

  const sources = [
    'https://cdnjs.cloudflare.com/ajax/libs/lamejs/1.2.1/lame.min.js',
    'https://cdn.jsdelivr.net/npm/lamejs@1.2.1/lame.min.js',
    'https://unpkg.com/lamejs@1.2.1/lame.min.js',
  ];
  const failures = [];

  for (const source of sources) {
    try {
      importScripts(source);
      if (self.lamejs && typeof self.lamejs.Mp3Encoder === 'function') return;
      failures.push(`${source}: encoder tidak ditemukan setelah dimuat`);
    } catch (error) {
      failures.push(`${source}: ${error instanceof Error ? error.message : String(error)}`);
    }
  }

  throw new Error(
    'Encoder MP3 tidak dapat dimuat dari CDN yang tersedia. Pastikan internet aktif, lalu coba lagi.'
  );
}

function clamp(value, min, max) {
  const number = Number(value);
  return Number.isFinite(number) ? Math.max(min, Math.min(max, number)) : min;
}

function resampleRate(input, rate, outputLength) {
  const output = new Float32Array(outputLength);
  for (let i = 0; i < outputLength; i += 1) {
    const position = i * rate;
    const index = Math.min(Math.floor(position), input.length - 1);
    const fraction = position - index;
    const a = input[index] || 0;
    const b = input[Math.min(index + 1, input.length - 1)] || 0;
    output[i] = a + (b - a) * fraction;
  }
  return output;
}

// WSOLA (Waveform Similarity Overlap-Add) keeps pitch stable while changing duration.
function wsolaStretchPair(leftInput, rightInput, targetLength) {
  if (targetLength === leftInput.length) return [leftInput, rightInput];
  const frameSize = 2048;
  const synthesisHop = 1024;
  const overlap = frameSize - synthesisHop;
  if (leftInput.length < frameSize || targetLength < frameSize) {
    return [linearResize(leftInput, targetLength), linearResize(rightInput, targetLength)];
  }

  const stretch = targetLength / leftInput.length;
  const leftOutput = new Float32Array(targetLength);
  const rightOutput = new Float32Array(targetLength);
  const firstCount = Math.min(frameSize, targetLength);
  leftOutput.set(leftInput.subarray(0, firstCount));
  rightOutput.set(rightInput.subarray(0, firstCount));
  const searchRadius = 128;
  const searchStep = 8;
  const correlationStep = 16;

  for (let outputStart = synthesisHop; outputStart < targetLength; outputStart += synthesisHop) {
    const expected = Math.round(outputStart / stretch);
    const minStart = Math.max(0, Math.min(leftInput.length - frameSize, expected - searchRadius));
    const maxStart = Math.max(minStart, Math.min(leftInput.length - frameSize, expected + searchRadius));
    let bestStart = minStart;
    let bestScore = -Infinity;

    // Correlate the left channel once and reuse the same source offsets for right.
    for (let candidate = minStart; candidate <= maxStart; candidate += searchStep) {
      let dot = 0;
      let refEnergy = 1e-9;
      let candidateEnergy = 1e-9;
      const count = Math.min(overlap, targetLength - outputStart);
      for (let k = 0; k < count; k += correlationStep) {
        const a = leftOutput[outputStart + k];
        const b = leftInput[candidate + k];
        dot += a * b;
        refEnergy += a * a;
        candidateEnergy += b * b;
      }
      const score = dot / Math.sqrt(refEnergy * candidateEnergy);
      if (score > bestScore) {
        bestScore = score;
        bestStart = candidate;
      }
    }

    const overlapCount = Math.min(overlap, targetLength - outputStart);
    for (let k = 0; k < overlapCount; k += 1) {
      const blend = 0.5 - 0.5 * Math.cos(Math.PI * (k + 1) / (overlapCount + 1));
      const leftIncoming = leftInput[bestStart + k] || 0;
      const rightIncoming = rightInput[bestStart + k] || 0;
      leftOutput[outputStart + k] = leftOutput[outputStart + k] * (1 - blend) + leftIncoming * blend;
      rightOutput[outputStart + k] = rightOutput[outputStart + k] * (1 - blend) + rightIncoming * blend;
    }

    const remaining = Math.min(frameSize - overlap, targetLength - (outputStart + overlap));
    if (remaining > 0) {
      const sourceStart = bestStart + overlap;
      leftOutput.set(leftInput.subarray(sourceStart, sourceStart + remaining), outputStart + overlap);
      rightOutput.set(rightInput.subarray(sourceStart, sourceStart + remaining), outputStart + overlap);
    }
  }
  return [leftOutput, rightOutput];
}

function linearResize(input, length) {
  const output = new Float32Array(length);
  if (length <= 0 || input.length === 0) return output;
  const ratio = input.length / length;
  for (let i = 0; i < length; i += 1) {
    const position = i * ratio;
    const index = Math.floor(position);
    const fraction = position - index;
    const a = input[Math.min(index, input.length - 1)] || 0;
    const b = input[Math.min(index + 1, input.length - 1)] || 0;
    output[i] = a + (b - a) * fraction;
  }
  return output;
}

function toInt16(input) {
  const output = new Int16Array(input.length);
  for (let i = 0; i < input.length; i += 1) {
    const sample = Math.max(-1, Math.min(1, input[i]));
    output[i] = sample < 0 ? sample * 32768 : sample * 32767;
  }
  return output;
}
