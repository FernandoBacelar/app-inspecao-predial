"""Ajusta o projeto Windows gerado pelo `flutter create` no GitHub Actions:
título e tamanho da janela."""
import pathlib

m = pathlib.Path("windows/runner/main.cpp")
x = m.read_text(encoding="utf-8")
x = x.replace('L"inspecao_predial"', r'L"Inspe\u00e7\u00e3o Predial"')
x = x.replace("Win32Window::Size size(1280, 720);", "Win32Window::Size size(1400, 900);")
m.write_text(x, encoding="utf-8")
print(x)
