# Importar una selección de FTM

El gestor lee el destino común de las entradas de manifest.json incluido en la compilación. Para otro destino, elige Body, Head o Magic en Mods. En Tools pulsa **Exportar selección JSON**. Apagar el perfil y exportar de nuevo genera una solicitud de restauración.

Ejemplos para un juego propio con identificador com.example.game

```json
{"version":1,"bundleID":"com.example.game","action":"select","profile":"body"}
```

```json
{"version":1,"bundleID":"com.example.game","action":"restore"}
```

## Integración en el juego receptor

Añade GameProfileImport.swift al destino del juego. Desde su selector de documentos, lee el JSON elegido por el usuario y llama a `try GameProfileImport.decode(data)`. Muestra la selección y solicita confirmación antes de cambiar las preferencias del juego.

Un perfil válido selecciona una configuración que el juego ya debe tener definida. El resultado nil indica restaurar los valores originales. Si se lanza un error, conserva el estado anterior. El identificador comprueba el destino, pero no autentica al emisor. Trata el JSON como una preferencia local sin privilegios.

El ejemplo solo decodifica la solicitud. No instala recursos ni abre archivos de otras apps. La confirmación de exportación del gestor acredita que se guardó el JSON. El juego receptor controla la importación y su resultado.
