/**
 * `YYYY-MM-DD` theo giờ MÁY. Mọi khoá ngày của các sổ, và mọi "hôm nay" ở server lẫn ở
 * trình duyệt, đi qua đây: cắt mười ký tự đầu của chuỗi ISO là ngày UTC, và ở UTC+7 thì
 * lượt gọi trước 07:00 rơi sang hôm trước.
 */
export function dayKey(d) {
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

/** Khoá ngày cách `iso` `n` ngày (âm là lùi). */
export function shiftDay(iso, n) {
  const d = new Date(`${iso}T00:00:00`);
  d.setDate(d.getDate() + n);
  return dayKey(d);
}
