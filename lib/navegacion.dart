import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'screens/alarma_activa_screen.dart';
import 'screens/datos_incidente_screen.dart';

final navigatorKey = GlobalKey<NavigatorState>();

/// Una notificación es una solicitud de consulta, no prueba de alarma vigente.
void abrirPantallaAlarma() {
  FlutterBackgroundService().invoke('consultarEstado');
}

final controlAlarma = ControlNavegacionAlarma();

/// La ruta se reserva antes de push para que dos eventos simultáneos no creen
/// dos pantallas. El servicio sigue siendo la fuente de verdad del estado.
class ControlNavegacionAlarma {
  ControlNavegacionAlarma({
    GlobalKey<NavigatorState>? navegador,
    WidgetBuilder? pantalla,
    VoidCallback? consultar,
  }) : _navegador = navegador ?? navigatorKey,
       _pantalla =
           pantalla ?? ((_) => const AlarmaActivaScreen(alarmaYaActiva: true)),
       _consultar = consultar ?? abrirPantallaAlarma;

  final GlobalKey<NavigatorState> _navegador;
  final WidgetBuilder _pantalla;
  final VoidCallback _consultar;
  Route<void>? _ruta;
  bool _activa = false;
  bool _primerPlano = true;
  bool _programado = false;
  bool _esperaCancelacion = false;
  Timer? _temporizadorCancelacion;

  void actualizarEstado(String? estado) {
    if (estado == null) return;
    _activa = estado == 'activa';
    if (!_activa) {
      _esperaCancelacion = false;
      _temporizadorCancelacion?.cancel();
      _temporizadorCancelacion = null;
      final ruta = _ruta;
      if (ruta != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_activa && ruta == _ruta && ruta.isActive) {
            _navegador.currentState?.removeRoute(ruta);
          }
        });
        WidgetsBinding.instance.ensureVisualUpdate();
      }
    }
    _programar();
  }

  void cambiarCiclo(AppLifecycleState estado) {
    _primerPlano = estado == AppLifecycleState.resumed;
    if (_primerPlano) {
      // El estado recibido antes de volver puede haber quedado obsoleto,
      // especialmente después de un PIN de coacción.
      _activa = false;
      _consultar();
    }
  }

  void navegadorListo() => _programar();

  /// Mientras se procesa un PIN no se reabre por eventos anteriores. Si el
  /// servicio no confirma el cambio, vuelve a consultarse para no ocultar una
  /// alarma que siga activa.
  void esperarCancelacion() {
    _esperaCancelacion = true;
    _temporizadorCancelacion?.cancel();
    _temporizadorCancelacion = Timer(const Duration(seconds: 5), () {
      _esperaCancelacion = false;
      _activa = false;
      _consultar();
    });
  }

  void _programar() {
    if (!_activa || !_primerPlano || _esperaCancelacion || _programado) return;
    _programado = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _programado = false;
      if (!_activa || !_primerPlano || _esperaCancelacion) return;
      final navegador = _navegador.currentState;
      if (navegador == null) return;
      final existente = _ruta;
      if (existente != null && existente.isActive) {
        if (!existente.isCurrent) navegador.popUntil((r) => r == existente);
        return;
      }
      final ruta = MaterialPageRoute<void>(builder: _pantalla);
      _ruta = ruta;
      navegador.push(ruta).whenComplete(() {
        if (_ruta == ruta) _ruta = null;
        _programar();
      });
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void dispose() {
    _temporizadorCancelacion?.cancel();
  }
}

/// Vive sobre todas las pantallas, incluso cuando Home no es la ruta visible.
class CoordinadorAlarma extends StatefulWidget {
  const CoordinadorAlarma({
    super.key,
    required this.child,
    this.estados,
    this.control,
    this.consultar,
  });

  final Widget child;
  final Stream<Map<String, dynamic>?>? estados;
  final ControlNavegacionAlarma? control;
  final VoidCallback? consultar;

  @override
  State<CoordinadorAlarma> createState() => _CoordinadorAlarmaState();
}

class _CoordinadorAlarmaState extends State<CoordinadorAlarma>
    with WidgetsBindingObserver {
  StreamSubscription<Map<String, dynamic>?>? _estados;
  late final ControlNavegacionAlarma _control;

  @override
  void initState() {
    super.initState();
    _control = widget.control ?? controlAlarma;
    WidgetsBinding.instance.addObserver(this);
    _estados = (widget.estados ?? FlutterBackgroundService().on('estado'))
        .listen(
          (datos) => _control.actualizarEstado(datos?['alarma'] as String?),
        );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _control.navegadorListo();
        (widget.consultar ?? abrirPantallaAlarma)();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _control.cambiarCiclo(state);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _estados?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Tras cancelar la alarma de verdad (PIN real o "Estoy a salvo"). Con PIN
/// falso el servicio no avisa, así que esto nunca aparece frente al agresor.
Future<void> ofrecerCompletarInforme(int idIncidente) async {
  final contexto = navigatorKey.currentContext;
  if (contexto == null) return;
  final ahora = await showDialog<bool>(
    context: contexto,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.description, size: 40),
      title: const Text('¿Quieres completar el informe ahora?'),
      content: const Text(
        'Puedes registrar quién fue y qué pasó para generar un informe de '
        'denuncia en PDF. Si prefieres, queda pendiente en el historial.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Más tarde'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Sí, ahora'),
        ),
      ],
    ),
  );
  if (ahora != true) return;
  await navigatorKey.currentState?.push(
    MaterialPageRoute(
      builder: (_) => DatosIncidenteScreen(idIncidente: idIncidente),
    ),
  );
}
