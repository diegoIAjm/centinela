import 'package:centinela_nativo/centinela_nativo.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canal = MethodChannel('centinela_nativo');
  final mensajero = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => mensajero.setMockMethodCallHandler(canal, null));

  test('Inicio y parada se envían al componente nativo en orden', () async {
    final llamadas = <String>[];
    mensajero.setMockMethodCallHandler(canal, (llamada) async {
      llamadas.add(llamada.method);
      return null;
    });
    await CentinelaNativo.iniciarPcmDiagnostico();
    await CentinelaNativo.detenerPcmDiagnostico();
    expect(llamadas, ['iniciarPcmDiagnostico', 'detenerPcmDiagnostico']);
  });

  test('Un error de captura se comunica al servicio', () async {
    mensajero.setMockMethodCallHandler(canal, (_) async {
      throw PlatformException(code: 'PCM_ERROR', message: 'micrófono ocupado');
    });
    await expectLater(CentinelaNativo.iniciarPcmDiagnostico(),
        throwsA(isA<PlatformException>()));
  });
}
