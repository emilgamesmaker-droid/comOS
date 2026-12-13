@echo off
chcp 65001 >nul
nasm -f bin boot.asm -o boot.bin
if errorlevel 1 pause & exit /b 1
nasm -f bin os.asm -o os.bin
if errorlevel 1 pause & exit /b 1
nasm -f bin sys.asm -o sys.bin
if errorlevel 1 pause & exit /b 1

copy /b boot.bin + os.bin + sys.bin disk.img >nul
powershell -Command "$f=[IO.File]::OpenWrite('disk.img'); $f.SetLength(1474560); $f.Close()"

if not exist hdd.img "C:\Program Files\qemu\qemu-img.exe" create -f raw hdd.img 10M
"C:\Program Files\qemu\qemu-system-i386.exe" -fda disk.img -hda hdd.img -boot a
