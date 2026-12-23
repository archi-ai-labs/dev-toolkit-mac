/**
 * Ai được gọi vào cổng này: chỉ chương trình trên máy và trang do chính cổng này phục vụ.
 *
 * Nghe trên loopback chưa đủ: trình duyệt cũng chạy trên máy này, nên một trang web ở nơi khác vẫn
 * gửi được yêu cầu tới đây. Hai dấu hiệu, cả hai do trình duyệt đặt và trang web không sửa được:
 *
 * - `Host` phải là tên của máy này kèm đúng cổng. Tên miền khác trỏ về máy này thì từ chối.
 * - `Origin`, khi có, phải là chính cổng này. App, curl và MCP client không gửi `Origin`: cho qua.
 *
 * `server/src/guard.rs` giữ cùng luật cho bản Rust đứng trước. Sửa một bên thì sửa bên kia.
 */
const NAMES = ['localhost', '127.0.0.1', '[::1]'];

export function allowed(req, port) {
  // Trình duyệt bỏ số cổng khi nó là 80.
  const hosts = NAMES.flatMap((n) => (port === 80 ? [`${n}:80`, n] : [`${n}:${port}`]));
  const { host = [], origin = [] } = req.headersDistinct;
  return host.length === 1
    && hosts.includes(host[0].toLowerCase())
    && origin.every((o) => hosts.some((h) => o === `http://${h}`));
}
