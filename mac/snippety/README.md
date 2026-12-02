# Snippety Helper (macOS)

SnippetyのApp Store版を維持しながら、外部のシェルスクリプトを実行するための構成。
公式Helperの3つのスクリプトを利用し、SnippetyのApp Containerに配置する。
LaunchAgentではなくAutomatorアプリで起動し、`/bin/bash`へのFull Disk Access (FDA) は付与しない。

## Requirements

- macOS 26 (実機検証環境)
- Snippety (App Store版。初回起動済みであること)
- Homebrew: `fswatch`, `coreutils`, Python 3 (`python3`)
- Automator Application Stub (macOS標準)

## Setup

```bash
cd ~/dotfiles
bash mac/setup/setup_snippety.sh
```

既存のHelperとアプリが検証条件を満たしている場合は、そのまま利用する。
IPCファイルの初期化、再ダウンロード、再署名、実行中のHelperの再起動は行わない。
既存ファイルが不完全または想定と異なる場合は上書きせずに停止する。
新規インストール時だけ公式インストーラから生成関数を抽出して実行する。
上流のインストーラが変更されると生成に失敗する場合がある。
インストーラの内容を事前にレビューしてローカルファイルを使用することもできる。

```bash
bash mac/setup/setup_snippety.sh --installer /path/to/reviewed-installer.sh
```

初回起動前に、旧Helperのプロセスが残っていないことを確認する。

```bash
pgrep -fl 'snippety-helper|processor.sh|fswatch'
open /Applications/SnippetyHelper.app
```

通常実行ではログイン項目の確認を促すプロンプトを表示する。Enter (Y) でシステム設定の該当画面を開く。
システム設定 > 一般 > ログイン項目と機能拡張 > ログイン時に開く、に
`/Applications/SnippetyHelper.app`がなければ追加する。既に登録済みなら確認のみでよい。
通常実行では登録状態を自動判定せず、再実行時にも確認を促す。非対話環境ではメッセージのみ表示する。
設定画面への直接リンクが動作しない場合は手動で開く。

```bash
# System Events経由で自動登録し、登録結果を表示する
bash mac/setup/setup_snippety.sh --register-login

# 確認プロンプトを省略する
bash mac/setup/setup_snippety.sh --skip-login-prompt
```

`--register-login`ではSystem EventsへのAutomation権限やログイン項目登録の確認が必要になる場合がある。
macOS 26でログイン項目への登録とGUI上での登録状態を確認済み。
通常実行時の確認プロンプトと設定画面への遷移も確認済み。
新版の--register-loginによる登録結果の表示、およびmacOS再起動後の
自動起動については未検証。失敗した場合はGUIで登録する。

## Layout

```text
~/Library/Containers/pl.wojciechkulik.Snippety/Data/.snippety-helper/
    bin/snippety-helper.sh
    bin/processor.sh
    bin/runner.sh
    data/input
    data/output (実行時)
/Applications/SnippetyHelper.app
```

`document.wflow`のみをGit管理し、Apple純正のStubはセットアップ時に
`/System/Library/CoreServices/Automator Application Stub.app`から`cp -RX`でコピーする。
`ditto`によるコピーは実機でOperation not permittedとなった。
Bundle IDは`com.apple.automator.SnippetyHelper`、署名はAd hoc。
この生成方法はAppleが公開している正式なAutomator生成APIではない。
macOSのアップデートで動作しなくなる可能性がある。

## Permissions

- SnippetyHelper.app起動時：他アプリのデータへのアクセスを許可する。
- Chrome URL取得時：SnippetyHelper.appからGoogle Chrome.appへのAutomationを許可する。
- App Containerへの許可はHelperプロセスの終了時に失効するため、ログイン後などHelperを再起動すると許可が再要求される。
- `/bin/bash`および自作HelperにFDAは付与しない。SIP等の無効化、sudo実行も不要。
- macOS 27.3以降の権限管理の改善については移行時に再評価する（現環境では未検証）。

Helperは任意のシェルコマンドをユーザー権限で実行するため、信頼できるSnippetとスクリプトだけを使う。
Containerの配置変更は、Helperへのアクセスを許可した他アプリからのIPCの改変を防ぐ完全な認証機構ではない。

## Snippet examples

Snippety内での`$HOME`はApp ContainerのDataを指す。
直接実行すると `bad interpreter: Operation not permitted` が発生したため、`/bin/bash`を明示する。

```text
{@script|None|/bin/bash "$HOME/.snippety-helper/bin/runner.sh" "echo OK"|YES@}
```

HackMDのURL取得（Helper側の`$HOME`は通常のユーザーホーム）：

```text
{@script|None|/bin/bash "$HOME/.snippety-helper/bin/runner.sh" '/bin/bash "$HOME/dotfiles/mac/snippety/scripts/get_hackmd_url.sh"'|YES@}
```

テンプレート全体：

```text
# {@text|TITLE@}
- [{@text|TITLE@}]({@script|None|/bin/bash "$HOME/.snippety-helper/bin/runner.sh" '/bin/bash "$HOME/dotfiles/mac/snippety/scripts/get_hackmd_url.sh"'|YES@})
### Links
### TODO
***

# {@text|TITLE@}
{@key|⌃⌥E|0.2|1@}{@cursor@}
```

## Performance

| Target | Upstream | Local |
|---|---|---|
| fswatch | `fswatch -o` | `fswatch -o --latency 0.1 --no-defer` |
| runner poll | `sleep 0.20` | `sleep 0.05` |
| runner iterations | `TIMEOUT*5` | `TIMEOUT*20` |

