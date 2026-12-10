/* ============================================================================
 * update_local_server.mjs —— 本机试「检查更新」用的小服务（T15）
 *
 *   node 验收脚本/update_local_server.mjs            # 默认挂 version.json.example
 *   node 验收脚本/update_local_server.mjs 我的.json   # 指定文件
 *
 * 只做一件事：在 http://127.0.0.1:8777/version.json 返回那份 JSON，并带 CORS 头。
 * 为什么要它：Tauri 页面（tauri://localhost）fetch 本机端口是跨域，没有
 * `Access-Control-Allow-Origin` 会被浏览器拦掉；CSP 里已经放行这个地址。
 *
 * 用法：先把 update.js 的 VERSION_URL 临时改成 http://127.0.0.1:8777/version.json，
 * 开一次界面点「检查更新」；看完改回 https 地址。**这个文件不进安装包。**
 * ========================================================================== */
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';

const PORT = 8777;
const file = path.resolve(process.argv[2] || path.join(process.cwd(), 'version.json.example'));
if (!fs.existsSync(file)) {
  console.error('找不到 ' + file);
  process.exit(1);
}

const server = http.createServer((req, res) => {
  const u = new URL(req.url, 'http://x');
  if (req.method === 'GET' && (u.pathname === '/version.json' || u.pathname === '/')) {
    const buf = fs.readFileSync(file);
    res.writeHead(200, {
      'Content-Type': 'application/json; charset=utf-8',
      'Content-Length': buf.length,
      'Access-Control-Allow-Origin': '*',
      'Cache-Control': 'no-store',
    });
    return res.end(buf);
  }
  res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
  res.end('只有 /version.json');
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`检查更新 · 本机试跑：http://127.0.0.1:${PORT}/version.json`);
  console.log(`源文件：${file}`);
  console.log('把 update.js 的 VERSION_URL 临时指到这里，点一次「检查更新」即可。Ctrl+C 退出。');
});
