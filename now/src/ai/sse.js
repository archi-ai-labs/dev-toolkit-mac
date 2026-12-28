/** Tách một buffer SSE thành các event đã đủ (kết thúc bằng dòng trống). Phần dư giữ lại. */

export function pullSse(buffer) {
  const text = buffer.replace(/\r\n/g, '\n');
  const parts = text.split('\n\n');
  const rest = parts.pop() ?? '';
  const events = [];
  for (const block of parts) {
    let event = 'message';
    const data = [];
    for (const line of block.split('\n')) {
      if (!line || line.startsWith(':')) continue;
      if (line.startsWith('event:')) event = line.slice(6).trim();
      else if (line.startsWith('data:')) data.push(line.slice(5).replace(/^ /, ''));
    }
    if (data.length) events.push({ event, data: data.join('\n') });
  }
  return { events, rest };
}

/**
 * Đổi giá trị của trường `model` ngoài cùng, giữ nguyên mọi ký tự khác: đọc rồi ghi lại cả body sẽ đổi
 * thứ tự trường và số lớn. `text` là một object JSON đã đọc được.
 */
export function renameModel(text, name) {
  const spots = [];
  let depth = 0;
  let key = null; // trường ngoài cùng đang chờ giá trị
  let naming = false; // chuỗi kế tiếp ở ngoài cùng là tên trường
  for (let i = 0; i < text.length; i += 1) {
    const c = text[i];
    if (c === '"') {
      const from = i;
      for (i += 1; text[i] !== '"'; i += 1) if (text[i] === '\\') i += 1;
      if (depth !== 1) continue;
      if (naming) key = JSON.parse(text.slice(from, i + 1));
      else if (key === 'model') spots.push([from, i + 1]);
      naming = false;
    } else if (c === '{' || c === '[') {
      depth += 1;
      naming = depth === 1;
    } else if (c === '}' || c === ']') depth -= 1;
    else if (c === ',' && depth === 1) naming = true;
  }
  let out = text;
  for (const [from, to] of spots.reverse()) out = out.slice(0, from) + JSON.stringify(name) + out.slice(to);
  return out;
}
