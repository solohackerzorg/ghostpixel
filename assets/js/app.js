import {
  DEMO_MESSAGE,
  DEMO_PASSPHRASE,
  MAX_MESSAGE,
  capacityForDimensions,
  embedBMP,
  extractBMP,
  frameSizeForMessage,
  generateDemoStego,
  generateSampleBMP,
  parseBMP,
} from './ghostpixel-core.js';

const elements = {
  modeTabs: [...document.querySelectorAll('.mode-tab')],
  dropZone: document.querySelector('#drop-zone'),
  fileInput: document.querySelector('#file-input'),
  dropTitle: document.querySelector('#drop-title'),
  dropSubtitle: document.querySelector('#drop-subtitle'),
  loadSample: document.querySelector('#load-sample'),
  loadDemo: document.querySelector('#load-demo'),
  messageField: document.querySelector('#message-field'),
  messageInput: document.querySelector('#message-input'),
  messageCount: document.querySelector('#message-count'),
  capacityFill: document.querySelector('#capacity-fill'),
  capacityText: document.querySelector('#capacity-text'),
  passphraseField: document.querySelector('#passphrase-field'),
  passphraseInput: document.querySelector('#passphrase-input'),
  togglePassphrase: document.querySelector('#toggle-passphrase'),
  runOperation: document.querySelector('#run-operation'),
  progressLabel: document.querySelector('#progress-label'),
  progressPercent: document.querySelector('#progress-percent'),
  progressBar: document.querySelector('#progress-bar'),
  progressFill: document.querySelector('#progress-fill'),
  resultBox: document.querySelector('#result-box'),
  resultTitle: document.querySelector('#result-title'),
  resultBadge: document.querySelector('#result-badge'),
  resultText: document.querySelector('#result-text'),
  downloadOutput: document.querySelector('#download-output'),
  copyResult: document.querySelector('#copy-result'),
  useOutput: document.querySelector('#use-output'),
  errorBox: document.querySelector('#error-box'),
  inputPreview: document.querySelector('#input-preview'),
  inputPlaceholder: document.querySelector('#input-placeholder'),
  outputPreview: document.querySelector('#output-preview'),
  outputPlaceholder: document.querySelector('#output-placeholder'),
  headerTable: document.querySelector('#header-table'),
  operationLog: document.querySelector('#operation-log'),
  hexSummary: document.querySelector('#hex-summary'),
  hexBefore: document.querySelector('#hex-before'),
  hexAfter: document.querySelector('#hex-after'),
  hexBits: document.querySelector('#hex-bits'),
  telemetry: {
    file: document.querySelector('#tel-file'),
    size: document.querySelector('#tel-size'),
    dimensions: document.querySelector('#tel-dimensions'),
    offset: document.querySelector('#tel-offset'),
    pixels: document.querySelector('#tel-pixels'),
    capacity: document.querySelector('#tel-capacity'),
    frame: document.querySelector('#tel-frame'),
    stride: document.querySelector('#tel-stride'),
  },
  calcWidth: document.querySelector('#calc-width'),
  calcHeight: document.querySelector('#calc-height'),
  calcMessage: document.querySelector('#calc-message'),
  capacityOutput: document.querySelector('#capacity-output'),
};

const state = {
  mode: 'embed',
  fileName: '',
  bytes: null,
  info: null,
  outputBytes: null,
  recoveredMessage: '',
  inputUrl: '',
  outputUrl: '',
  busy: false,
};

const number = new Intl.NumberFormat('en-US');

function formatBytes(value) {
  return `${number.format(value)} bytes`;
}

function setBusy(busy) {
  state.busy = busy;
  elements.runOperation.disabled = busy;
  elements.loadSample.disabled = busy;
  elements.loadDemo.disabled = busy;
  elements.fileInput.disabled = busy;
  elements.dropZone.setAttribute('aria-disabled', String(busy));
}

function log(message) {
  const item = document.createElement('li');
  item.textContent = message;
  elements.operationLog.append(item);
  while (elements.operationLog.children.length > 30) {
    elements.operationLog.firstElementChild.remove();
  }
  elements.operationLog.scrollTop = elements.operationLog.scrollHeight;
}

function clearError() {
  elements.errorBox.hidden = true;
  elements.errorBox.textContent = '';
}

