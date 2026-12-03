import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'core/auth/session_store.dart';
import 'core/config/env.dart';
import 'core/config/server_config.dart';
import 'core/config/server_discovery.dart';
import 'core/storage/secure_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es_CO');

  // Dirección de la API guardada desde la pantalla "Servidor" (tiene prioridad sobre la compilada).
  const store = SecureKeyValueStore();
  final savedUrl = await ServerConfig(store).loadSaved();
  final missing = Env.missing(api: savedUrl ?? Env.apiBaseUrl);
  if (missing.isNotEmpty) {
    runApp(MissingConfigApp(missing: missing));
    return;
  }

  // La sesión se carga antes de construir el router para no mostrar la bienvenida a quien ya ingresó.
  final session = SessionStore(store);
  await session.load();
  final container = ProviderContainer(overrides: [sessionStoreProvider.overrideWithValue(session)]);
  if (savedUrl != null && savedUrl.isNotEmpty) container.read(apiBaseUrlProvider.notifier).restore(savedUrl);
  runApp(UncontrolledProviderScope(container: container, child: const AlertaBgaApp()));
  // En pruebas: si el servidor cambió de IP, se encuentra solo en segundo plano.
  unawaited(container.read(rediscoverProvider)());
}
