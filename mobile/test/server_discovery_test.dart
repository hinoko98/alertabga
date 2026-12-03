import 'package:alertabga/core/config/server_discovery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('solo busca en entornos de prueba (http), nunca en producción (https)', () {
    expect(ServerDiscovery.enabledFor('http://192.168.1.4:8000/api/py'), isTrue);
    expect(ServerDiscovery.enabledFor(''), isTrue);
    expect(ServerDiscovery.enabledFor('https://api.alertabga.gov.co/api/py'), isFalse);
  });

  test('si la dirección actual responde, la conserva sin escanear', () async {
    final probed = <String>[];
    final d = ServerDiscovery(
      probe: (u) async {
        probed.add(u);
        return u == 'http://192.168.1.4:8000/api/py';
      },
    );
    expect(await d.find(current: 'http://192.168.1.4:8000/api/py'), 'http://192.168.1.4:8000/api/py');
    expect(probed, hasLength(1));
  });

  test('prueba el cable USB (adb reverse) cuando la IP anterior ya no responde', () async {
    final d = ServerDiscovery(probe: (u) async => u == 'http://127.0.0.1:8000/api/py');
    expect(await d.find(current: 'http://192.168.1.4:8000/api/py'), 'http://127.0.0.1:8000/api/py');
  });

  test('búsquedas simultáneas comparten un solo escaneo', () async {
    var calls = 0;
    final d = ServerDiscovery(
      probe: (u) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return u.contains('10.0.2.2');
      },
    );
    final r = await Future.wait([
      d.find(current: 'http://1.2.3.4:8000/api/py'),
      d.find(current: 'http://1.2.3.4:8000/api/py'),
    ]);
    expect(r, everyElement('http://10.0.2.2:8000/api/py'));
    expect(calls, lessThanOrEqualTo(4));
  });
}
