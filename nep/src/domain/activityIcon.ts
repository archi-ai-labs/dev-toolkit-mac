// The activity icons an entry can carry on the Ngày timeline, and the one its label names while the
// user has not picked one (SPEC §4 T1, T1a). Keys and matching only: the drawings are in
// ui/activityIcons, the names in copy/vi/icons.

import { foldVi, normalizeVi } from './text';

export const ACTIVITY_ICONS = [
  'bed', 'pillow', 'alarm', 'nap', 'lamp', 'eyeMask',
  'toothbrush', 'shower', 'faceWash', 'razor', 'comb', 'skincare', 'toilet',
  'coffee', 'tea', 'water', 'riceBowl', 'noodles', 'meal', 'banhMi', 'fruit', 'cook', 'milk',
  'run', 'walk', 'gym', 'yoga', 'bike', 'swim', 'football', 'badminton', 'pill',
  'laptop', 'book', 'notebook', 'code', 'meeting', 'call', 'mail', 'briefcase', 'study',
  'motorbike', 'car', 'bus', 'train', 'home', 'office', 'school',
  'broom', 'laundry', 'dishes', 'plant', 'trash', 'market', 'kid', 'pet',
  'phone', 'tv', 'game', 'music', 'social', 'camera', 'guitar', 'paint', 'sofa',
  'meditate', 'journal', 'breathe', 'family', 'love', 'park', 'sunshine', 'candle',
] as const;
export type ActivityIcon = (typeof ACTIVITY_ICONS)[number];
/** What an entry or a habit stores when the user picks: an icon, or 'dot' for the plain node (a habit's
 *  small square). No value: picked from the label. */
export type EntryIcon = ActivityIcon | 'dot';

const KNOWN: ReadonlySet<string> = new Set(ACTIVITY_ICONS);
export const isActivityIcon = (v: unknown): v is ActivityIcon => typeof v === 'string' && KNOWN.has(v);
export const isEntryIcon = (v: unknown): v is EntryIcon => v === 'dot' || isActivityIcon(v);

/** Lowercase, with diacritics, as the words appear in a label. A keyword is matched as whole words; the
 *  longest one found wins, so "tắm cho con" beats "tắm" and "làm việc nhà" beats "làm việc". */
