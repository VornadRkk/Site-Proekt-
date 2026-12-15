@echo off
call "%~dp0Start-Local.cmd" -Offline %*
exit /b %ERRORLEVEL%
