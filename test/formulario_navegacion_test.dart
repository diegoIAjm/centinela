import 'dart:async';
import 'dart:io';

import 'package:centinela/models/formulario_denuncia.dart';
import 'package:centinela/models/incidente.dart';
import 'package:centinela/screens/datos_incidente_screen.dart';
import 'package:centinela/screens/detalle_incidente_screen.dart';
import 'package:centinela/services/informe_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _InformesFalso extends InformeService {
  _InformesFalso(this.rutaPdf);

  final String rutaPdf;
  final Completer<String?> resultado = Completer<String?>();
  int guardados = 0;
  Map<String, String>? formulario;

  @override
  Future<Incidente?> obtenerIncidente(int id) async => Incidente(
    id: id,
    fecha: DateTime(2026),
    finalizado: true,
    nombreAgresor: 'Persona',
    relato: 'Relato de prueba',
    rutaPdf: guardados > 0 ? rutaPdf : null,
    formulario: const {
      CampoFormulario.denIdioma: 'Dato histórico',
      CampoFormulario.denFechaNacimiento: 'Fecha histórica',
      CampoFormulario.municipio: 'Municipio histórico',
    },
  );

  @override
  Future<Map<String, dynamic>> obtenerDatosDenunciante() async => {
    'nombre_completo': 'Persona denunciante',
  };

  @override
  Future<bool> datosDenuncianteCompletos() async => true;

  @override
  Future<String?> completarIncidente(
    int id,
    Map<String, dynamic> datos, {
    Map<String, String>? formulario,
  }) {
    guardados++;
    this.formulario = formulario;
    return resultado.future;
  }
}

void main() {
  testWidgets('Genera una sola vez y abre las opciones del PDF local', (
    tester,
  ) async {
    final directorio = await tester.runAsync(
      () => Directory.systemTemp.createTemp('centinela_pdf_'),
    );
    expect(directorio, isNotNull);
    addTearDown(() => directorio!.delete(recursive: true));
    final pdf = File('${directorio!.path}/informe.pdf');
    await tester.runAsync(() => pdf.writeAsString('%PDF-'));
    final informes = _InformesFalso(pdf.path);
    await tester.pumpWidget(
      MaterialApp(
        home: DatosIncidenteScreen(idIncidente: 1, informes: informes),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Guardar y generar formulario'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Guardar y generar formulario'));
    await tester.pump();
    expect(informes.guardados, 1);
    await tester.tap(
      find.text('Generando y subiendo PDF…'),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(informes.guardados, 1);
    expect(informes.formulario?[CampoFormulario.denIdioma], 'Dato histórico');
    expect(
      informes.formulario?[CampoFormulario.denFechaNacimiento],
      'Fecha histórica',
    );
    expect(
      informes.formulario?[CampoFormulario.municipio],
      'Municipio histórico',
    );
    expect(find.byType(DetalleIncidenteScreen), findsNothing);
    informes.resultado.complete('No se pudo subir');
    await tester.pumpAndSettle();
    expect(find.byType(DetalleIncidenteScreen), findsOneWidget);
    expect(find.text('Ver PDF'), findsOneWidget);
    expect(find.text('Compartir PDF'), findsOneWidget);
  });

  testWidgets('Si falla la generación permanece en el formulario', (
    tester,
  ) async {
    final informes = _InformesFalso('sin_archivo.pdf');
    await tester.pumpWidget(
      MaterialApp(
        home: DatosIncidenteScreen(idIncidente: 1, informes: informes),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Guardar y generar formulario'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Guardar y generar formulario'));
    await tester.pump();
    informes.resultado.completeError(StateError('Falló el PDF'));
    await tester.pumpAndSettle();
    expect(find.byType(DatosIncidenteScreen), findsOneWidget);
    expect(find.byType(DetalleIncidenteScreen), findsNothing);
    expect(find.textContaining('No se pudo generar el PDF'), findsOneWidget);
  });

  testWidgets('La edad fuera de rango impide guardar', (tester) async {
    final informes = _InformesFalso('sin_archivo.pdf');
    await tester.pumpWidget(
      MaterialApp(
        home: DatosIncidenteScreen(idIncidente: 1, informes: informes),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Más datos del denunciado'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(TextFormField, 'Edad'));
    await tester.enterText(find.widgetWithText(TextFormField, 'Edad'), '121');
    await tester.scrollUntilVisible(
      find.text('Guardar y generar formulario'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Guardar y generar formulario'));
    await tester.pumpAndSettle();
    expect(informes.guardados, 0);
  });

  testWidgets('Editar vuelve al detalle existente después de guardar', (
    tester,
  ) async {
    final informes = _InformesFalso('sin_archivo.pdf');
    await tester.pumpWidget(
      MaterialApp(home: DetalleIncidenteScreen(id: 1, informes: informes)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Editar formulario de denuncia'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Guardar y generar formulario'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Guardar y generar formulario'));
    await tester.pump();
    informes.resultado.complete(null);
    await tester.pumpAndSettle();
    expect(find.byType(DatosIncidenteScreen), findsNothing);
    expect(find.byType(DetalleIncidenteScreen), findsOneWidget);
    expect(informes.guardados, 1);
  });
}
