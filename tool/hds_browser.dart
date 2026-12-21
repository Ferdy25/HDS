import 'dart:async';
import 'dart:io';

const _origin = 'http://localhost:8731';
const _mime = {
  'wasm': 'application/wasm',
  'html': 'text/html; charset=utf-8',
  'js': 'application/javascript',
  'mjs': 'application/javascript',
  'json': 'application/json',
  'css': 'text/css',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'svg': 'image/svg+xml',
  'jpg': 'image/jpeg',
  'png': 'image/png',
  'ico': 'image/x-icon',
};
Future<void> _serve(HttpRequest req, HttpClient api) async {
  final res = req.response;
  try {
    final origin = req.headers.value('origin');
    final path = req.uri.pathSegments;
    res.headers.set('cache-control', 'no-store');
    res.headers.set('x-content-type-options', 'nosniff');
    res.headers.set('x-frame-options', 'DENY');
    if (req.uri.path == '/' || req.uri.path == '/index.html') {
      res.headers.set('Referrer-Policy', 'no-referrer-when-downgrade');
      res.headers.set('Cross-Origin-Opener-Policy', 'same-origin-allow-popups');
    }
    if (req.headers.value('host') != 'localhost:8731' ||
        (origin != null && origin != _origin) ||
        path.any(
          (s) => s == '.' || s == '..' || s.contains(RegExp(r'[/\\:\x00]')),
        )) {
      res.statusCode = 403;
      return;
    }
    if (req.uri.path.startsWith('/api/v1/auth/') ||
        req.uri.path.startsWith('/api/v1/sync/')) {
      if (!{'GET', 'POST', 'PATCH', 'DELETE', 'PUT'}.contains(req.method) ||
          (req.method != 'GET' && origin != _origin)) {
        res.statusCode = 403;
        return;
      }
      final url = Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: 8080,
        pathSegments: path,
        query: req.uri.hasQuery ? req.uri.query : null,
      );
      final out = await api.openUrl(req.method, url);
      out.followRedirects = false;
      for (final name in ['authorization', 'content-type', 'accept']) {
        final value = req.headers.value(name);
        if (value != null) {
          out.headers.set(name, value);
        }
      }
      if (req.contentLength >= 0) {
        out.contentLength = req.contentLength;
      }
      await out.addStream(req);
      final response = await out.close().timeout(const Duration(seconds: 16));
      res.statusCode = response.statusCode;
      res.headers.contentType = ContentType.json;
      await res.addStream(response);
      return;
    }
    if (req.method != 'GET' && req.method != 'HEAD') {
      res.statusCode = 405;
      return;
    }
    final name = req.uri.path == '/' ? 'index.html' : path.join('/');
    final file = File('build/web/$name');
    if (!await file.exists()) {
      res.statusCode = 404;
      return;
    }
    res.headers.set(
      'content-type',
      _mime[name.split('.').last] ?? 'application/octet-stream',
    );
    if (req.method == 'GET') {
      await res.addStream(file.openRead());
    }
  } catch (_) {
    try {
      res.statusCode = 502;
    } catch (_) {}
  } finally {
    try {
      await res.close();
    } catch (_) {}
  }
}

Future<void> main() async {
  final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 8731);
  final api = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..findProxy = (_) => 'DIRECT';
  stdout.writeln('HDS  $_origin   |   Ctrl+C stops the local server');
  if (Platform.isWindows) {
    try {
      await Process.start('explorer.exe', [
        _origin,
      ], mode: ProcessStartMode.detached);
    } catch (_) {}
  }
  await for (final req in http) {
    unawaited(_serve(req, api));
  }
}
