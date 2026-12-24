# RE4 Demo Reader

Version 0.1

Lector hablado de menus para la demo gratuita Chainsaw Demo de
Resident Evil 4 Remake en Steam, pensado para jugadores ciegos o con
baja vision. Lee el texto interno en vivo del juego con REFramework;
no hay que registrar textos a mano.

## Que lee hoy

- Pantalla de titulo, con la tecla correcta para iniciar.
- Menu principal.
- Dialogos de si/no con la opcion enfocada.
- Pestanas de opciones y nombre de cada ajuste.
- Valores: deslizadores en porcentaje, si/no y casi todos los valores
  de texto.
- Texto explicativo de la derecha despues del nombre y el valor
  (sin probar todavia en juego).

## Limitaciones conocidas

- Probado solo en la demo, no en el juego completo.
- Los valores a veces se revuelven al cambiar de ventana o aplicar un
  ajuste; la version 0.1 espera dos lecturas iguales antes de anunciar,
  sin probar todavia.
- La voz es la de Windows en espanol, no NVDA todavia.

## Instalacion

1. Instala REFramework en la demo: solo dinput8.dll junto al ejecutable.
2. Copia la carpeta reframework de este repo en la carpeta de la demo.
3. Copia re4_voice.py e iniciar_voz.bat junto al ejecutable.
4. Abre iniciar_voz.bat, dejalo abierto, y abre la demo.
5. Debe decir: Lector de menus listo.

## Creditos

Hecho por Enrique, dirigiendo y probando, con Muse programando.
El camino de lectura de opciones se aprendio del mod RE4 Access de
Mmaslo1: https://github.com/Mmaslo1/RE4-Access
