#!/bin/bash
# macOS: double-click this file in Finder to build the app.
bash "$(dirname "$0")/build.sh" "$@"
status=$?
echo
read -r -p "Press Return to close this window. " _
exit $status