ポーリングの待機時間の短縮に合わせて反復回数を4倍にして、名目上のタイムアウト時間を維持する。

## Start / stop / status

```bash
# Status
pgrep -fl 'SnippetyHelper|snippety-helper|processor.sh|fswatch'

# Stop (do not target Snippety's built-in login item)
pkill -TERM -f '/Applications/SnippetyHelper\.app/Contents/MacOS/'
pkill -TERM -f '/Containers/pl\.wojciechkulik\.Snippety/Data/\.snippety-helper/'

# Check that no old watcher or processor remains before restarting.
pgrep -fl 'snippety-helper|processor.sh|fswatch'

# Start
open /Applications/SnippetyHelper.app
```

`pkill`直後にfswatchが残る場合は、少し待って再確認する。残り続ける場合はPIDとコマンドを確認し、該当するHelperのプロセスのみ`kill -TERM PID`で停止する。
異なる構成のHelperを同時起動しない。
古いLaunchAgent (`app.snippety.helper`) はセットアップ時に停止してplistを`.disabled`へ退避する。
Snippety自身の内蔵LoginItemは対象外。

## GUI fallback (Container)

Stubからの生成が失敗する場合、Automatorで「アプリケーション」を作成し、「シェルスクリプトを実行」を追加する。
シェルは`/bin/bash`、入力はstdin。以下を設定し、`/Applications/SnippetyHelper.app`として保存する。
既存のアプリを上書きする必要がある場合は、停止・退避してから行う。

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

HELPER_DIR="$HOME/Library/Containers/pl.wojciechkulik.Snippety/Data/.snippety-helper"

"$HELPER_DIR/bin/snippety-helper.sh"
```

## Rollback (Downloads + Automator)

Containerへのアクセス許可を毎回行うことを避けたい場合の代替構成。
Downloadsへの許可が再起動後も維持されるかは未検証。

1. Container版を停止し、旧プロセスが残っていないことを確認する。ログイン項目からContainer版を外す。
2. `~/Downloads/.snippety-helper`が残っているなら再利用する。存在しない場合は[公式インストール手順](https://snippety.app/help/macos/snippety-helper/)で復元する。インストーラは実行前に内容を確認する。sudoやLaunchAgentは使用しない。インストーラが自動起動した場合は停止してからパッチを適用する。
3. `bin/snippety-helper.sh`と`bin/runner.sh`の3箇所に上記の高速化パッチを適用する。既に適用されていれば変更不要。
4. Automatorで別のアプリ（例：`SnippetyHelperDownloads.app`）を作り、次のシェルスクリプトを設定する。起動時にDownloadsアクセスを許可する。

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

"$HOME/Downloads/.snippety-helper/bin/snippety-helper.sh"
```

5. SnippetをDownloads用に切り替える。`<USERNAME>`を実際のユーザー名で置換する。

```text
{@script|None|/Users/<USERNAME>/Downloads/.snippety-helper/bin/runner.sh "echo OK"|YES@}
{@script|None|/Users/<USERNAME>/Downloads/.snippety-helper/bin/runner.sh '/bin/bash "$HOME/dotfiles/mac/snippety/scripts/get_hackmd_url.sh"'|YES@}
```

6. ChromeへのAutomationを許可し、動作を確認する。必要に応じてDownloads版のみをログイン項目に登録する。

Container版に戻すときは逆の順序で切り替える。旧LaunchAgentを復活させる必要はない。

## Maintenance

- 公式の`update.sh`をこの独自構成にそのまま適用しない。上流との差分とパッチを確認してから、Helperを停止した状態で手動更新する。
- 新規インストールが途中で失敗し、不完全なHelperディレクトリが残った場合は、ログと内容を確認して退避し、再実行する。セットアップスクリプトは既存ファイルを自動削除しない。
- Testアプリや旧Downloads版は正式運用を確認した後、必要なバックアップを確保してから整理する。

## Upstream feedback

- fswatchの低遅延設定とrunnerポーリング間隔を改善または設定可能にする。
- Downloads以外の永続的な配置先をサポートする。
- 同一Teamで署名された専用HelperやApp Group等により、FDAを必要としないIPCを検討する。
- 非対話型インストール、明示的な起動・停止・状態確認、更新方法を提供する。

## References

- https://snippety.app/help/macos/snippety-helper/
- https://developer.apple.com/videos/play/wwdc2023/10053/ (App data protection)

## Automated Backup

- CLI: `/usr/local/bin/snippety`
- Setup: `mac/setup/setup_snippety_backup.sh`
- Script: `mac/snippety/backup.sh`
- LaunchAgent: `com.skyline.snippety.backup`
- Backup directory: `~/.local/state/dotfiles/snippety/backups/`
- Format: `YYYY-MM-DD.json`
- Interval: Check hourly and export once per day
- Retention: Unlimited
- Permissions: Directory 700 / File 600
- Validation: JSON syntax check and atomic replacement
- Full Disk Access: Not required in the tested environment

### Manual Backup

```bash
~/dotfiles/mac/snippety/backup.sh --force
```

### Logs

- `~/.local/state/dotfiles/snippety/backup.log`
- `~/.local/state/dotfiles/snippety/backup-error.log`

Backup files may contain sensitive data and must not be committed
to the public dotfiles repository.

## Menu Bar

AutomatorでHelperを常時実行するため、ScriptMonitorの進捗アイコンがメニューバーに表示される。

非表示にする場合は、システム設定 > メニューバー > ScriptMonitorをOFFにする。

非表示にしてもHelperの動作には影響しない。
macOS 26.7.3で動作確認済み。
