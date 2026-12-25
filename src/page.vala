namespace PhonePaste {
    public const string PAGE = """<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>手机粘贴</title>
<style>
  :root { color-scheme: light dark; }
  * { box-sizing: border-box; }
  body {
    margin: 0; padding: 24px 18px;
    font-family: -apple-system, "Noto Sans CJK SC", system-ui, sans-serif;
    max-width: 560px; margin-inline: auto;
  }
  h1 { font-size: 18px; margin: 0 0 16px; }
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
  <textarea id="text" rows="6" placeholder="在这里输入要发送的文本……&#10;使用 primary 鼠标中键粘贴文本模式，避免污染 clipboard 剪贴板。AI 的 TUI 界面拦截鼠标，此时需先在电脑按下 shift 键，再点发送按钮。" autofocus></textarea>
  <div class="row">
    <label><input type="checkbox" id="enter"> 发送后回车</label>
    <label><input type="checkbox" id="clear" checked> 发送后清空</label>
  </div>
  <div class="row">
    <button id="send">粘贴到电脑</button>
  </div>
  <div class="row">
    <button id="upload">上传文件到电脑</button>
  </div>
  <div class="watch-divider"></div>
  <div class="watch-note">获取对面的 clipboard 剪贴板内容，根据内容下载文件或者复制文本。</div>
  <div class="row">
    <button id="download">获取对面的剪贴板</button>
  </div>
  <input type="file" id="file-input" multiple hidden>
  <progress id="progress" max="100" value="0" hidden></progress>
  <div class="status" id="status"></div>
<script>
  const TOKEN = __TOKEN__;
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
    if (!text) { setStatus('先输入文本', 'err'); return; }
    sendBtn.disabled = true;
    setStatus('发送中…');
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
        setStatus('已粘贴到电脑 ✓');
      } else {
        setStatus('失败：' + (j.error || r.status), 'err');
      }
      if (j.ok && clearEl.checked) {
        textEl.value = '';
      }
    } catch (e) {
      setStatus('网络错误：' + e, 'err');
    } finally {
      sendBtn.disabled = false;
    }
  }

  function resetUpload() {
    uploadBtn.disabled = false;
    fileInput.disabled = false;
    uploadBtn.textContent = '上传文件到电脑';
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

      xhr.onerror = () => resolve({ ok: false, error: '网络错误' });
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
      setStatus('正在上传第 ' + (i + 1) + '/' + files.length + ' 个：' + file.name);
      const result = await uploadOne(file, (loaded) => {
        const percent = totalBytes > 0
          ? Math.round((completedBytes + loaded) / totalBytes * 100)
          : Math.round((i + 1) / files.length * 100);
        progress.value = percent;
        uploadBtn.textContent = '上传中 ' + (i + 1) + '/' + files.length + '（' + percent + '%）';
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
      const detail = saved.length <= 3 ? '：' + saved.join('、') : '';
      setStatus('已上传 ' + saved.length + ' 个文件到下载目录' + detail + ' ✓');
    } else {
      setStatus('成功 ' + saved.length + ' 个，失败 ' + failed.length + ' 个：' + failed.join('；'), 'err');
    }
  }

  uploadBtn.addEventListener('click', () => fileInput.click());
  fileInput.addEventListener('change', () => {
    const files = Array.from(fileInput.files || []);
    if (!files.length) return;
    const valid = files.filter(file => file.size > 0);
    const emptyCount = files.length - valid.length;
    if (!valid.length) {
      setStatus('所选文件均为空文件，未上传', 'err');
      fileInput.value = '';
      return;
    }
    uploadFiles(valid).then(() => {
      if (emptyCount) {
        setStatus(statusEl.textContent + '；另有 ' + emptyCount + ' 个空文件已跳过', 'warn');
      }
    });
  });

  async function fetchClipboard() {
    const oldText = downloadBtn.textContent;
    downloadBtn.disabled = true;
    downloadBtn.textContent = '获取中…';
    try {
      const r = await fetch('/clipboard?token=' + encodeURIComponent(TOKEN));
      const j = await r.json();
      if (!j.ok) {
        setStatus('获取失败：' + (j.error || r.status), 'err');
        return;
      }
      const kind = j.kind || 'empty';
      if (kind === 'text') {
        textEl.value = j.text || '';
        setStatus('已粘贴到输入栏 ✓');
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
      setStatus('对面剪贴板为空', 'warn');
    } catch (e) {
      setStatus('网络错误：' + e, 'err');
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

    public string render_page (string token) {
        return PAGE.replace ("__TOKEN__", json_quote (token));
    }
}
