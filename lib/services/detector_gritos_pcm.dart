import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

/// Analiza bloques PCM mono de 16 bits. Los tiempos son monotónicos y cada
/// bloque debe representar muestras consecutivas; una discontinuidad reinicia
/// el candidato para no sumar sonido de antes y después de un corte.
class DetectorGritosPcm {
  DetectorGritosPcm({
    required this.umbralDbfs,
    this.histeresisDb = 3,
    this.ventana = const Duration(milliseconds: 700),
    this.minimoAlto = const Duration(milliseconds: 400),
    this.caidaMaxima = const Duration(milliseconds: 150),
    this.enfriamiento = const Duration(seconds: 2),
  }) : assert(umbralDbfs <= 0),
       assert(histeresisDb >= 0),
       assert(ventana > Duration.zero),
       assert(minimoAlto > Duration.zero && minimoAlto <= ventana),
       assert(caidaMaxima >= Duration.zero);

  final double umbralDbfs;
  final double histeresisDb;
  final Duration ventana;
  final Duration minimoAlto;
  final Duration caidaMaxima;
  final Duration enfriamiento;
  final Queue<({Duration inicio, Duration fin, bool alto})> _bloques = Queue();
  Duration? _finAnterior;
  Duration? _finUltimaAlarma;
  Duration _caida = Duration.zero;
  bool _candidato = false;

  static double nivelDbfs(Int16List muestras) {
    if (muestras.isEmpty) throw ArgumentError('El bloque PCM está vacío');
    var suma = 0.0;
    for (final muestra in muestras) {
      final normalizada = muestra / 32768.0;
      suma += normalizada * normalizada;
    }
    final rms = math.sqrt(suma / muestras.length);
    return rms == 0 ? -120 : math.max(-120, 20 * math.log(rms) / math.ln10);
  }

  bool agregar({
    required double nivelDbfs,
    required Duration inicio,
    required Duration duracion,
  }) {
    if (!nivelDbfs.isFinite || duracion <= Duration.zero || inicio.isNegative) {
      throw ArgumentError('Nivel o tiempo PCM inválido');
    }
    if (_finAnterior != null && inicio != _finAnterior) reiniciar();
    final fin = inicio + duracion;
    _finAnterior = fin;
    if (_finUltimaAlarma != null && fin - _finUltimaAlarma! < enfriamiento) {
      return false;
    }

    final alto = nivelDbfs >= umbralDbfs;
    if (!_candidato) {
      if (!alto) return false;
      _candidato = true;
    }
    // La histéresis conserva el candidato, pero solo el sonido que supera el
    // umbral de entrada suma evidencia para activar.
    if (nivelDbfs < umbralDbfs - histeresisDb) {
      _caida += duracion;
    } else {
      _caida = Duration.zero;
    }
    if (_caida > caidaMaxima) {
      _limpiarCandidato();
      return false;
    }

    _bloques.add((inicio: inicio, fin: fin, alto: alto));
    final limite = fin - ventana;
    while (_bloques.isNotEmpty && _bloques.first.fin <= limite) {
      _bloques.removeFirst();
    }
    var microsAltos = 0;
    for (final bloque in _bloques) {
      if (bloque.alto) {
        final desde = bloque.inicio < limite ? limite : bloque.inicio;
        microsAltos += (bloque.fin - desde).inMicroseconds;
      }
    }
    if (microsAltos < minimoAlto.inMicroseconds) return false;
    _finUltimaAlarma = fin;
    _limpiarCandidato();
    return true;
  }

  void _limpiarCandidato() {
    _bloques.clear();
    _caida = Duration.zero;
    _candidato = false;
  }

  void reiniciar() {
    _limpiarCandidato();
    _finAnterior = null;
  }
}
