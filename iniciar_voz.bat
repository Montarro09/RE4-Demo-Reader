@echo off
rem Arranca el lector de voz del mod de menus RE4.
rem Este archivo debe estar en la carpeta de la demo, junto a re4_voice.py
cd /d "%~dp0"
python re4_voice.py
pause
