(() => {
  'use strict';

  const bridge = window.webkit.messageHandlers.terminalBridge;
  const encoder = new TextEncoder();
  let sessionID = null;
  let terminal = null;
  let truncationSent = false;
  let themeMode = null;

  const themeKeys = [
    'background', 'foreground', 'cursor', 'selectionBackground',
    'black', 'red', 'green', 'yellow', 'blue', 'magenta', 'cyan', 'white',
    'brightBlack', 'brightRed', 'brightGreen', 'brightYellow', 'brightBlue',
    'brightMagenta', 'brightCyan', 'brightWhite'
  ];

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

  function normalizeTheme(theme) {
    if (!theme || (theme.mode !== 'light' && theme.mode !== 'dark')) {
      throw new Error('invalid-theme');
    }
    const normalized = {};
    for (const key of themeKeys) {
      const value = theme[key];
      if (typeof value !== 'string' || !/^#[0-9A-Fa-f]{6}$/.test(value)) {
        throw new Error('invalid-theme');
      }
      normalized[key] = value;
    }
    themeMode = theme.mode;
    return normalized;
  }

  function applyDocumentTheme(theme) {
    document.documentElement.dataset.terminalTheme = themeMode;
    document.documentElement.style.setProperty(
      '--terminal-scrollbar',
      theme.brightBlack
    );
    document.documentElement.style.backgroundColor = theme.background;
    document.documentElement.style.color = theme.foreground;
    document.body.style.backgroundColor = theme.background;
    document.body.style.color = theme.foreground;
  }

  window.CapsuleTerminal = {
    start(configuration) {
      if (terminal || !configuration || typeof configuration.sessionID !== 'string') {
        throw new Error('invalid-start');
      }
      sessionID = configuration.sessionID;
      const normalizedTheme = normalizeTheme(configuration.theme);
      terminal = new Terminal({
        cols: configuration.columns,
        rows: configuration.rows,
        scrollback: 5000,
        fontFamily: "'SFMono-Regular', 'SF Mono', Menlo, Monaco, 'Cascadia Mono', monospace",
        fontSize: 15,
        lineHeight: 1.2,
        letterSpacing: 0.1,
        fontWeight: '400',
        fontWeightBold: '600',
        cursorStyle: 'block',
        cursorBlink: true,
        cursorInactiveStyle: 'outline',
        minimumContrastRatio: 4.5,
        allowProposedApi: true,
        logLevel: 'off',
        logger: null,
        linkHandler: { activate() {}, hover() {}, leave() {} },
        windowOptions: {},
        rightClickSelectsWord: false,
        macOptionClickForcesSelection: true,
        theme: normalizedTheme
      });
      applyDocumentTheme(normalizedTheme);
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

    applyTheme(theme) {
      if (!terminal) { throw new Error('not-ready'); }
      const normalized = normalizeTheme(theme);
      terminal.options.theme = normalized;
      applyDocumentTheme(normalized);
    },

    currentTheme() {
      if (!terminal || !themeMode) { throw new Error('not-ready'); }
      return themeMode;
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
      themeMode = null;
    }
  };
})();
