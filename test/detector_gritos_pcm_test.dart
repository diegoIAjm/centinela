import 'dart:typed_data';

import 'package:centinela/services/detector_gritos_pcm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('RMS usa dBFS y trata silencio sin valores infinitos', () {
    expect(DetectorGritosPcm.nivelDbfs(Int16List(20)), -120);
    expect(
      DetectorGritosPcm.nivelDbfs(Int16List.fromList([16384, -16384])),
      closeTo(-6.0206, 0.001),
    );
  });

  test('Tolera una caída breve sin contarla como sonido alto', () {
    final detector = DetectorGritosPcm(umbralDbfs: -20);
    bool bloque(int inicio, double nivel) => detector.agregar(
      nivelDbfs: nivel,
      inicio: Duration(milliseconds: inicio),
      duracion: const Duration(milliseconds: 100),
    );
    expect(bloque(0, -10), false);
    expect(bloque(100, -10), false);
    expect(bloque(200, -40), false);
    expect(bloque(300, -10), false);
    expect(bloque(400, -10), true);
    expect(bloque(500, -10), false);
  });

  test('Un corte de muestras o una caída larga descarta el candidato', () {
    final detector = DetectorGritosPcm(umbralDbfs: -20);
    bool bloque(int inicio, double nivel) => detector.agregar(
      nivelDbfs: nivel,
      inicio: Duration(milliseconds: inicio),
      duracion: const Duration(milliseconds: 100),
    );
    expect(bloque(0, -10), false);
    expect(bloque(100, -10), false);
    expect(bloque(400, -10), false);
    expect(bloque(500, -40), false);
    expect(bloque(600, -40), false);
    expect(bloque(700, -10), false);
  });
}
