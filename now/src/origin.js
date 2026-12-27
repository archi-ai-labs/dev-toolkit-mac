/**
 * Ai được gọi vào cổng này: chỉ chương trình trên máy và trang do chính cổng này phục vụ.
 *
 * Nghe trên loopback chưa đủ: trình duyệt cũng chạy trên máy này, nên một trang web ở nơi khác vẫn
 * gửi được yêu cầu tới đây. Hai dấu hiệu, cả hai do trình duyệt đặt và trang web không sửa được:
 *
 * - `Host` phải là tên của máy này kèm đúng cổng. Tên miền khác trỏ về máy này thì từ chối.
 * - `Origin`, khi có, phải là chính cổng này. App, curl và MCP client không gửi `Origin`: cho qua.
 *
 * Yêu cầu đi qua proxy hay tunnel cũng bị từ chối: `cloudflared` được bảo đổi `Host` thành localhost
 * (devtools/macos/Tools/Tunnel.swift), nên chỉ còn các header nó tự thêm để nhận ra.
 *
 * `server/src/guard.rs` giữ cùng luật cho bản Rust đứng trước. Sửa một bên thì sửa bên kia.
 */
const NAMES = ['localhost', '127.0.0.1', '[::1]'];

/** Header chỉ proxy hay tunnel mới thêm. Chương trình gọi thẳng trên máy không gửi cái nào. */
export function cameThroughProxy(headers) {
  return Object.keys(headers).some((name) => /^(cf-|x-forwarded-|cdn-loop$|forwarded$|via$|x-real-ip$)/i.test(name));
}

export function allowed(req, port) {
  // Trình duyệt bỏ số cổng khi nó là 80.
  const hosts = NAMES.flatMap((n) => (port === 80 ? [`${n}:80`, n] : [`${n}:${port}`]));
  const { host = [], origin = [] } = req.headersDistinct;
  return !cameThroughProxy(req.headers)
    && host.length === 1
    && hosts.includes(host[0].toLowerCase())
    && origin.every((o) => hosts.some((h) => o === `http://${h}`));
}
