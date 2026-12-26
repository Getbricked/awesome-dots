#!/bin/sh
rm -f /tmp/rofi-screenshot.png
awesome-client 'require("lib.screenshot").fullscreen()' >/dev/null 2>&1