export const ICON_KEYWORDS: Readonly<Record<ActivityIcon, readonly string[]>> = {
  bed: ['lên giường', 'đi ngủ', 'ngủ sớm', 'ngủ đêm', 'dọn giường', 'gấp chăn', 'trải ga giường', 'ngủ'],
  pillow: ['ôm gối', 'kê gối', 'thay vỏ gối', 'giặt vỏ gối', 'phơi chăn gối', 'chăn gối', 'nằm xuống'],
  alarm: ['báo thức', 'đặt báo thức', 'tắt báo thức', 'chuông báo thức', 'dậy sớm', 'thức dậy', 'ngủ dậy', 'hẹn giờ'],
  nap: ['ngủ trưa', 'nghỉ trưa', 'chợp mắt', 'ngả lưng', 'ngủ gật', 'ngủ bù', 'nằm nghỉ trưa'],
  lamp: ['đèn ngủ', 'bật đèn ngủ', 'tắt đèn', 'tắt điện', 'tắt đèn đi ngủ', 'bật đèn', 'giảm ánh sáng'],
  eyeMask: ['bịt mắt', 'đeo bịt mắt', 'bịt mắt ngủ', 'nghỉ mắt', 'cho mắt nghỉ', 'thư giãn mắt', 'nhắm mắt nghỉ'],
  toothbrush: ['đánh răng', 'chải răng', 'súc miệng', 'vệ sinh răng miệng', 'chỉ nha khoa', 'tăm nước'],
  shower: ['tắm', 'đi tắm', 'tắm rửa', 'tắm gội', 'gội đầu', 'tắm nước nóng', 'tắm nước lạnh', 'tắm tối'],
  faceWash: ['rửa mặt', 'sữa rửa mặt', 'tẩy trang', 'rửa tay', 'vệ sinh cá nhân', 'rửa mặt sáng'],
  razor: ['cạo râu', 'tỉa râu', 'cạo mặt', 'tỉa ria mép', 'cạo lông', 'dao cạo'],
  comb: ['chải tóc', 'chải đầu', 'sấy tóc', 'làm tóc', 'buộc tóc', 'tạo kiểu tóc', 'cắt tóc', 'chải chuốt'],
  skincare: [
    'dưỡng da', 'skincare', 'chăm sóc da', 'bôi kem', 'kem dưỡng', 'kem chống nắng', 'đắp mặt nạ', 'trang điểm',
    'bôi kem dưỡng ẩm',
  ],
  toilet: ['đi vệ sinh', 'nhà vệ sinh', 'đi toilet', 'toilet', 'đi wc', 'đi nặng', 'đi tiểu'],
  coffee: ['cà phê', 'uống cà phê', 'pha cà phê', 'cà phê sáng', 'cà phê sữa', 'đi cà phê', 'bạc xỉu', 'cafe'],
  tea: ['trà', 'uống trà', 'pha trà', 'ấm trà', 'trà đá', 'trà xanh', 'trà sữa', 'chè xanh'],
  water: ['uống nước', 'uống đủ nước', 'nước lọc', 'uống nước ấm', 'cốc nước', 'ly nước', 'bình nước', 'rót nước'],
  riceBowl: ['ăn cơm', 'cơm', 'cơm trưa', 'cơm tối', 'cơm nhà', 'cơm văn phòng', 'cơm hộp', 'cơm bụi', 'ăn cơm trưa'],
  noodles: ['phở', 'bún', 'ăn phở', 'ăn bún', 'bún chả', 'bún bò', 'hủ tiếu', 'miến', 'mì tôm', 'ăn mì'],
  meal: [
    'bữa ăn', 'ăn sáng', 'ăn trưa', 'ăn tối', 'bữa sáng', 'bữa trưa', 'bữa tối', 'ăn uống', 'đi ăn', 'ăn nhà hàng',
  ],
  banhMi: ['bánh mì', 'ăn bánh mì', 'bánh mì pate', 'bánh mì trứng', 'bánh mì ốp la', 'bánh mì kẹp'],
  fruit: [
    'hoa quả', 'trái cây', 'ăn hoa quả', 'ăn trái cây', 'ăn táo', 'ăn chuối', 'tráng miệng', 'nước ép', 'sinh tố',
    'uống nước ép',
  ],
  cook: ['nấu ăn', 'nấu', 'nấu cơm', 'nấu nướng', 'làm cơm', 'nấu bữa sáng', 'nấu bữa tối', 'nấu canh'],
  milk: ['sữa', 'uống sữa', 'sữa tươi', 'sữa đậu nành', 'sữa hạt', 'sữa chua'],
  run: [
    'chạy bộ', 'chạy bộ buổi sáng', 'chạy bộ buổi tối', 'chạy bộ quanh hồ', 'chạy máy chạy bộ', 'chạy 5km',
    'chạy marathon', 'jogging',
  ],
  walk: [
    'đi bộ', 'đi bộ buổi sáng', 'đi bộ sau ăn', 'đi bộ quanh hồ', 'đi bộ thể dục', 'đi bộ 10000 bước', 'tản bộ',
    'đi dạo', 'đi bộ đi làm', 'bước',
  ],
  gym: ['tập tạ', 'tập gym', 'đi gym', 'gym', 'nâng tạ', 'tập thể hình', 'tập sức mạnh', 'chống đẩy', 'hít đất'],
  yoga: [
    'yoga', 'tập yoga', 'giãn cơ', 'kéo giãn cơ', 'stretching', 'tập khởi động', 'khởi động cơ thể', 'pilates', 'tập thể dục buổi sáng',
    'aerobic', 'tập thể dục',
  ],
  bike: [
    'đạp xe', 'đi xe đạp', 'xe đạp', 'đạp xe thể dục', 'đạp xe đi làm', 'đạp xe quanh hồ', 'đạp xe tại chỗ',
    'cycling',
  ],
  swim: ['bơi', 'bơi lội', 'đi bơi', 'tập bơi', 'bể bơi', 'hồ bơi', 'bơi sải', 'bơi ếch', 'tắm biển'],
  football: ['đá bóng', 'đá banh', 'bóng đá', 'đá phủi', 'đá sân 5', 'đá sân 7', 'futsal', 'đá bóng với bạn'],
  badminton: ['cầu lông', 'đánh cầu', 'đánh cầu lông', 'chơi cầu lông', 'badminton', 'đá cầu'],
  pill: ['uống thuốc', 'uống vitamin', 'vitamin', 'thuốc bổ', 'thực phẩm chức năng', 'dầu cá', 'uống canxi'],
  laptop: [
    'máy tính', 'laptop', 'ngồi máy tính', 'làm việc trên máy tính', 'làm việc online', 'làm việc từ xa',
    'làm slide', 'soạn tài liệu', 'khởi động máy', 'khởi động máy tính', 'bật máy tính',
  ],
  book: ['đọc sách', 'đọc truyện', 'đọc tiểu thuyết', 'đọc ebook', 'đọc báo', 'đọc 10 trang', 'sách'],
  notebook: [
    'ghi chép', 'ghi chú', 'lên kế hoạch', 'lập kế hoạch ngày', 'viết to-do', 'viết bài', 'viết blog', 'viết lách',
  ],
  code: [
    'lập trình', 'code', 'viết code', 'học code', 'fix bug', 'debug', 'review code', 'làm side project',
    'luyện leetcode',
  ],
  meeting: [
    'họp', 'họp nhóm', 'họp team', 'họp online', 'họp giao ban', 'họp daily', 'meeting', 'gặp khách hàng',
    'thảo luận nhóm',
  ],
  call: [
    'gọi điện', 'gọi video', 'gọi zalo', 'gọi khách hàng', 'gọi lại', 'nghe máy', 'call', 'gọi điện thoại',
    'nghe điện thoại',
  ],
  mail: ['email', 'mail', 'check mail', 'đọc email', 'trả lời email', 'kiểm tra email', 'gửi mail', 'hộp thư'],
  briefcase: [
    'làm việc', 'công việc', 'đi làm', 'vào làm', 'giờ làm việc', 'ca làm', 'tăng ca', 'làm thêm', 'hết giờ làm',
    'tan làm', 'tan ca',
  ],
  study: [
    'học bài', 'ôn thi', 'tự học', 'học tiếng anh', 'học từ vựng', 'làm bài tập', 'học online', 'học thêm',
    'luyện đề',
  ],
  motorbike: [
    'xe máy', 'đi xe máy', 'chạy xe đi làm', 'lái xe máy', 'đổ xăng', 'rửa xe máy', 'xe ôm', 'chạy grab',
    'chạy xe máy',
  ],
  car: ['ô tô', 'xe hơi', 'lái ô tô', 'lái xe', 'đi ô tô', 'bắt taxi', 'đi taxi', 'rửa xe ô tô', 'lái xe đi làm'],
  bus: ['xe buýt', 'đi xe buýt', 'bắt xe buýt', 'chờ xe buýt', 'xe đưa đón', 'xe khách', 'đi xe khách'],
  train: ['metro', 'đi metro', 'đi tàu', 'tàu điện', 'đi tàu điện', 'tàu hỏa', 'đi tàu hỏa', 'đường sắt trên cao'],
  home: ['về nhà', 'ở nhà', 'đi làm về', 'tan làm về nhà', 'về đến nhà', 'về quê', 'ra khỏi nhà'],
  office: [
    'đến công ty', 'lên công ty', 'đến văn phòng', 'chấm công', 'vào ca', 'tới công ty', 'vào công ty',
    'lên văn phòng', 'tới văn phòng',
  ],
  school: ['trường học', 'đến trường', 'đi học', 'lên lớp', 'vào lớp', 'tan học', 'lên giảng đường'],
  broom: [
    'quét nhà', 'lau nhà', 'quét dọn', 'dọn dẹp', 'dọn nhà', 'dọn phòng', 'hút bụi', 'lau dọn', 'việc nhà', 'công việc nhà', 'dọn bàn làm việc',
    'làm việc nhà',
  ],
  laundry: [
    'giặt đồ', 'giặt quần áo', 'bật máy giặt', 'phơi đồ', 'phơi quần áo', 'gấp quần áo', 'là quần áo', 'ủi đồ',
  ],
  dishes: ['rửa bát', 'rửa chén', 'rửa bát đĩa', 'rửa chén bát', 'dọn mâm', 'rửa bát sau bữa tối'],
  plant: ['tưới cây', 'tưới hoa', 'tưới rau', 'chăm cây', 'trồng cây', 'làm vườn', 'bón phân', 'tỉa cây'],
  trash: ['đổ rác', 'đi đổ rác', 'vứt rác', 'bỏ rác', 'gom rác', 'phân loại rác'],
  market: ['đi chợ', 'đi siêu thị', 'mua thức ăn', 'mua đồ ăn', 'mua rau', 'đi mua đồ', 'mua sắm', 'mua đồ tạp hóa'],
  kid: [
    'đưa con đi học', 'đón con', 'đưa đón con', 'chơi với con', 'cho con ăn', 'chăm con', 'kèm con học',
    'ru con ngủ', 'tắm cho con',
  ],
  pet: [
    'thú cưng', 'chăm thú cưng', 'cho chó ăn', 'cho mèo ăn', 'dắt chó đi dạo', 'dọn cát mèo', 'tắm cho chó',
    'chơi với mèo',
  ],
  phone: [
    'lướt điện thoại', 'xem điện thoại', 'dùng điện thoại', 'cất điện thoại', 'sạc điện thoại', 'lướt web',
    'đọc tin tức', 'đọc báo mạng', 'điện thoại',
  ],
  tv: [
    'xem tv', 'xem tivi', 'tivi', 'xem phim', 'xem phim bộ', 'xem netflix', 'xem youtube', 'xem thời sự',
    'xem bóng đá',
  ],
  game: [
    'chơi game', 'game', 'chơi điện tử', 'chơi game online', 'chơi liên quân', 'chơi pubg', 'chơi ps5', 'đánh cờ',
  ],
  music: ['nghe nhạc', 'nghe podcast', 'nghe radio', 'nghe sách nói', 'hát karaoke', 'karaoke', 'đeo tai nghe'],
  social: [
    'mạng xã hội', 'lướt facebook', 'lướt tiktok', 'facebook', 'tiktok', 'instagram', 'nhắn tin',
    'trả lời tin nhắn', 'đăng bài',
  ],
  camera: ['chụp ảnh', 'chụp hình', 'quay video', 'quay vlog', 'chỉnh ảnh', 'sửa ảnh', 'selfie'],
  guitar: [
    'chơi đàn', 'tập đàn', 'đánh đàn', 'học đàn', 'chơi guitar', 'tập guitar', 'guitar', 'ukulele', 'tập piano',
    'chơi nhạc cụ',
  ],
  paint: ['vẽ', 'vẽ tranh', 'tập vẽ', 'học vẽ', 'tô màu', 'vẽ màu nước', 'phác thảo', 'ký họa'],
  sofa: [
    'nghỉ ngơi', 'thư giãn', 'nằm nghỉ', 'ngồi nghỉ', 'nghỉ giải lao', 'nghỉ tay', 'xả hơi', 'nằm sofa', 'chill',
  ],
  meditate: ['thiền', 'ngồi thiền', 'thiền định', 'thiền buổi sáng', 'tĩnh tâm', 'chánh niệm', 'quán niệm'],
  journal: [
    'viết nhật ký', 'ghi nhật ký', 'nhật ký', 'nhật ký biết ơn', 'viết điều biết ơn', 'nhìn lại ngày',
    'tổng kết ngày', 'vào sổ', 'viết vào sổ', 'sổ tay',
  ],
  breathe: ['hít thở', 'hít thở sâu', 'thở sâu', 'tập thở', 'bài tập thở', 'thở bụng', 'thở 4-7-8'],
  family: [
    'thời gian cho gia đình', 'chơi với gia đình', 'đi chơi cùng gia đình', 'sum họp gia đình', 'thăm bố mẹ',
    'thăm ông bà', 'quây quần',
  ],
  love: [
    'yêu thương', 'hẹn hò', 'đi hẹn hò', 'người yêu', 'ôm người thân', 'nói lời yêu thương',
    'dành thời gian cho vợ', 'dành thời gian cho chồng', 'làm việc tốt',
  ],
  park: [
    'ra ngoài trời', 'công viên', 'ra công viên', 'hóng gió', 'dã ngoại', 'cắm trại', 'đi picnic', 'leo núi',
    'về với thiên nhiên',
  ],
  sunshine: ['phơi nắng', 'tắm nắng', 'tắm nắng sáng', 'đón nắng sớm', 'nắng sớm', 'ra nắng', 'phơi nắng buổi sáng'],
  candle: [
    'thắp nến', 'thắp hương', 'thắp nhang', 'cầu nguyện', 'đi chùa', 'đi lễ nhà thờ', 'tụng kinh', 'đọc kinh',
    'niệm phật', 'cúng',
  ],
};

