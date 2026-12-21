# 2026-12-11 — MCP trên cùng cổng AI (4400)

## Đã chốt

MCP nằm trong process NOW, đường `http://127.0.0.1:4400/mcp` (streamable HTTP, SDK). Không mở process thứ hai, không mở cổng thứ hai.

Năm tool: `config_read`, `config_keys`, `config_rename`, `config_set_type`, `config_set`. Đọc full config đã lưu. Sửa được tên và loại. Không đọc và không ghi chuỗi khóa. Id `openrouter`, `groq`, `claude`, `local` không đổi.

Cổng duy nhất nằm trong `~/.now-dashboard/settings.json` (`gateway.port`, mặc định 4400). URL MCP suy từ số đó. `bin/gateway-port` đọc file mỗi lần service khởi động.

## Vì sao

Hai cổng (4400 + 4401) thừa khi MCP chỉ là một đường trên cùng server. Gắn vào process NOW bằng SDK, không tự viết JSON-RPC.

## Giả định

- Cursor nối `http://127.0.0.1:4400/mcp`. App không tự sửa `mcp.json`.
- Đổi `gateway.port` chỉ có hiệu lực sau khi kick LaunchAgent NOW.

## Chưa làm

- Không đưa quota, chu kỳ stats, cờ widget, hay Két vào file settings.
- Không bind ra ngoài localhost.
