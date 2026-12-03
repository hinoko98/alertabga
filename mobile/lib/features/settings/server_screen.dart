import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/env.dart';
import '../../core/config/server_config.dart';
import '../../core/config/server_discovery.dart';

/// Permite cambiar la dirección de la API sin recompilar (pruebas con teléfono físico).
class ServerScreen extends ConsumerStatefulWidget {
  const ServerScreen({super.key});

  @override
  ConsumerState<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends ConsumerState<ServerScreen> {
  late final TextEditingController _ctrl = TextEditingController(text: ref.read(apiBaseUrlProvider));
  bool _busy = false;
  String? _result;
  bool _ok = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<bool> _test(String url) async {
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final res = await Dio(
        BaseOptions(connectTimeout: const Duration(seconds: 6), receiveTimeout: const Duration(seconds: 8)),
      ).get<Map<String, dynamic>>('$url/health');
      _ok = res.data?['status'] == 'ok';
      _result = _ok ? 'Conexión correcta con la API.' : 'El servidor respondió, pero no parece la API de AlertaBGA.';
    } on DioException catch (e) {
      _ok = false;
      _result = switch (e.type) {
        DioExceptionType.connectionTimeout || DioExceptionType.receiveTimeout => 'Sin respuesta. Revise que el teléfono esté en la misma red Wi-Fi que el PC y que el firewall permita el puerto 8000.',
        DioExceptionType.connectionError =>
          'No se pudo conectar. Revise la IP del PC, que Docker esté corriendo y el firewall.',
        _ => 'Error ${e.response?.statusCode ?? ''}: revise la dirección (debe terminar en /api/py).',
      };
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return _ok;
  }

  Future<void> _autodetect() async {
    setState(() {
      _busy = true;
      _result = 'Buscando en la red… (hasta 15 s)';
      _ok = true;
    });
    final url = await ref.read(rediscoverProvider)();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _ok = url != null;
      if (url != null) _ctrl.text = url;
      _result = url != null
          ? 'Servidor encontrado: $url'
          : 'No se encontró. Revise que el PC tenga Docker corriendo, que estén en la misma Wi-Fi '
                'y que el firewall permita los puertos 8000 y 54321.';
    });
  }

  Future<void> _save() async {
    final url = normalizeApiUrl(_ctrl.text);
    _ctrl.text = url;
    if (!isValidApiUrl(url)) {
      setState(() {
        _ok = false;
        _result = 'Dirección no válida. Ejemplo: 192.168.1.4 o http://192.168.1.4:8000/api/py';
      });
      return;
    }
    await _test(url);
    await ref.read(apiBaseUrlProvider.notifier).change(url);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_ok ? 'Servidor guardado' : 'Guardado, pero aún sin conexión')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(apiBaseUrlProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Servidor')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('En uso: $current', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          const Text(
            'La app busca el servidor sola en su red Wi-Fi cuando pierde la conexión. '
            'Escriba una dirección solo si la búsqueda automática no lo encuentra.',
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: _busy ? null : _autodetect,
            icon: const Icon(Icons.wifi_find),
            label: const Text('Buscar servidor en la red'),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _ctrl,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Dirección de la API',
              helperText: 'Basta la IP del PC, ej. 192.168.1.4 (se completa :8000/api/py)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _test(normalizeApiUrl(_ctrl.text)),
                  child: const Text('Probar'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(onPressed: _busy ? null : _save, child: const Text('Guardar')),
              ),
            ],
          ),
          if (_busy) const Padding(padding: EdgeInsets.only(top: 16), child: LinearProgressIndicator()),
          if (_result != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                _result!,
                style: TextStyle(color: _ok ? Colors.green.shade700 : Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 24),
          if (Env.apiBaseUrl.isNotEmpty && current != Env.apiBaseUrl)
            TextButton(
              onPressed: () async {
                await ref.read(apiBaseUrlProvider.notifier).reset();
                _ctrl.text = Env.apiBaseUrl;
              },
              child: Text('Volver a la dirección de fábrica (${Env.apiBaseUrl})'),
            ),
          const SizedBox(height: 8),
          const Text(
            'Con cable USB, en cualquier red: ejecute en el PC\n'
            '  adb reverse tcp:8000 tcp:8000\n  adb reverse tcp:54321 tcp:54321\n'
            'y use la dirección 127.0.0.1',
            style: TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ],
      ),
    );
  }
}
