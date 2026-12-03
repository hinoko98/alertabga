import 'package:alertabga/core/config/server_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('completa esquema, puerto y ruta a partir de la IP', () {
    expect(normalizeApiUrl('192.168.1.4'), 'http://192.168.1.4:8000/api/py');
    expect(normalizeApiUrl(' 10.10.19.62:8000 '), 'http://10.10.19.62:8000/api/py');
    expect(normalizeApiUrl('127.0.0.1'), 'http://127.0.0.1:8000/api/py');
  });

  test('respeta direcciones completas y quita la barra final', () {
    expect(normalizeApiUrl('http://192.168.1.4:8000/api/py/'), 'http://192.168.1.4:8000/api/py');
    expect(normalizeApiUrl('https://alertabga.example.co/api/py'), 'https://alertabga.example.co/api/py');
  });

  test('valida la dirección', () {
    expect(isValidApiUrl('http://192.168.1.4:8000/api/py'), isTrue);
    expect(isValidApiUrl('http://'), isFalse);
    expect(isValidApiUrl('ftp://x'), isFalse);
  });
}
