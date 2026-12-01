package com.example.centinela_nativo;

import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.os.SystemClock;
import android.os.PowerManager;
import android.content.Context;
import android.util.Log;

import java.util.Arrays;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;

/**
 * Captura experimental. Aún no se conecta al servicio ni se inicia desde la UI.
 * Solo esta instancia debe abrir el micrófono cuando se adopte la arquitectura.
 * Los consumidores reciben PCM mono a 16 kHz; cada uno tiene una cola acotada.
 */
final class CapturaPcmCompartida {
  static final int FRECUENCIA = 16000;
  private static final int MUESTRAS_BLOQUE = 320; // 20 ms
  private static final String TAG = "CentinelaPCM";
  private static final CapturaPcmCompartida INSTANCIA = new CapturaPcmCompartida();

  static CapturaPcmCompartida instancia() { return INSTANCIA; }

  interface Consumidor {
    /** El arreglo es exclusivo del consumidor. La secuencia revela pérdidas. */
    void recibir(short[] muestras, long secuencia, long tiempoLecturaNanos);
  }

  private static final class Suscripcion {
    final Consumidor consumidor;
    final AtomicLong descartados = new AtomicLong();
    final ThreadPoolExecutor ejecutor;

    Suscripcion(Consumidor consumidor) {
      this.consumidor = consumidor;
      ejecutor = new ThreadPoolExecutor(1, 1, 0, TimeUnit.MILLISECONDS,
          new ArrayBlockingQueue<>(50), (tarea, executor) -> {
            long perdidos = descartados.incrementAndGet();
            if (perdidos == 1 || perdidos % 100 == 0) {
              Log.w(TAG, "Bloques descartados por consumidor lento: " + perdidos);
            }
          });
    }
  }

  private final CopyOnWriteArrayList<Suscripcion> consumidores = new CopyOnWriteArrayList<>();
  private volatile boolean activo;
  private AudioRecord grabador;
  private Thread hilo;
  private Context contexto;

  private CapturaPcmCompartida() {}

  void agregarConsumidor(Consumidor consumidor) {
    for (Suscripcion s : consumidores) if (s.consumidor == consumidor) return;
    consumidores.add(new Suscripcion(consumidor));
  }

  void quitarConsumidor(Consumidor consumidor) {
    for (Suscripcion s : consumidores) {
      if (s.consumidor == consumidor && consumidores.remove(s)) {
        s.ejecutor.shutdownNow();
      }
    }
  }

  /** Llamar solo tras iniciar el servicio de micrófono con permiso concedido. */
  synchronized void iniciar(Context context) {
    if (activo || hilo != null) throw new IllegalStateException("Captura ya iniciada");
    int minimo = AudioRecord.getMinBufferSize(FRECUENCIA,
        AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
    if (minimo <= 0) throw new IllegalStateException("Formato PCM no disponible: " + minimo);
    AudioRecord nuevo = new AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION,
        FRECUENCIA, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
        Math.max(minimo, MUESTRAS_BLOQUE * 2 * 4));
    if (nuevo.getState() != AudioRecord.STATE_INITIALIZED) {
      nuevo.release();
      throw new IllegalStateException("No se pudo inicializar AudioRecord");
    }
    try {
      nuevo.startRecording();
      if (nuevo.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING) {
        throw new IllegalStateException("AudioRecord no inició la captura");
      }
    } catch (RuntimeException e) {
      nuevo.release();
      throw e;
    }
    grabador = nuevo;
    contexto = context.getApplicationContext();
    activo = true;
    hilo = new Thread(() -> leer(nuevo), "centinela-pcm");
    hilo.start();
    Log.i(TAG, "Captura iniciada: PCM16 mono 16000 Hz");
  }

  private void leer(AudioRecord fuente) {
    short[] bloque = new short[MUESTRAS_BLOQUE];
    long secuencia = 0;
    long ultimaLectura = SystemClock.elapsedRealtimeNanos();
    long ultimoResumen = ultimaLectura;
    boolean pantallaAnterior = pantallaEncendida();
    Log.i(TAG, "Estado inicial de pantalla: " + (pantallaAnterior ? "encendida" : "apagada"));
    try {
      while (activo) {
        int cantidad = fuente.read(bloque, 0, bloque.length);
        long ahora = SystemClock.elapsedRealtimeNanos();
        if (!activo) break;
        if (cantidad <= 0) {
          Log.e(TAG, "Lectura PCM fallida: " + cantidad);
          break;
        }
        long intervaloMs = (ahora - ultimaLectura) / 1_000_000;
        if (intervaloMs > 250) Log.w(TAG, "Intervalo sin lectura PCM: " + intervaloMs + " ms");
        ultimaLectura = ahora;
        boolean pantalla = pantallaEncendida();
        if (pantalla != pantallaAnterior) {
          Log.i(TAG, "Pantalla " + (pantalla ? "encendida" : "apagada") + "; bloques: " + secuencia);
          pantallaAnterior = pantalla;
        }
        final long numero = secuencia++;
        for (Suscripcion s : consumidores) {
          short[] copia = Arrays.copyOf(bloque, cantidad);
          s.ejecutor.execute(() -> {
            try { s.consumidor.recibir(copia, numero, ahora); }
            catch (RuntimeException e) { Log.e(TAG, "Error en consumidor PCM", e); }
          });
        }
        if (ahora - ultimoResumen >= 30_000_000_000L) {
          Log.i(TAG, "Captura activa; bloques leídos: " + secuencia
              + "; pantalla " + (pantalla ? "encendida" : "apagada")
              + "; intervalo último bloque: " + intervaloMs + " ms");
          ultimoResumen = ahora;
        }
      }
    } catch (RuntimeException e) {
      Log.e(TAG, "Captura PCM interrumpida", e);
    } finally {
      synchronized (this) {
        activo = false;
        if (grabador == fuente) grabador = null;
        fuente.release();
        hilo = null;
      }
      Log.i(TAG, "Captura PCM detenida");
    }
  }

  /** No inicia otra captura hasta que el hilo anterior haya liberado el dispositivo. */
  void detener() throws InterruptedException {
    Thread anterior;
    synchronized (this) {
      activo = false;
      anterior = hilo;
      if (grabador != null) {
        try { grabador.stop(); }
        catch (IllegalStateException e) { Log.w(TAG, "Error al detener captura", e); }
      }
    }
    if (anterior != null && anterior != Thread.currentThread()) anterior.join(3000);
    if (anterior != null && anterior.isAlive()) {
      throw new IllegalStateException("El micrófono no se liberó a tiempo");
    }
  }

  private boolean pantallaEncendida() {
    PowerManager energia = (PowerManager) contexto.getSystemService(Context.POWER_SERVICE);
    return energia != null && energia.isInteractive();
  }
}
