import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';

const host = process.env.WEB_HOST ?? '127.0.0.1';
const port = Number(process.env.WEB_PORT ?? '8080');
const root = new URL('./', import.meta.url);
const routes = new Map([
  ['/', ['index.html', 'text/html; charset=utf-8']],
  ['/app.js', ['app.js', 'text/javascript; charset=utf-8']],
  ['/styles.css', ['styles.css', 'text/css; charset=utf-8']]
]);

export function createWebServer() {
  return createServer(async (request, response) => {
    const pathname = new URL(request.url ?? '/', `http://${request.headers.host ?? 'localhost'}`).pathname;
    const route = routes.get(pathname);
    if (!route) {
      response.writeHead(404, { 'content-type': 'text/plain; charset=utf-8' });
      response.end('Not found');
      return;
    }
    const [file, type] = route;
    try {
      const body = await readFile(fileURLToPath(new URL(file, root)));
      response.writeHead(200, {
        'content-type': type,
        'cache-control': 'no-store',
        'content-security-policy': "default-src 'self'; connect-src 'self' ws://127.0.0.1:8787; style-src 'self'; script-src 'self'; object-src 'none'; base-uri 'none'"
      });
      response.end(body);
    } catch {
      response.writeHead(500);
      response.end('Server error');
    }
  });
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  createWebServer().listen(port, host, () => {
    process.stdout.write(`MacRemote phone scaffold: http://${host}:${port}\n`);
  });
}
