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

# Login do Google (Google Drive): retorno do navegador para o app
retorno = (
    '        <activity android:name="com.linusu.flutter_web_auth_2.CallbackActivity" android:exported="true">\n'
    '            <intent-filter android:label="flutter_web_auth_2">\n'
    '                <action android:name="android.intent.action.VIEW" />\n'
    '                <category android:name="android.intent.category.DEFAULT" />\n'
    '                <category android:name="android.intent.category.BROWSABLE" />\n'
    '                <data android:scheme="br.eng.fernandobacelar.inspecaopredial" />\n'
    '            </intent-filter>\n'
    '        </activity>\n'
)
if "CallbackActivity" not in x:
    x = x.replace("</application>", retorno + "    </application>", 1)
abas = (
    '        <intent>\n'
    '            <action android:name="android.support.customtabs.action.CustomTabsService" />\n'
    '        </intent>\n'
)
if "CustomTabsService" not in x:
    x = x.replace("<queries>", "<queries>\n" + abas, 1)

m.write_text(x, encoding="utf-8")
print(x)

# Ícone do app (adaptativo, vetorial) e tela de abertura azul-marinho
import shutil
shutil.copytree("tool/android_res", "android/app/src/main/res", dirs_exist_ok=True)
print("Recursos copiados: ícone e tela de abertura")
