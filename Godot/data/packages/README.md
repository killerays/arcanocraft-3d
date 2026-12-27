# Paquetes de bloques y recetas

Añade cada paquete como un archivo `.json` en esta carpeta. Se aceptan únicamente datos JSON; no se cargan ni ejecutan scripts. Los archivos se validan al iniciar el juego: un paquete con formato envoltorio incorrecto o una lista de bloques inválida se rechaza, mientras que las definiciones y recetas inválidas o con IDs duplicados se omiten y se informan en la salida de Godot.

Estructura:

```json
{
  "format_version": 1,
  "blocks": [
    {
      "id": "ejemplo:bloque",
      "runtime_id": 32,
      "name": "Bloque de ejemplo",
      "short_name": "Ejemplo",
      "material": "stone",
      "hardness": 2.0,
      "properties": {
        "color": [0.45, 0.5, 0.55],
        "drop": "ejemplo:bloque",
        "placeable": true,
        "rotatable": true,
        "solid": true
      }
    }
  ],
  "recipes": [
    {
      "id": "ejemplo:crear_bloque",
      "ingredients": [{ "item": "arcanocraft:stone", "count": 2 }],
      "output": { "item": "ejemplo:bloque", "count": 1 },
      "station": "inventory"
    }
  ]
}
```

`runtime_id` debe ser un entero único de 32 a 255 para los paquetes. Los IDs base 0–31 se reservan para conservar el significado de los mundos guardados y los bloques ya catalogados; elige un ID libre y no lo cambies después de publicar un paquete. Los IDs con namespace son la identidad estable que se escribe en los mundos nuevos. Las propiedades configurables pueden incluir `color`, `top_color`, `end_color`, `drop`, `placeable`, `rotatable`, `transparent` y `solid`; los colores tienen 3 o 4 canales entre 0 y 1. Cada referencia de bloque en una receta o drop debe existir en las definiciones cargadas.

Cada bloque colocado guarda por separado su ID namespaced, `rotation` (0=N, 1=E, 2=S, 3=O) y el diccionario dinámico `data`. Pulsa `R` en escritorio o `Girar` en móvil para recorrer las cuatro direcciones antes de colocarlo. Los mundos anteriores que guardan cambios como IDs numéricos siguen cargándose; los nuevos guardan la identidad namespaced para conservarla aunque el paquete no esté instalado temporalmente. No cambies nunca los IDs runtime publicados.