function showError(error) {
  const message = error instanceof Error ? error.message : String(error);
  elements.errorBox.textContent = message;
  elements.errorBox.hidden = false;
  log(`Error: ${message}`);
  setProgress(0, 'Operation stopped');
}

function hideResult() {
  elements.resultBox.hidden = true;
  elements.downloadOutput.hidden = true;
  elements.copyResult.hidden = true;
  elements.useOutput.hidden = true;
  state.recoveredMessage = '';
}

function showResult(title, badge, text) {
  elements.resultTitle.textContent = title;
  elements.resultBadge.textContent = badge;
  elements.resultText.textContent = text;
  elements.resultBox.hidden = false;
}

function setProgress(percent, label) {
  const safePercent = Math.max(0, Math.min(100, Math.round(percent)));
  elements.progressFill.style.width = `${safePercent}%`;
  elements.progressPercent.textContent = `${safePercent}%`;
  elements.progressLabel.textContent = label;
  elements.progressBar.setAttribute('aria-valuenow', String(safePercent));
}

function progressCallback(progress) {
  const action = progress.phase === 'embedding' ? 'Embedding' : 'Extracting';
  setProgress(
    progress.percent,
    `${action} bit ${number.format(progress.bitIndex)} / ${number.format(progress.totalBits)}`,
  );
}

function setPreview(kind, bytes) {
  const isInput = kind === 'input';
  const image = isInput ? elements.inputPreview : elements.outputPreview;
  const placeholder = isInput ? elements.inputPlaceholder : elements.outputPlaceholder;
  const urlKey = isInput ? 'inputUrl' : 'outputUrl';

  if (state[urlKey]) URL.revokeObjectURL(state[urlKey]);
  if (!bytes) {
    state[urlKey] = '';
    image.hidden = true;
    image.removeAttribute('src');
    placeholder.hidden = false;
    return '';
  }

  const url = URL.createObjectURL(new Blob([bytes], { type: 'image/bmp' }));
  state[urlKey] = url;
  image.src = url;
  image.hidden = false;
  placeholder.hidden = true;
  return url;
}

function resetOutput() {
  state.outputBytes = null;
  setPreview('output', null);
  elements.hexSummary.textContent = 'Run an operation to compare the first 32 target pixel bytes.';
  elements.hexBefore.textContent = '—';
  elements.hexAfter.textContent = '—';
  elements.hexBits.textContent = '—';
  elements.telemetry.stride.textContent = '—';
}

function updateTelemetry() {
  const info = state.info;
  elements.telemetry.file.textContent = state.fileName || '—';
  elements.telemetry.size.textContent = info ? formatBytes(info.fileBytes) : '—';
  elements.telemetry.dimensions.textContent = info ? `${info.width} × ${info.height}` : '—';
  elements.telemetry.offset.textContent = info ? `${number.format(info.pixelOffset)} bytes` : '—';
  elements.telemetry.pixels.textContent = info ? number.format(info.pixelBytes) : '—';
  elements.telemetry.capacity.textContent = info
    ? `${number.format(info.usableChars)} chars`
    : '—';

  if (info && state.mode === 'embed') {
    const sizes = frameSizeForMessage(elements.messageInput.value.length);
    elements.telemetry.frame.textContent =
      `${number.format(elements.messageInput.value.length)} chars / ${number.format(sizes.frameBytes)} bytes`;
  } else if (info) {
    elements.telemetry.frame.textContent = `${number.format(info.capacityBytes)} frame bytes max`;
  } else {
    elements.telemetry.frame.textContent = '—';
  }
}

function updateHeaderTable() {
  const info = state.info;
  if (!info) {
    elements.headerTable.innerHTML =
      '<tr><th scope="row">Status</th><td>Load a BMP to inspect its 54-byte header.</td></tr>';
    return;
  }

  const rows = [
    ['Signature', `${info.signature} (${info.signatureHex})`],
    ['Header file size', formatBytes(info.headerFileSize)],
    ['DIB header size', formatBytes(info.dibHeaderSize)],
    ['Width', `${number.format(info.width)} px (multiple of 4)`],
    ['Height', `${number.format(info.height)} px${info.topDown ? ' (top-down)' : ''}`],
    ['Colour planes', info.planes],
    ['Bits per pixel', info.bitsPerPixel],
    ['Compression', `${info.compression} (BI_RGB, uncompressed)`],
    ['Pixel data offset', formatBytes(info.pixelOffset)],
    ['Row size', `${number.format(info.rowBytes)} bytes, 0 padding bytes`],
    ['Computed pixel bytes', number.format(info.pixelBytes)],
    ['Frame capacity', `${number.format(info.capacityBytes)} bytes`],
    ['Theoretical text capacity', `${number.format(info.capacityChars)} chars`],
    ['Usable text capacity', `${number.format(info.usableChars)} chars (project cap)`],
  ];

  elements.headerTable.replaceChildren(...rows.map(([label, value]) => {
    const row = document.createElement('tr');
    const heading = document.createElement('th');
    const cell = document.createElement('td');
    heading.scope = 'row';
    heading.textContent = label;
    cell.textContent = String(value);
    row.append(heading, cell);
    return row;
  }));
}