/** Letters and digits kept, every other run one space, padded so a keyword matches whole words only:
 *  "Ngồi vào bàn, mở laptop" -> " ngồi vào bàn mở laptop ". */
const words = (s: string) => ` ${s.replace(/[^\p{L}\p{N}]+/gu, ' ').trim()} `;

interface Rule {
  icon: ActivityIcon;
  exact: string;
  /** Undefined for a one-word keyword with diacritics: folded, it is a common word of its own ("cúng" is
   *  "cung", as in "cùng"; "vẽ" is "ve", as in "về"), so a label typed without diacritics matches it only
   *  inside a longer keyword ("di tam" is "đi tắm"). Text.ts takes that risk for soft warnings; here it
   *  would draw a wrong picture. */
  folded: string | undefined;
}

const RULES: readonly Rule[] = ACTIVITY_ICONS.flatMap((icon) =>
  ICON_KEYWORDS[icon].map((k) => {
    const exact = words(normalizeVi(k));
    const folded = words(foldVi(k));
    return { icon, exact, folded: folded === exact || k.includes(' ') ? folded : undefined };
  }),
);

/** The icon a label names: the longest keyword found wins, then the one nearer the start. The accent rule
 *  of text.ts applies: a label typed with diacritics must match a keyword's own ("kiểm tra" is not "trà"),
 *  a label typed without any matches the folded keywords ("danh rang"), one-word ones only when they carry
 *  no diacritics ("code"). `also` is read when the label names nothing: a habit's full behavior behind
 *  its two-minute text. Undefined when nothing matches. */
export function autoIcon(label: string, also?: string): ActivityIcon | undefined {
  return iconIn(label) ?? (also === undefined ? undefined : iconIn(also));
}

function iconIn(label: string): ActivityIcon | undefined {
  const norm = normalizeVi(label);
  const fold = foldVi(norm);
  const accented = norm !== fold;
  const text = words(accented ? norm : fold);
  let best: { icon: ActivityIcon; len: number; at: number } | undefined;
  for (const rule of RULES) {
    const k = accented ? rule.exact : rule.folded;
    const at = k === undefined ? -1 : text.indexOf(k);
    if (k === undefined || at < 0) continue;
    if (!best || k.length > best.len || (k.length === best.len && at < best.at)) best = { icon: rule.icon, len: k.length, at };
  }
  return best?.icon;
}

/** What the timeline draws for an entry or a habit: the icon the user picked, else the one its label
 *  names, else the one `also` names (a habit's full behavior, when its two-minute text names nothing),
 *  else the plain node. Bookends draw the sun and the moon instead, whatever this says. */
export function shownIcon(item: { label: string; icon?: EntryIcon }, also?: string): EntryIcon {
  return item.icon ?? autoIcon(item.label, also) ?? 'dot';
}
