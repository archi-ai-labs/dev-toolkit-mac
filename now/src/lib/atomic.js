import fsSync from 'node:fs';
import fs from 'node:fs/promises';
import path from 'node:path';

/**
 * Tên file tạm, RIÊNG cho từng lượt ghi.
 *
 * `process.pid` tách hai tiến trình cùng mở một sổ. Bộ đếm tách hai lượt ghi chồng nhau
 * trong cùng một tiến trình: chung một tên thì lượt sau `rename` vào cái file mà lượt trước
 * vừa dời đi, và nó ném `ENOENT`.
 */
let seq = 0;
export const tmpPath = (file) => `${file}.${process.pid}.${(seq += 1)}`;

/**
 * Ghi tạm rồi đổi tên: đọc trúng lúc đang ghi, hoặc app bị tắt giữa chừng, thì vẫn còn bản
 * cũ nguyên vẹn thay vì một file cụt. Thư mục chưa có thì tạo.
 *
 * Hỏng thì dọn file tạm (tên nó là duy nhất nên không lượt nào sau đè lên) rồi ném lại; chỗ
 * gọi tự chọn nuốt lỗi hay báo. Hàm không giữ thứ tự giữa các lượt ghi chồng nhau.
 */
export async function writeAtomic(file, text) {
  const tmp = tmpPath(file);
  try {
    await fs.mkdir(path.dirname(file), { recursive: true });
    await fs.writeFile(tmp, text);
    await fs.rename(tmp, file);
  } catch (err) {
    await fs.rm(tmp, { force: true }).catch(() => {});
    throw err;
  }
}

/** Bản đồng bộ của `writeAtomic`, cho file cấu hình sửa ngay trong một request. */
export function writeAtomicSync(file, text) {
  const tmp = tmpPath(file);
  try {
    fsSync.mkdirSync(path.dirname(file), { recursive: true });
    fsSync.writeFileSync(tmp, text);
    fsSync.renameSync(tmp, file);
  } catch (err) {
    fsSync.rmSync(tmp, { force: true });
    throw err;
  }
}