function updateCapacity() {
  const length = elements.messageInput.value.length;
  elements.messageCount.textContent = `${number.format(length)} / ${number.format(MAX_MESSAGE)}`;

  if (!state.info) {
    elements.capacityFill.style.width = '0%';
    elements.capacityFill.parentElement.classList.remove('is-over');
    elements.capacityText.textContent = 'Load an image to calculate frame capacity.';
    updateTelemetry();
    return;
  }

  const sizes = frameSizeForMessage(length);
  const percent = state.info.capacityBytes === 0
    ? 100
    : Math.min(100, (sizes.frameBytes / state.info.capacityBytes) * 100);
  elements.capacityFill.style.width = `${percent}%`;
  elements.capacityFill.parentElement.classList.toggle(
    'is-over',
    sizes.frameBytes > state.info.capacityBytes,
  );
  elements.capacityText.textContent =
    `${number.format(length)} chars pack to ${number.format(sizes.packedBytes)} bytes. ` +
    `Frame needs ${number.format(sizes.frameBytes)} of ${number.format(state.info.capacityBytes)} available bytes.`;
  updateTelemetry();
}

function loadBytes(bytes, fileName, sourceLabel) {
  clearError();
  hideResult();
  resetOutput();
  const info = parseBMP(bytes);
  state.bytes = new Uint8Array(bytes);
  state.info = info;
  state.fileName = fileName;
  elements.dropTitle.textContent = fileName;
  elements.dropSubtitle.textContent =
    `${info.width} × ${info.height} · 24-bit BMP · ${formatBytes(info.fileBytes)} · click or drop to replace`;
  setPreview('input', state.bytes);
  updateHeaderTable();
  updateCapacity();
  setProgress(0, 'Image validated');
  log(`${sourceLabel}: ${fileName} validated. BM signature, dimensions and pixel bounds are correct.`);
  log(`Capacity: ${number.format(info.capacityBytes)} frame bytes, ${number.format(info.usableChars)} usable characters.`);
}

async function loadFile(file) {
  if (!file || state.busy) return;
  try {
    const bytes = new Uint8Array(await file.arrayBuffer());
    loadBytes(bytes, file.name, 'Loaded BMP');
  } catch (error) {
    state.bytes = null;
    state.info = null;
    state.fileName = file.name;
    updateHeaderTable();
    updateCapacity();
    showError(error);
  }
}

function setMode(mode) {
  state.mode = mode;
  for (const tab of elements.modeTabs) {
    const active = tab.dataset.mode === mode;
    tab.classList.toggle('is-active', active);
    tab.setAttribute('aria-selected', String(active));
  }

  elements.messageField.hidden = mode !== 'embed';
  elements.passphraseField.hidden = mode === 'inspect';
  elements.runOperation.textContent = {
    embed: 'Encrypt and hide message',
    extract: 'Extract and decrypt message',
    inspect: 'Inspect BMP header',
  }[mode];
  clearError();
  hideResult();
  setProgress(0, 'Ready');
  updateCapacity();
}

function hexByte(value) {
  return value.toString(16).toUpperCase().padStart(2, '0');
}

function updateHexMonitor(result, action) {
  const snapshot = result.snapshot || [];
  elements.hexSummary.textContent =
    `${action} ${number.format(result.touchedBytes)} pixel bytes. ` +
    `Start ${number.format(result.start)}, stride ${number.format(result.stride)}, ` +
    `GCD(stride, pixelBytes) = ${result.gcd}.`;
  elements.hexBefore.textContent = snapshot.map((entry) => hexByte(entry.before)).join(' ');
  elements.hexAfter.textContent = snapshot.map((entry) => hexByte(entry.after)).join(' ');
  elements.hexBits.textContent = snapshot.map((entry) => entry.bit).join('');
  elements.telemetry.stride.textContent =
    `${number.format(result.start)} / ${number.format(result.stride)}`;
  elements.telemetry.frame.textContent =
    `${number.format(result.messageLength)} chars / ${number.format(result.frameBytes)} bytes`;
}

