(() => {
  'use strict';

  const bridge = window.webkit.messageHandlers.terminalBridge;
  const encoder = new TextEncoder();
  let sessionID = null;
  let terminal = null;
  let truncationSent = false;

  function post(message) {
    bridge.postMessage(Object.assign({ sessionID }, message));
  }

  function encodeBase64(bytes) {
    let binary = '';
    for (let offset = 0; offset < bytes.length; offset += 0x8000) {
      binary += String.fromCharCode(...bytes.subarray(offset, offset + 0x8000));
    }
    return btoa(binary);
  }

  function decodeBase64(value) {
    const binary = atob(value);
    const bytes = new Uint8Array(binary.length);
    for (let index = 0; index < binary.length; index += 1) {
      bytes[index] = binary.charCodeAt(index);
    }
    return bytes;
  }

  function installPasteCapture() {
    document.addEventListener('paste', event => {
      event.preventDefault();
      event.stopImmediatePropagation();
      const text = event.clipboardData ? event.clipboardData.getData('text/plain') : '';
      post({ type: 'paste', base64: encodeBase64(encoder.encode(text)) });
    }, true);
  }

  window.CapsuleTerminal = {
    start(configuration) {
      if (terminal || !configuration || typeof configuration.sessionID !== 'string') {
        throw new Error('invalid-start');
      }
      sessionID = configuration.sessionID;
      terminal = new Terminal({
        cols: configuration.columns,
        rows: configuration.rows,
        scrollback: 5000,
        allowProposedApi: true,
        logLevel: 'off',
        logger: null,
        linkHandler: { activate() {}, hover() {}, leave() {} },
        windowOptions: {},
        rightClickSelectsWord: false,
        macOptionClickForcesSelection: true,
        theme: {
          background: '#111318',
          foreground: '#E6E9EF',
          cursor: '#8AB4F8',
          selectionBackground: '#34527A'
        }
      });
      terminal.parser.registerOscHandler(52, () => true);
      terminal.parser.registerOscHandler(777, () => true);
      terminal.parser.registerOscHandler(1337, () => true);
      terminal.onData(data => {
        post({ type: 'input', base64: encodeBase64(encoder.encode(data)) });
      });
      terminal.onBinary(data => {
        const bytes = Uint8Array.from(data, character => character.charCodeAt(0));
        post({ type: 'input', base64: encodeBase64(bytes) });
      });
      terminal.onResize(size => {
        post({ type: 'resize', columns: size.cols, rows: size.rows });
      });
      terminal.open(document.getElementById('terminal'));
      installPasteCapture();
      post({ type: 'ready' });
    },

    write(token, base64) {
      if (!terminal || typeof token !== 'string' || !/^[0-9]+$/.test(token)) {
        throw new Error('invalid-write');
      }
      terminal.write(decodeBase64(base64), () => {
        const buffer = terminal.buffer.normal;
        if (!truncationSent && buffer.baseY >= 5000) {
          truncationSent = true;
          post({ type: 'truncated' });
        }
        post({ type: 'ack', token });
      });
    },

    resize(columns, rows) {
      if (!terminal) { throw new Error('not-ready'); }
      terminal.resize(columns, rows);
    },

    metrics() {
      if (!terminal) { throw new Error('not-ready'); }
      const buffer = terminal.buffer.active;
      return {
        columns: terminal.cols,
        rows: terminal.rows,
        baseY: buffer.baseY,
        length: buffer.length,
        cursorX: buffer.cursorX,
        cursorY: buffer.cursorY
      };
    },

    focus() {
      if (!terminal) { throw new Error('not-ready'); }
      terminal.focus();
    },

    dispose() {
      if (terminal) { terminal.dispose(); }
      terminal = null;
      sessionID = null;
    }
  };
})();
