"""Ajusta os arquivos Android gerados pelo `flutter create` no GitHub Actions:
nome do app, permissão de microfone e acesso ao reconhecimento de voz."""
import pathlib
import re

m = pathlib.Path("android/app/src/main/AndroidManifest.xml")
x = m.read_text(encoding="utf-8")

x = re.sub(r'android:label="[^"]*"', 'android:label="Inspeção Predial"', x, count=1)

perms = (
    '    <uses-permission android:name="android.permission.RECORD_AUDIO"/>\n'
    '    <uses-permission android:name="android.permission.INTERNET"/>\n'
)
if "RECORD_AUDIO" not in x:
    x = x.replace("<application", perms + "    <application", 1)

voz = (
    '        <intent>\n'
    '            <action android:name="android.speech.RecognitionService" />\n'
    '        </intent>\n'
)
if "RecognitionService" not in x:
    if "<queries>" in x:
        x = x.replace("<queries>", "<queries>\n" + voz, 1)
    else:
        x = x.replace("</manifest>", "    <queries>\n" + voz + "    </queries>\n</manifest>", 1)

m.write_text(x, encoding="utf-8")
print(x)

# Ícone do app (adaptativo, vetorial) e tela de abertura azul-marinho
import shutil
shutil.copytree("tool/android_res", "android/app/src/main/res", dirs_exist_ok=True)
print("Recursos copiados: ícone e tela de abertura")