async function runEmbed() {
  const result = await embedBMP(
    state.bytes,
    elements.messageInput.value,
    elements.passphraseInput.value,
    { onProgress: progressCallback },
  );

  state.outputBytes = result.output;
  const outputUrl = setPreview('output', result.output);
  elements.downloadOutput.href = outputUrl;
  elements.downloadOutput.hidden = false;
  elements.useOutput.hidden = false;
  updateHexMonitor(result, 'Embedded into');
  setProgress(100, 'Embedding complete');
  showResult(
    'Message hidden successfully',
    'Output ready',
    `${number.format(result.messageLength)} characters packed to ${number.format(result.packedBytes)} bytes. ` +
    `${number.format(result.touchedBytes)} pixel bytes were touched, ` +
    `${number.format(result.changedBytes)} actually changed, and the maximum byte change was ±${result.maxByteChange}. ` +
    `Download ghostpixel_output.bmp or extract this output to verify the round-trip.`,
  );
  log(`Encrypted frame embedded: ${number.format(result.frameBytes)} bytes / ${number.format(result.frameBits)} bits.`);
  log(`Visual safety: header and file size unchanged; maximum pixel-byte change ±${result.maxByteChange}.`);
}

async function runExtract() {
  const result = await extractBMP(
    state.bytes,
    elements.passphraseInput.value,
    { onProgress: progressCallback },
  );

  state.recoveredMessage = result.message;
  elements.copyResult.hidden = false;
  updateHexMonitor(result, 'Extracted from');
  setProgress(100, 'Extraction complete');
  showResult(
    'Recovered message',
    'Signature + checksum verified',
    result.message,
  );
  log(`GHPX signature verified. Recovered ${number.format(result.messageLength)} characters.`);
  log('Length field, capacity, checksum and printable-ASCII validation all passed.');
}

function runInspect() {
  if (!state.info) throw new Error('Load a BMP image first.');
  setProgress(100, 'Header inspection complete');
  showResult(
    'BMP header is valid',
    'Inspector',
    `${state.fileName} is a ${state.info.width} × ${state.info.height}, 24-bit, ` +
    `uncompressed BMP. Pixel data starts at byte ${number.format(state.info.pixelOffset)} ` +
    `and usable GhostPixel capacity is ${number.format(state.info.usableChars)} characters.`,
  );
  log('Header inspector completed without modifying the image.');
}

async function runOperation() {
  if (state.busy) return;
  clearError();
  hideResult();

  if (!state.bytes || !state.info) {
    showError(new Error('Load a BMP image first.'));
    return;
  }

  setBusy(true);
  setProgress(0, 'Starting operation');
  try {
    if (state.mode === 'embed') await runEmbed();
    else if (state.mode === 'extract') await runExtract();
    else runInspect();
  } catch (error) {
    showError(error);
  } finally {
    setBusy(false);
  }
}

function updateCalculator() {
  const width = Number(elements.calcWidth.value);
  const height = Number(elements.calcHeight.value);
  const messageLength = Number(elements.calcMessage.value);

  if (!Number.isInteger(width) || width <= 0 || width % 4 !== 0) {
    elements.capacityOutput.textContent = 'Width must be a positive multiple of 4.';
    return;
  }
  if (!Number.isInteger(height) || height <= 0) {
    elements.capacityOutput.textContent = 'Height must be a positive whole number.';
    return;
  }
  if (!Number.isInteger(messageLength) || messageLength < 1 || messageLength > MAX_MESSAGE) {
    elements.capacityOutput.textContent = `Message length must be between 1 and ${number.format(MAX_MESSAGE)} characters.`;
    return;
  }

  const capacity = capacityForDimensions(width, height);
  const sizes = frameSizeForMessage(messageLength);
  const fits = sizes.frameBytes <= capacity.capacityBytes;
  elements.capacityOutput.textContent =
    `${number.format(width)} × ${number.format(height)} provides ${number.format(capacity.pixelBytes)} pixel bytes ` +
    `and ${number.format(capacity.capacityBytes)} frame bytes. Theoretical capacity is ` +
    `${number.format(capacity.capacityChars)} characters; usable capacity is ${number.format(capacity.usableChars)}. ` +
    `A ${number.format(messageLength)}-character message needs a ${number.format(sizes.frameBytes)}-byte frame, ` +
    `so it ${fits ? 'fits' : 'does not fit'}.`;
}

