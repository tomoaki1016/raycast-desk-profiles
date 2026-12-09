# Desk Profiles for Raycast

macOS で開いているウインドウのモニター、位置、サイズを会社用と自宅用に保存します。Raycast の無料版から、接続先に対応する配置を呼び出せます。

## ビルドして Raycast に登録する

ビルドには Xcode Command Line Tools が必要です。リポジトリのルートで `./install.sh` を実行すると、`~/.config/raycast/window-layout/` に実行ファイルと Script Commands を配置します。ソースを変更したときも同じコマンドで更新できます。

新規セットアップでは、Raycast の **Settings → Extensions → Script Commands → Add Directories** から `~/.config/raycast/window-layout/commands` を追加します。初回実行時に権限を求められたら、macOS の「プライバシーとセキュリティ」→「アクセシビリティ」で Raycast を許可します。

## 会社用と自宅用の配置を保存する

外部モニター2台をつないでウインドウを並べ、Raycast で「ウインドウ配置」を検索します。接続先に合わせて「会社のウインドウ配置を保存」または「自宅のウインドウ配置を保存」を実行してください。次に同じ環境へ接続したら、対応する「復元」を実行します。

配置データは `~/Library/Application Support/Raycast Window Layouts/` に保存します。
