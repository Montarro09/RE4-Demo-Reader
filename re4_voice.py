# re4_voice.py - programa acompanante del lector de menus RE4 v1
# Lee reframework/data/re4_speech.txt y dice cada anuncio nuevo con la
# voz de Windows (SAPI). Sin instalar nada extra: usa PowerShell.
# Uso: python re4_voice.py [ruta_al_archivo_re4_speech.txt]
# Si no se da ruta, busca junto a este programa en
# reframework/data/re4_speech.txt

import os
import subprocess
import sys
import time

def default_path():
    here = os.path.dirname(os.path.abspath(__file__))
    return os.path.join(here, "reframework", "data", "re4_speech.txt")

def speak(text, proc_holder):
    # Interrumpir el anuncio anterior para que no se acumulen.
    old = proc_holder.get("proc")
    if old is not None and old.poll() is None:
        try:
            old.terminate()
        except Exception:
            pass
    safe = text.replace("'", "''")
    script = (
        "Add-Type -AssemblyName System.Speech; "
        "$s = New-Object System.Speech.Synthesis.SpeechSynthesizer; "
        "$v = $s.GetInstalledVoices() | Where-Object { $_.VoiceInfo.Culture.Name -like 'es*' } | Select-Object -First 1; "
        "if ($v) { $s.SelectVoice($v.VoiceInfo.Name) }; "
        "$s.Rate = 1; "
        f"$s.Speak('{safe}')"
    )
    proc_holder["proc"] = subprocess.Popen(
        ["powershell", "-NoProfile", "-Command", script],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )

def main():
    path = sys.argv[1] if len(sys.argv) > 1 else default_path()
    print("Lector de menus RE4: esperando anuncios en")
    print(path)
    print("Deja esta ventana abierta mientras juegas. Ctrl+C para salir.")
    last = ""
    holder = {}
    while True:
        try:
            with open(path, "r", encoding="utf-8", errors="replace") as f:
                content = f.read().strip()
        except OSError:
            content = ""
        if content and content != last:
            last = content
            text = content.split("|", 1)[1] if "|" in content else content
            print("Dice:", text)
            speak(text, holder)
        time.sleep(0.15)

if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("Lector detenido.")