for (const tab of elements.modeTabs) {
  tab.addEventListener('click', () => setMode(tab.dataset.mode));
}

elements.dropZone.addEventListener('click', () => {
  if (!state.busy) elements.fileInput.click();
});
elements.dropZone.addEventListener('keydown', (event) => {
  if ((event.key === 'Enter' || event.key === ' ') && !state.busy) {
    event.preventDefault();
    elements.fileInput.click();
  }
});
elements.fileInput.addEventListener('change', () => {
  loadFile(elements.fileInput.files[0]);
  elements.fileInput.value = '';
});

for (const eventName of ['dragenter', 'dragover']) {
  elements.dropZone.addEventListener(eventName, (event) => {
    event.preventDefault();
    elements.dropZone.classList.add('is-dragging');
  });
}
for (const eventName of ['dragleave', 'drop']) {
  elements.dropZone.addEventListener(eventName, (event) => {
    event.preventDefault();
    elements.dropZone.classList.remove('is-dragging');
  });
}
elements.dropZone.addEventListener('drop', (event) => {
  loadFile(event.dataTransfer.files[0]);
});

elements.loadSample.addEventListener('click', () => {
  try {
    setMode('embed');
    elements.messageInput.value = DEMO_MESSAGE;
    elements.passphraseInput.value = DEMO_PASSPHRASE;
    loadBytes(generateSampleBMP(), 'sample_input.bmp', 'Clean sample loaded');
    log('Demo message and passphrase are filled in. Change either one before embedding if you want your own test.');
  } catch (error) {
    showError(error);
  }
});

elements.loadDemo.addEventListener('click', async () => {
  if (state.busy) return;
  setBusy(true);
  try {
    const demo = await generateDemoStego();
    setMode('extract');
    elements.passphraseInput.value = DEMO_PASSPHRASE;
    loadBytes(demo.output, 'ghostpixel_output.bmp', 'Demo stego loaded');
    log(`Demo passphrase filled in: ${DEMO_PASSPHRASE}. Press Extract and decrypt.`);
  } catch (error) {
    showError(error);
  } finally {
    setBusy(false);
  }
});

elements.messageInput.addEventListener('input', updateCapacity);
elements.togglePassphrase.addEventListener('click', () => {
  const showing = elements.passphraseInput.type === 'text';
  elements.passphraseInput.type = showing ? 'password' : 'text';
  elements.togglePassphrase.textContent = showing ? 'Show' : 'Hide';
  elements.togglePassphrase.setAttribute(
    'aria-label',
    showing ? 'Show passphrase' : 'Hide passphrase',
  );
});
elements.runOperation.addEventListener('click', runOperation);

elements.copyResult.addEventListener('click', async () => {
  if (!state.recoveredMessage) return;
  try {
    await navigator.clipboard.writeText(state.recoveredMessage);
    log('Recovered message copied to the clipboard.');
    elements.copyResult.textContent = 'Copied';
    setTimeout(() => { elements.copyResult.textContent = 'Copy recovered message'; }, 1600);
  } catch {
    showError(new Error('Clipboard access was blocked by the browser. Select and copy the message manually.'));
  }
});

elements.useOutput.addEventListener('click', () => {
  if (!state.outputBytes) return;
  const output = new Uint8Array(state.outputBytes);
  setMode('extract');
  loadBytes(output, 'ghostpixel_output.bmp', 'Stego output loaded for extraction');
  log('Use the same passphrase to verify the complete round-trip.');
});

for (const input of [elements.calcWidth, elements.calcHeight, elements.calcMessage]) {
  input.addEventListener('input', updateCalculator);
}

updateCalculator();
setMode('embed');
elements.passphraseInput.value = DEMO_PASSPHRASE;
try {
  loadBytes(generateSampleBMP(), 'sample_input.bmp', 'Clean sample ready');
  log('Press Encrypt and hide message, or load the demo stego image for extraction.');
} catch (error) {
  showError(error);
}
