# Diagnóstico PCM en Android

Este modo es exclusivamente para desarrollo: no detecta gritos ni palabras y
no sustituye el sistema actual. No lo uses como protección durante la prueba.
En la configuración de voz desactiva **ambos** modos y guarda. Configura los
permisos y PIN necesarios para iniciar la protección.

Con el teléfono conectado y autorizado para depuración USB, ejecuta:

```sh
flutter run --debug --dart-define=CENTINELA_PCM_DIAGNOSTICO=true
```

Con la app visible, inicia la protección. El servicio intentará iniciar PCM;
si cualquiera de los modos de voz está activo, se rechazará. El modo solo
arranca desde una app depurable con el indicador explícito; una compilación
release no puede invocar la captura de diagnóstico.

En otra terminal ejecuta `adb logcat -s CentinelaPCM:I flutter:I`. Busca
`Captura iniciada` y los resúmenes cada 30 segundos con bloques e indicador
de pantalla. No se guardan muestras ni transcripciones. Bloquea el teléfono
durante 1, 5 y 15 minutos en pruebas separadas; desbloquéalo y compara los
contadores y tiempos de los mensajes con el tiempo real. Deben progresar
también durante la pantalla apagada. Anota modelo, Android, batería, si hay
saltos, errores, pérdida de bloques o periodos sin mensajes. La ausencia de
mensajes no demuestra por sí sola si fue la captura, el proceso o logcat.

Al pausar o detener protección, iniciar dictado, cambiar la configuración de voz
o activarse una alarma, se solicita detener la captura. Comprueba en logcat
`Captura PCM detenida`. Para repetir, vuelve a iniciar la protección desde la
app visible. Si la captura falla, no interpretes la notificación del servicio
como prueba de que está grabando. Las restricciones del fabricante, permisos,
llamadas y otras aplicaciones pueden interrumpir o silenciar la entrada.
