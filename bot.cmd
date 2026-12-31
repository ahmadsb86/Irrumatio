@echo off
rem Watch the learned bot, or play it: opens the page (bot/show.py).
title Bot
cd /d "%~dp0"
python -m bot.show %*
if errorlevel 1 pause
