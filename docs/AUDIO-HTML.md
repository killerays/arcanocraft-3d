# Diseño de audio de la versión HTML

## Alcance

Este documento describe el audio sintetizado en `game.html`. No introduce recursos externos ni modifica las versiones Android, iOS o Godot. Se mantiene la compatibilidad con partidas antiguas y el inicio de audio tras la primera interacción del jugador, requerido por los navegadores.

## Mezcla y preferencias

La señal usa cuatro buses en cadena: efectos, ambiente y música entran al bus maestro, que sale al dispositivo. El bus maestro permanece en 0 dB cuando su control está al 100%; los deslizadores convierten su valor lineal a una curva cuadrática para que los cambios bajos sigan siendo audibles. Silenciar el botón superior atenúa el bus maestro sin borrar los niveles seleccionados.

- **General:** nivel final de toda la mezcla.
- **Efectos:** acciones del jugador, bloques, combate, criaturas e interfaz sonora.
- **Ambiente:** viento, lluvia y señales ambientales del mundo.
- **Música:** base tonal y notas procedurales, independiente de los efectos.

Los cuatro niveles y el silencio se guardan en `localStorage` bajo `arcano3d_audio`, compartidos entre partidas del navegador. Los valores antiguos guardados dentro de una partida solo sirven de respaldo si todavía no hay preferencias de audio nuevas.

## Síntesis y variación

Los efectos continúan generándose con Web Audio, ahora encaminados al bus de su categoría. Se conserva el límite global de 20 voces; pequeñas variaciones aleatorias de tono, filtro y amplitud reducen la repetición mecánica sin cambiar las familias tímbricas de los materiales. El buffer de ruido compartido alimenta lluvia y viento; no se descargan muestras ni dependencias adicionales.

## Música adaptativa

Una almohadilla de dos osciladores de seno y una secuencia pentatónica breve crean una capa ambiental original y ligera. La raíz tonal y el motivo siguen el estado del mundo: interior de cuevas, agua, bioma, día/noche y condiciones meteorológicas. Los cambios de raíz se suavizan en vez de reiniciar bruscamente la música. El nivel de música a cero la desactiva; al abrir un menú o silenciar el juego, se detiene la programación y la almohadilla se desvanece.

## Comprobaciones manuales

1. Iniciar o continuar una partida, entrar en Ajustes y comprobar los cuatro controles.
2. Mover cada control y confirmar que solo cambia su categoría; recargar y confirmar que los niveles permanecen.
3. Silenciar y reactivar con el botón superior: debe conservar los niveles y seguir respondiendo a la primera interacción.
4. Probar acciones repetidas, lluvia/viento y música en al menos dos estados (día/noche o superficie/cueva); confirmar que la música se adapta sin reinicios audibles ni voces ilimitadas.
5. Usar controles táctiles y teclado; comprobar que los menús y el juego siguen funcionando con el sonido silenciado.

Las comprobaciones del navegador y de escucha deben realizarse en el juego publicado; no se presenta una medición de sonoridad como si se hubiera hecho aquí.
