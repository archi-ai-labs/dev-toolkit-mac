/**
 * Hai lượt gọi sổ quản gia mà popover nào cũng cần: hỏi sổ, và khai một động tác nghỉ.
 *
 * Trả sổ mới đã đóng dấu mốc NHẬN (`leftMs` là một hiệu số, chỉ có nghĩa khi biết trừ từ
 * đâu — xem `stampPet`) và đã cất vào bản nhớ. Mạng hỏng, server bản cũ không có endpoint
 * này hay sổ hỏng thì trả `null`, và chỗ gọi giữ nguyên bản đang bày: bản cũ trên màn hình
 * còn hơn không có gì.
 *
 * Màn Cửa hàng (`views/pet.js`) chỉ dùng `coinGain`: nó đọc cả lý do từ chối trong hồi đáp.
 */
import { savePet } from './petcache.js';
import { stampPet } from './petmath.js';

async function ask(init) {
  try {
    const res = await fetch('/api/pet', init);
    if (!res.ok) return null;
    const pet = stampPet((await res.json()).pet ?? null);
    if (pet) savePet(pet);
    return pet;
  } catch {
    return null;
  }
}

export const fetchPet = () => ask();

/**
 * Server trả sổ mới NGAY trong hồi đáp, kể cả khi từ chối, nên không cần lượt hỏi lại. Lý do
 * từ chối duy nhất là "đang nghỉ rồi", và bức tranh sau lượt vẽ tự nói ra điều đó.
 */
export const startBreak = (kind) =>
  ask({
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ action: 'break', kind }),
  });

/**
 * Phần xu tăng thêm so với bản đang bày. `>= 0.005` chứ không `> 0`: hai số đã cắt hai chữ
 * số lẻ ở server, nên thứ nhỏ hơn thế chỉ là rác dấu phẩy động và sẽ nảy ra một dòng "+0.00".
 */
export function coinGain(prev, next) {
  const d = next.coins - prev.coins;
  return d >= 0.005 ? d : 0;
}
