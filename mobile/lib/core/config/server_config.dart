import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/secure_store.dart';
import 'env.dart';

/// Dirección de la API que usa la app. Parte del valor compilado ([Env.apiBaseUrl]) y se puede cambiar
/// desde la app (pantalla "Servidor") sin recompilar: útil en pruebas cuando cambia la IP del PC.
class ServerConfig {
  ServerConfig(this._kv);

  static const _key = 'api_base_url_v1';
  final KeyValueStore _kv;

  Future<String?> loadSaved() => _kv.read(_key);

  Future<void> save(String url) => _kv.write(_key, url);

  Future<void> reset() => _kv.delete(_key);
}

/// Normaliza lo que escribe la persona: agrega http:// y /api/py si faltan, quita la barra final.
/// Ejemplos: "192.168.1.4" → "http://192.168.1.4:8000/api/py"; "https://api.x.co/api/py/" → sin barra.
String normalizeApiUrl(String input) {
  var s = input.trim();
  if (s.isEmpty) return s;
  if (!s.startsWith('http://') && !s.startsWith('https://')) s = 'http://$s';
  final uri = Uri.tryParse(s);
  if (uri == null || uri.host.isEmpty) return s;
  final port = uri.hasPort ? uri.port : (uri.scheme == 'http' ? 8000 : null);
  var path = uri.path.replaceAll(RegExp(r'/+$'), '');
  if (path.isEmpty) path = '/api/py';
  return Uri(scheme: uri.scheme, host: uri.host, port: port, path: path).toString();
}

bool isValidApiUrl(String url) {
  final uri = Uri.tryParse(url);
  return uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
}

final serverConfigProvider = Provider<ServerConfig>((ref) => ServerConfig(ref.watch(keyValueStoreProvider)));

/// URL efectiva de la API. `main` la inicializa con la guardada (si existe).
class ApiBaseUrl extends Notifier<String> {
  @override
  String build() => Env.apiBaseUrl;

  Future<void> change(String url) async {
    await ref.read(serverConfigProvider).save(url);
    state = url;
  }

  Future<void> reset() async {
    await ref.read(serverConfigProvider).reset();
    state = Env.apiBaseUrl;
  }

  /// Solo para `main`: valor inicial leído del almacenamiento.
  void restore(String url) => state = url;
}

final apiBaseUrlProvider = NotifierProvider<ApiBaseUrl, String>(ApiBaseUrl.new);
