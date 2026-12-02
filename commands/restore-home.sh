#!/bin/bash

# @raycast.schemaVersion 1
# @raycast.title 自宅のウインドウ配置を復元
# @raycast.mode compact
# @raycast.icon 🏠
# @raycast.packageName ウインドウ配置
# @raycast.description 登録済みの位置とサイズに、開いているウインドウを戻します。

exec "$(/usr/bin/dirname "$0")/../bin/window-layout" restore home
