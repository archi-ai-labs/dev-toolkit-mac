import fs from 'node:fs/promises';

/** Ảnh chụp lượt gọi gần nhất `{ at, body, … }`. Chưa có, hỏng hay thiếu trường thì `null`. */
export async function readSnapshot(file) {
  try {
    const snap = JSON.parse(await fs.readFile(file, 'utf8'));
    return typeof snap?.at === 'number' && snap.body ? snap : null;
  } catch {
    return null;
  }
}
