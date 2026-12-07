import { createServer } from 'node:http';
import { readdir, readFile } from 'node:fs/promises';

const folder = new URL('./', import.meta.url);
const escape = text => text.replace(/[&<>"']/g, char => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]));

const server = createServer(async (req, res) => {
  try {
    const files = (await readdir(folder, { withFileTypes: true }))
      .filter(file => file.isFile() && file.name.toLowerCase().endsWith('.lua'))
      .map(file => file.name).sort((a, b) => a.localeCompare(b, 'pt-BR'));
    if (req.url === '/') {
      const list = files.map(name => '<li><span>' + escape(name) + '</span><a download href="/scripts/' +
        encodeURIComponent(name) + '" aria-label="Baixar ' + escape(name) + '">Baixar</a></li>').join('');
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end(`<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
      <title>Hub de Scripts</title><style>
      :root{color-scheme:dark;font-family:Inter,system-ui,sans-serif;background:#12151d;color:#f0f2f8}
      main{width:min(680px,calc(100% - 32px));margin:clamp(28px,9vh,100px) auto}
      h1{font-size:clamp(32px,7vw,52px);letter-spacing:-.05em;margin:0}p{color:#abb5c9}
      ul{padding:0;list-style:none;border:1px solid #303749;border-radius:16px;overflow:hidden}
      li{display:flex;align-items:center;justify-content:space-between;gap:16px;padding:16px;background:#1a202d}
      li+li{border-top:1px solid #303749}li span{overflow-wrap:anywhere}
      a{color:#d8e2ff;background:#2b3858;padding:8px 12px;border-radius:8px;text-decoration:none}
      a:hover,a:focus-visible{background:#40537e}</style>
      <main><h1>Hub de Scripts</h1><p>${files.length} arquivos Lua</p><ul>${list}</ul></main></html>`);
      return;
    }
    const file = files.find(name => req.url === '/scripts/' + encodeURIComponent(name));
    if (!file) { res.writeHead(404).end(); return; }
    const data = await readFile(new URL(encodeURIComponent(file), folder));
    res.writeHead(200, { 'Content-Type': 'application/octet-stream',
      'Content-Disposition': "attachment; filename*=UTF-8''" + encodeURIComponent(file),
      'X-Content-Type-Options': 'nosniff' });
    res.end(data);
  } catch {
    res.writeHead(500).end('Erro ao ler os arquivos do hub.');
  }
});
server.listen(5190, '127.0.0.1', () => console.log('Hub de Scripts: http://127.0.0.1:5190/'));
