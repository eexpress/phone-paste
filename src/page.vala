namespace PhonePaste {
    public const string PAGE = """<!doctype html>
<html lang="__HTML_LANG__">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>__TITLE__</title>
<style>
  :root { color-scheme: light dark; }
  * { box-sizing: border-box; }
  body {
    margin: 0; padding: 24px 18px;
    font-family: -apple-system, "Noto Sans CJK SC", system-ui, sans-serif;
    max-width: 560px; margin-inline: auto;
  }
  h1 { font-size: 18px; margin: 0 0 16px; }
  .lang-bar { display: flex; justify-content: flex-end; margin-bottom: 12px; }
  .lang-bar select { font-size: 13px; padding: 4px 8px; border-radius: 8px; border: 1px solid #8886; background: transparent; color: inherit; }
  textarea {
    width: 100%; height: auto; min-height: auto; padding: 12px; line-height: 1.5;
    font-size: 16px; border: 1px solid #8886; border-radius: 12px;
    background: transparent; color: inherit; resize: vertical;
  }
  .row { display: flex; gap: 12px; margin-top: 14px; align-items: center; flex-wrap: wrap; }
  label { font-size: 14px; display: flex; gap: 8px; align-items: center; }
  button {
    flex: 1; padding: 14px; font-size: 17px; border: 0; border-radius: 12px;
    background: #3563e9; color: #fff; font-weight: 600;
  }
  button:active { opacity: .85; }
  button:disabled { opacity: .5; cursor: not-allowed; }
  .watch-divider { margin-top: 16px; border-top: 1px solid #8886; }
  .watch-note { margin: 10px 0; text-align: center; font-size: 13px; color: #888a; }
  progress { width: 100%; margin-top: 12px; }
  .status { margin-top: 14px; font-size: 14px; min-height: 20px; color: #4a9; }
  .status.err { color: #e5484d; }
  .status.warn { color: #d98324; }
</style>
</head>
<body>
  <div class="lang-bar"><select id="lang-select" aria-label="Language">
    <option value="zh_CN">简体中文</option>
    <option value="en">English</option>
    <option value="fr">Français</option>
    <option value="de">Deutsch</option>
    <option value="ja">日本語</option>
    <option value="ko">한국어</option>
  </select></div>
  <textarea id="text" rows="6" placeholder="__PLACEHOLDER__" autofocus></textarea>
  <div class="row">
    <label><input type="checkbox" id="enter"> __ENTER_AFTER__</label>
    <label><input type="checkbox" id="clear" checked> __CLEAR_AFTER__</label>
  </div>
  <div class="row">
    <button id="send">__PASTE_BTN__</button>
  </div>
  <div class="row">
    <button id="upload">__UPLOAD_BTN__</button>
  </div>
  <div class="watch-divider"></div>
  <div class="watch-note">__WATCH_NOTE__</div>
  <div class="row">
    <button id="download">__DOWNLOAD_BTN__</button>
  </div>
  <input type="file" id="file-input" multiple hidden>
  <progress id="progress" max="100" value="0" hidden></progress>
  <div class="status" id="status"></div>
<script>
  const TOKEN = __TOKEN__;
  const I18N = __I18N_JSON__;
  function fmt(s, ...args) { return s.replace(/\{(\d+)\}/g, (_, i) => args[Number(i) - 1]); }
  const langSelect = document.getElementById('lang-select');
  langSelect.value = __CURRENT_LANG_JSON__;
  langSelect.addEventListener('change', () => {
    const u = new URL(location.href);
    u.searchParams.set('lang', langSelect.value);
    location.href = u.toString();
  });
  const statusEl = document.getElementById('status');
  const textEl = document.getElementById('text');
  const enterEl = document.getElementById('enter');
  const clearEl = document.getElementById('clear');
  const sendBtn = document.getElementById('send');
  const uploadBtn = document.getElementById('upload');
  const downloadBtn = document.getElementById('download');
  const fileInput = document.getElementById('file-input');
  const progress = document.getElementById('progress');

  function setStatus(msg, cls) {
    statusEl.textContent = msg;
    statusEl.className = 'status' + (cls ? ' ' + cls : '');
  }

  async function send() {
    const text = textEl.value;
    if (!text) { setStatus(I18N.emptyText, 'err'); return; }
    sendBtn.disabled = true;
    setStatus(I18N.sending);
    try {
      const r = await fetch('/paste?token=' + encodeURIComponent(TOKEN), {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ text: text, enter: enterEl.checked }),
      });
      const j = await r.json();
      if (j.ok && j.warning) {
        setStatus(j.warning, 'warn');
      } else if (j.ok) {
        setStatus(I18N.pastedOk);
      } else {
        setStatus(fmt(I18N.failFmt, j.error || r.status), 'err');
      }
      if (j.ok && clearEl.checked) {
        textEl.value = '';
      }
    } catch (e) {
      setStatus(fmt(I18N.netErrFmt, e), 'err');
    } finally {
      sendBtn.disabled = false;
    }
  }

  function resetUpload() {
    uploadBtn.disabled = false;
    fileInput.disabled = false;
    uploadBtn.textContent = I18N.uploadBtn;
    fileInput.value = '';
  }

  function uploadOne(file, onProgress) {
    return new Promise((resolve) => {
      const xhr = new XMLHttpRequest();
      xhr.open('POST', '/upload?token=' + encodeURIComponent(TOKEN));
      xhr.setRequestHeader('X-Filename', encodeURIComponent(file.name));

      xhr.upload.onprogress = (event) => {
        if (event.lengthComputable) onProgress(event.loaded);
      };

      xhr.onload = () => {
        let j = {};
        try { j = JSON.parse(xhr.responseText); } catch (e) {}
        if (xhr.status >= 200 && xhr.status < 300 && j.ok) {
          resolve({ ok: true, filename: j.filename });
        } else {
          resolve({ ok: false, error: j.error || String(xhr.status) });
        }
      };

      xhr.onerror = () => resolve({ ok: false, error: I18N.netErrPlain });
      xhr.send(file);
    });
  }

  async function uploadFiles(files) {
    uploadBtn.disabled = true;
    fileInput.disabled = true;
    progress.hidden = false;
    progress.value = 0;

    const totalBytes = files.reduce((sum, file) => sum + file.size, 0);
    let completedBytes = 0;
    const saved = [];
    const failed = [];

    for (let i = 0; i < files.length; i++) {
      const file = files[i];
      setStatus(fmt(I18N.uploadingItem, i + 1, files.length, file.name));
      const result = await uploadOne(file, (loaded) => {
        const percent = totalBytes > 0
          ? Math.round((completedBytes + loaded) / totalBytes * 100)
          : Math.round((i + 1) / files.length * 100);
        progress.value = percent;
        uploadBtn.textContent = fmt(I18N.uploadProgress, i + 1, files.length, percent);
      });
      completedBytes += file.size;
      progress.value = totalBytes > 0
        ? Math.round(completedBytes / totalBytes * 100)
        : Math.round((i + 1) / files.length * 100);
      if (result.ok) {
        saved.push(result.filename);
      } else {
        failed.push(file.name + '（' + result.error + '）');
      }
    }

    progress.hidden = true;
    progress.value = 0;
    resetUpload();

    if (!failed.length) {
      const detail = saved.length <= 3 ? fmt(I18N.detailPrefix, saved.join(I18N.listSep)) : '';
      setStatus(fmt(I18N.uploadedOk, saved.length, detail));
    } else {
      setStatus(fmt(I18N.uploadPartial, saved.length, failed.length, failed.join(I18N.errSep)), 'err');
    }
  }

  uploadBtn.addEventListener('click', () => fileInput.click());
  fileInput.addEventListener('change', () => {
    const files = Array.from(fileInput.files || []);
    if (!files.length) return;
    const valid = files.filter(file => file.size > 0);
    const emptyCount = files.length - valid.length;
    if (!valid.length) {
      setStatus(I18N.allEmpty, 'err');
      fileInput.value = '';
      return;
    }
    uploadFiles(valid).then(() => {
      if (emptyCount) {
        setStatus(statusEl.textContent + fmt(I18N.skippedEmpty, emptyCount), 'warn');
      }
    });
  });

  async function fetchClipboard() {
    const oldText = downloadBtn.textContent;
    downloadBtn.disabled = true;
    downloadBtn.textContent = I18N.fetching;
    try {
      const r = await fetch('/clipboard?token=' + encodeURIComponent(TOKEN));
      const j = await r.json();
      if (!j.ok) {
        setStatus(fmt(I18N.fetchFail, j.error || r.status), 'err');
        return;
      }
      const kind = j.kind || 'empty';
      if (kind === 'text') {
        textEl.value = j.text || '';
        setStatus(I18N.pastedToInput);
        return;
      }
      if (kind === 'files') {
        const ids = (j.files || []).map(file => file.id);
        if (!ids.length) return;
        const token = encodeURIComponent(TOKEN);
        const url = ids.length === 1
          ? '/dl/' + ids[0] + '?token=' + token
          : '/dl.zip?ids=' + encodeURIComponent(ids.join(',')) + '&token=' + token;
        location.href = url;
        return;
      }
      setStatus(I18N.clipEmpty, 'warn');
    } catch (e) {
      setStatus(fmt(I18N.netErrFmt, e), 'err');
    } finally {
      downloadBtn.disabled = false;
      downloadBtn.textContent = oldText;
    }
  }

  downloadBtn.addEventListener('click', fetchClipboard);

  sendBtn.addEventListener('click', send);
  textEl.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) { e.preventDefault(); send(); }
  });
</script>
</body>
</html>
""";

    private string i18n_json (string? lang) {
        var sb = new StringBuilder ("{");
        string[,] items = {
            { "emptyText", tr_lang (lang, "先输入文本") },
            { "sending", tr_lang (lang, "发送中…") },
            { "pastedOk", tr_lang (lang, "已粘贴到电脑 ✓") },
            { "failFmt", tr_lang (lang, "失败：{1}") },
            { "netErrFmt", tr_lang (lang, "网络错误：{1}") },
            { "uploadBtn", tr_lang (lang, "上传文件到电脑") },
            { "uploadingItem", tr_lang (lang, "正在上传第 {1}/{2} 个：{3}") },
            { "uploadProgress", tr_lang (lang, "上传中 {1}/{2}（{3}%）") },
            { "netErrPlain", tr_lang (lang, "网络错误") },
            { "detailPrefix", tr_lang (lang, "：{1}") },
            { "listSep", tr_lang (lang, "、") },
            { "errSep", tr_lang (lang, "；") },
            { "uploadedOk", tr_lang (lang, "已上传 {1} 个文件到下载目录{2} ✓") },
            { "uploadPartial", tr_lang (lang, "成功 {1} 个，失败 {2} 个：{3}") },
            { "allEmpty", tr_lang (lang, "所选文件均为空文件，未上传") },
            { "skippedEmpty", tr_lang (lang, "；另有 {1} 个空文件已跳过") },
            { "fetching", tr_lang (lang, "获取中…") },
            { "fetchFail", tr_lang (lang, "获取失败：{1}") },
            { "pastedToInput", tr_lang (lang, "已粘贴到输入栏 ✓") },
            { "clipEmpty", tr_lang (lang, "对面剪贴板为空") },
        };
        for (int i = 0; i < items.length[0]; i++) {
            if (i > 0) sb.append_c (',');
            sb.append (json_quote (items[i, 0]));
            sb.append_c (':');
            sb.append (json_quote (items[i, 1]));
        }
        sb.append_c ('}');
        return sb.str;
    }

    public string render_page (string token, string? lang = null) {
        string cur = lang ?? (normalize_lang (Intl.get_language_names ()[0]) ?? "zh_CN");
        string html_lang = cur.replace ("_", "-");
        string page = PAGE
            .replace ("__HTML_LANG__", html_lang)
            .replace ("__TITLE__", html_escape (tr_lang (lang, "手机粘贴")))
            .replace ("__PLACEHOLDER__", html_escape (tr_lang (lang, "在这里输入要发送的文本……\n使用 primary 鼠标中键粘贴文本模式，避免污染 clipboard 剪贴板。AI 的 TUI 界面拦截鼠标，此时需先在电脑按下 shift 键，再点发送按钮。")))
            .replace ("__ENTER_AFTER__", html_escape (tr_lang (lang, "发送后回车")))
            .replace ("__CLEAR_AFTER__", html_escape (tr_lang (lang, "发送后清空")))
            .replace ("__PASTE_BTN__", html_escape (tr_lang (lang, "粘贴到电脑")))
            .replace ("__UPLOAD_BTN__", html_escape (tr_lang (lang, "上传文件到电脑")))
            .replace ("__WATCH_NOTE__", html_escape (tr_lang (lang, "获取对面的 clipboard 剪贴板内容，根据内容下载文件或者复制文本。")))
            .replace ("__DOWNLOAD_BTN__", html_escape (tr_lang (lang, "获取对面的剪贴板")))
            .replace ("__TOKEN__", json_quote (token))
            .replace ("__I18N_JSON__", i18n_json (lang))
            .replace ("__CURRENT_LANG_JSON__", json_quote (cur));
        return page;
    }
}
