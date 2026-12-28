@echo off
rem Windows uchun Poyga.exe yig'adi. Natija: build\Poyga-Windows va .zip
rem Kerak: Flutter 3.50.4, Visual Studio 2022 ("Desktop development with C++")
setlocal
cd /d "%~dp0"

where flutter >nul 2>nul
if errorlevel 1 (
  echo Flutter topilmadi: https://docs.flutter.dev/get-started/install/windows
  exit /b 1
)

call flutter pub get
if errorlevel 1 exit /b 1
call flutter build windows --release --no-pub
if errorlevel 1 exit /b 1

set "SRC=build\windows\x64\runner\Release"
set "OUT=build\Poyga-Windows"
if not exist "%SRC%\poyga.exe" (
  echo poyga.exe topilmadi: %SRC%
  exit /b 1
)
if exist "%OUT%" rmdir /s /q "%OUT%"
xcopy "%SRC%" "%OUT%\" /e /i /q /y >nul
if errorlevel 1 exit /b 1

rem Visual C++ kutubxonalari: boshqa kompyuterda ham o'rnatmasdan ochilsin.
for %%F in (msvcp140.dll vcruntime140.dll vcruntime140_1.dll) do (
  copy /y "%SystemRoot%\System32\%%F" "%OUT%\" >nul || exit /b 1
)

powershell -NoProfile -Command "Compress-Archive -Path '%OUT%\*' -DestinationPath 'build\Poyga-Windows.zip' -Force"
if errorlevel 1 exit /b 1
echo.
echo Tayyor: %OUT%\poyga.exe
echo Do'stlarga yuborish uchun: build\Poyga-Windows.zip
