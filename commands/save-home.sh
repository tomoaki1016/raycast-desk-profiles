#!/bin/bash

# @raycast.schemaVersion 1
# @raycast.title 自宅のウインドウ配置を保存
# @raycast.mode compact
# @raycast.icon 🏠
# @raycast.packageName ウインドウ配置
# @raycast.description 開いているウインドウの位置とサイズを登録します。既存の配置がある場合は更新します。

exec "$(/usr/bin/dirname "$0")/../bin/window-layout" save home
