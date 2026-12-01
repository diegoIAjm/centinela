import 'dart:async';

import 'package:centinela/navegacion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late StreamController<Map<String, dynamic>?> estados;
  late GlobalKey<NavigatorState> navegador;
  late ControlNavegacionAlarma control;
  late int consultas;

  setUp(() {
    estados = StreamController<Map<String, dynamic>?>.broadcast(sync: true);
    navegador = GlobalKey<NavigatorState>();
    consultas = 0;
    control = ControlNavegacionAlarma(
      navegador: navegador,
      consultar: () => consultas++,
      pantalla: (_) => const Scaffold(body: Text('Pantalla de alarma')),
    );
  });

  tearDown(() async {
    control.dispose();
    await estados.close();
  });

  Future<void> iniciar(WidgetTester tester) async {
    await tester.pumpWidget(
      CoordinadorAlarma(
        estados: estados.stream,
        control: control,
        consultar: () => consultas++,
        child: MaterialApp(
          navigatorKey: navegador,
          home: const Scaffold(body: Text('Inicio')),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('Alarma abre sobre otra vista y evita rutas duplicadas', (
    tester,
  ) async {
    await iniciar(tester);
    navegador.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Otra vista')),
      ),
    );
    await tester.pumpAndSettle();
    estados.add({'alarma': 'activa'});
    estados.add({'alarma': 'activa'});
    estados.add({'alarma': 'activa'});
    await tester.pumpAndSettle();
    expect(find.text('Pantalla de alarma'), findsOneWidget);
    estados.add({'alarma': 'activa'});
    await tester.pumpAndSettle();
    expect(find.text('Pantalla de alarma'), findsOneWidget);
    estados.add({'alarma': 'inactiva'});
    await tester.pumpAndSettle();
    expect(find.text('Pantalla de alarma'), findsNothing);
    expect(find.text('Otra vista'), findsOneWidget);
  });

  testWidgets('Estado anterior al navegador se conserva hasta estar listo', (
    tester,
  ) async {
    control.actualizarEstado('activa');
    await iniciar(tester);
    await tester.pumpAndSettle();
    expect(find.text('Pantalla de alarma'), findsOneWidget);
  });

  testWidgets('Cancelación antes del frame evita abrir una alarma obsoleta', (
    tester,
  ) async {
    await iniciar(tester);
    estados.add({'alarma': 'activa'});
    estados.add({'alarma': 'inactiva'});
    await tester.pumpAndSettle();
    expect(find.text('Pantalla de alarma'), findsNothing);
  });

  testWidgets('Al reanudar consulta el servicio y espera su estado actual', (
    tester,
  ) async {
    await iniciar(tester);
    control.cambiarCiclo(AppLifecycleState.paused);
    estados.add({'alarma': 'activa'});
    await tester.pumpAndSettle();
    expect(find.text('Pantalla de alarma'), findsNothing);
    final previas = consultas;
    control.cambiarCiclo(AppLifecycleState.resumed);
    await tester.pump();
    expect(consultas, previas + 1);
    expect(find.text('Pantalla de alarma'), findsNothing);
    estados.add({'alarma': 'activa'});
    await tester.pumpAndSettle();
    expect(find.text('Pantalla de alarma'), findsOneWidget);
  });

  testWidgets('PIN falso no reabre ante un evento activo anterior', (
    tester,
  ) async {
    await iniciar(tester);
    estados.add({'alarma': 'activa'});
    await tester.pumpAndSettle();
    control.esperarCancelacion();
    navegador.currentState!.pop();
    estados.add({'alarma': 'activa'});
    await tester.pumpAndSettle();
    expect(find.text('Pantalla de alarma'), findsNothing);
    estados.add({'alarma': 'falsaAlarma'});
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Pantalla de alarma'), findsNothing);
  });

  testWidgets('Si no confirma cancelación vuelve a consultar', (tester) async {
    await iniciar(tester);
    estados.add({'alarma': 'activa'});
    await tester.pumpAndSettle();
    control.esperarCancelacion();
    navegador.currentState!.pop();
    await tester.pumpAndSettle();
    final previas = consultas;
    await tester.pump(const Duration(seconds: 5));
    estados.add({'alarma': 'activa'});
    await tester.pumpAndSettle();
    expect(consultas, previas + 1);
    expect(find.text('Pantalla de alarma'), findsOneWidget);
  });
}
