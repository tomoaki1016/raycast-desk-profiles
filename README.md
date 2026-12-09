# Desk Profiles for Raycast

macOS で開いているウインドウの位置とサイズを、モニター情報とあわせて記録します。Raycast の無料版から、2つの配置を保存・復元できます。

## ビルドして Raycast に登録する

ビルドには Xcode Command Line Tools が必要です。リポジトリのルートで `./install.sh` を実行すると、`~/.config/raycast/window-layout/` に実行ファイルと Script Commands を配置します。ソースを変更したときも同じコマンドで更新できます。

新規セットアップでは、Raycast の **Settings → Extensions → Script Commands → Add Directories** から `~/.config/raycast/window-layout/commands` を追加します。初回実行時に権限を求められたら、macOS の「プライバシーとセキュリティ」→「アクセシビリティ」で Raycast を許可します。

## 配置 A と配置 B を使い分ける

外部モニター2台をつないでウインドウを並べます。Raycast で「ウインドウ配置」を検索し、「ウインドウ配置 A を保存」または「ウインドウ配置 B を保存」を実行してください。

次に同じモニター構成で使うときは、保存した配置の「復元」コマンドを実行します。

配置データは `~/Library/Application Support/Raycast Window Layouts/` に保存します。
