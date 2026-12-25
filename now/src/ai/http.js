export function sendJson(res, code, body) {
  const text = JSON.stringify(body);
  res.writeHead(code, {
    'content-type': 'application/json; charset=utf-8',
    'content-length': Buffer.byteLength(text),
    'cache-control': 'no-store',
  });
  res.end(text);
}

export function readBody(req, limit = 1_000_000) {
  return new Promise((resolve, reject) => {
    let chunks = [];
    let size = 0;
    let late = null;
    const refuse = () => {
      clearTimeout(late);
      reject(expose(413, `Nội dung yêu cầu quá lớn, tối đa ${Math.floor(limit / 1_000_000)} MB.`));
    };
    req.on('data', (chunk) => {
      size += chunk.length;
      if (size <= limit) chunks.push(chunk);
      else if (!late) {
        // Trả lời ngay thì caller còn đang gửi sẽ chỉ thấy đứt kết nối: đọc bỏ phần còn lại trước, lâu nhất 30 giây.
        chunks = [];
        late = setTimeout(refuse, 30_000);
      }
    });
    req.on('end', () => (size <= limit ? resolve(Buffer.concat(chunks)) : refuse()));
    req.on('error', (err) => { clearTimeout(late); reject(err); });
  });
}

export function expose(status, message, type = 'proxy_error') {
  const err = new Error(message);
  err.status = status;
  err.type = type;
  err.expose = true;
  return err;
}
