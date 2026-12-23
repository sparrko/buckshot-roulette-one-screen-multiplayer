@echo off
chcp 65001 >nul
echo Opening ports 8080 (HTTP) and 8081 (WebSocket) in Windows Firewall for Buckshot Roulette One-Screen Multiplayer...
netsh advfirewall firewall delete rule name="BuckshotSDM_HTTP" >nul 2>&1
netsh advfirewall firewall delete rule name="BuckshotSDM_WS" >nul 2>&1
netsh advfirewall firewall add rule name="BuckshotSDM_HTTP" dir=in action=allow protocol=TCP localport=8080 profile=private,public
netsh advfirewall firewall add rule name="BuckshotSDM_WS" dir=in action=allow protocol=TCP localport=8081 profile=private,public
echo.
if %errorlevel%==0 (
    echo DONE! Ports 8080 and 8081 are now open.
) else (
    echo ERROR: Run this file as Administrator (Right-click -^> Run as administrator).
)
pause
