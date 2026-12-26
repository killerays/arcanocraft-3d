# Arcanocraft: Survival (Godot)

Proyecto Godot 4.4 para la primera versión móvil y de escritorio del survival voxel. Ábrelo desde Godot con `project.godot` en esta carpeta.

## Incluye

- Mundo por chunks de 16×40×16, generado por semilla y cargado por tandas para repartir el trabajo entre frames.
- Praderas, bosques, desiertos, taiga nevada y montañas; cuevas 3D, vetas de carbón, hierro y cristal, agua y árboles.
- Movimiento en primera persona: WASD/flechas, ratón, espacio, clic izquierdo para minar y derecho para colocar. En móvil, joystick, arrastre para mirar y botones táctiles.
- Barra rápida de seis espacios, inventario de 24 espacios e intercambio de espacios desde el inventario.
- Recetas de tablones y palos. Ciclo día-noche, lluvia, tormenta, nieve y viento según el bioma.
- Guardado automático y manual en `user://arcanocraft_survival.json`: semilla, posición y orientación del jugador, inventario, hora, clima y bloques modificados.

El atlas del juego web vive embebido como dibujo Canvas dentro de `game.html`, no como un recurso de imagen independiente que Godot pueda importar. Esta versión adapta su paleta de bloques y la identidad visual; las caras se dibujan en una malla por chunk con colores por vértice.

## IPA para iPhone

El workflow `.github/workflows/godot-ios-ipa.yml` compila en un runner macOS, exporta el proyecto Xcode y publica `Arcanocraft-survival-unsigned.ipa` como artefacto de GitHub Actions. Se puede lanzar con `workflow_dispatch` después de que el workflow esté en GitHub, o se ejecuta al subir cambios de `Godot/` a `main`.

[Ver compilaciones y descargar la IPA](https://github.com/killerays/arcanocraft-3d/actions/workflows/godot-ios-ipa.yml). Cuando una ejecución termine correctamente, descarga el artefacto `Arcanocraft-Survival-iOS-IPA` desde su página; GitHub lo conserva durante 30 días.

La IPA sale **sin firmar**: no contiene un certificado ni un perfil de aprovisionamiento. La exportación Godot usa un Team ID de ejemplo de diez caracteres porque el exportador exige uno; el workflow desactiva la firma de Xcode. Para instalarla, impórtala en SideInstaller y deja que ese instalador la firme con su propio método. Esta IPA no se puede instalar directamente desde Archivos ni distribuir por App Store.

## Juego para Windows

El workflow `.github/workflows/godot-windows-exe.yml` exporta el juego para Windows x86_64 cuando se suben cambios de `Godot/` a `main`, o al iniciarlo manualmente desde GitHub Actions. [Ver compilaciones y descargar la versión para PC](https://github.com/killerays/arcanocraft-3d/actions/workflows/godot-windows-exe.yml). Al finalizar correctamente, descarga el artefacto `Arcanocraft-Survival-Windows`; contiene un `.exe` autocontenido listo para abrir en Windows.
