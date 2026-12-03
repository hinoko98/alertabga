import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'env.dart';
import 'server_config.dart';

/// Búsqueda automática de la API en la red local (solo entornos de prueba con `http://`).
///
/// Cuando la dirección guardada deja de responder (p. ej. cambió la IP del PC), prueba en orden:
/// la dirección actual, la compilada, 127.0.0.1 (cable USB + `adb reverse`), 10.0.2.2 (emulador) y
/// todas las IP de la red Wi-Fi del teléfono (/24). Reconoce la API por `GET /health` →
/// `{"service":"alertabga-api"}`. En producción (`https://`) no se busca nada.
class ServerDiscovery {
  ServerDiscovery({this.port = 8000, this.path = '/api/py', Future<bool> Function(String url)? probe})
    : _probe = probe ?? _defaultProbe;

  final int port;
  final String path;
  final Future<bool> Function(String url) _probe;
  Future<String?>? _running;

  static bool enabledFor(String url) => url.isEmpty || url.startsWith('http://');

  /// Una sola búsqueda a la vez: las llamadas simultáneas comparten el resultado.
  Future<String?> find({required String current}) {
    return _running ??= _find(current).whenComplete(() => _running = null);
  }

  Future<String?> _find(String current) async {
    final known = <String>{
      if (current.isNotEmpty) current,
      if (Env.apiBaseUrl.isNotEmpty) Env.apiBaseUrl,
      _url('127.0.0.1'),
      _url('10.0.2.2'),
    };
    for (final u in known) {
      if (await _probe(u)) return u;
    }
    final hosts = await _subnetHosts();
    // Primero las IP "vecinas" de la anterior (DHCP suele dar una parecida).
    final prev = Uri.tryParse(current)?.host;
    if (prev != null) hosts.sort((a, b) => _distance(a, prev).compareTo(_distance(b, prev)));
    return _firstOk(hosts.map(_url).where((u) => !known.contains(u)).toList());
  }

  String _url(String host) => 'http://$host:$port$path';

  Future<String?> _firstOk(List<String> urls, {int concurrency = 48}) async {
    final found = Completer<String?>();
    var next = 0;
    var active = 0;
    void pump() {
      while (!found.isCompleted && active < concurrency && next < urls.length) {
        final u = urls[next++];
        active++;
        _probe(u).then((ok) {
          active--;
          if (ok && !found.isCompleted) found.complete(u);
          if (!found.isCompleted && next >= urls.length && active == 0) found.complete(null);
          pump();
        });
      }
      if (!found.isCompleted && urls.isEmpty) found.complete(null);
    }

    pump();
    return found.future;
  }

  /// Direcciones de las redes privadas del teléfono (Wi-Fi), máscara /24.
  static Future<List<String>> _subnetHosts() async {
    final out = <String>[];
    try {
      final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
      for (final i in ifaces) {
        for (final a in i.addresses) {
          final p = a.address.split('.');
          if (p.length != 4 || !_isPrivate(p)) continue;
          final base = '${p[0]}.${p[1]}.${p[2]}';
          for (var h = 1; h < 255; h++) {
            final ip = '$base.$h';
            if (ip != a.address) out.add(ip);
          }
        }
      }
    } on SocketException {
      // sin red
    }
    return out;
  }

  static bool _isPrivate(List<String> p) {
    final a = int.tryParse(p[0]) ?? 0, b = int.tryParse(p[1]) ?? 0;
    return a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
  }

  static int _distance(String ip, String prev) {
    final x = int.tryParse(ip.split('.').last) ?? 0;
    final y = int.tryParse(prev.split('.').last) ?? 0;
    return (x - y).abs();
  }

  static Future<bool> _defaultProbe(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(milliseconds: 900);
    try {
      final req = await client.getUrl(Uri.parse('$url/health')).timeout(const Duration(milliseconds: 1500));
      final res = await req.close().timeout(const Duration(seconds: 2));
      if (res.statusCode != 200) return false;
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 2));
      return (jsonDecode(body) as Map<String, dynamic>)['service'] == 'alertabga-api';
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}

final serverDiscoveryProvider = Provider<ServerDiscovery>((ref) => ServerDiscovery());

/// Busca el servidor y, si lo encuentra en otra dirección, la guarda y la deja en uso.
/// Devuelve la URL en uso (nueva o la misma) o null si no hay servidor alcanzable.
final rediscoverProvider = Provider<Future<String?> Function()>(
  (ref) =>
      () => _rediscover(ref),
);

Future<String?> _rediscover(Ref ref) async {
  final current = ref.read(apiBaseUrlProvider);
  if (!ServerDiscovery.enabledFor(current)) return null;
  final found = await ref.read(serverDiscoveryProvider).find(current: current);
  if (found != null && found != current) await ref.read(apiBaseUrlProvider.notifier).change(found);
  return found;
}
