# KInstaller 0.2.0

[Klassic](https://github.com/klassic/klassic) で作った Windows x64 向けの GUI インストーラーです。アプリ本体と必要なファイル、アンインストーラーを 1 本の `-Setup.exe` にまとめます。利用者の PC に Klassic や PowerShell の実行環境を用意する必要はありません。

![Hello Klassic のセットアップ画面](docs/setup.png)

[ダークモード](docs/setup-dark.png) ・ [インストール中](docs/progress.png) ・ [完了](docs/complete.png) ・ [修復と削除](docs/repair.png) ・ [使用許諾](docs/terms.png)

[ダウンロード](https://github.com/klassic/kinstaller/releases/latest) ・ [今回の改善点と残る課題](docs/review-0.2.md)

## アプリをインストールする

1. 配布元から受け取った `-Setup.exe` を開き、アプリ名とバージョンを確認します。
2. 保存先を変えたい場合は「変更」を押します。キーボードでは Alt+B でフォルダー選択を開けます。デスクトップからも開きたい場合は、ショートカットの項目にチェックを入れます。
3. **「インストール」** を押します。使用許諾が表示された場合は、内容を読み、同意できる場合だけ進んでください。完了後は「起動する」を押すか、スタート メニューからアプリを開けます。

既定のインストール先は `%LOCALAPPDATA%\Programs\<アプリID>` です。現在のユーザーだけが対象で、通常は管理者権限が不要です。別の場所を選ぶと、その下にアプリ専用のフォルダーを作ります。空き容量と必要な容量は画面で確認できます。

### 更新・修復・削除

| 目的 | 操作 |
| --- | --- |
| [更新する](docs/upgrade.png) | アプリを終了し、新しいセットアップで変更前後のバージョンを確認して「更新」を押します。 |
| [旧版に戻す](docs/downgrade.png) | データをバックアップしてから古いセットアップを開きます。旧版や順序を判定できない版への変更には追加の確認が必要です。 |
| 配布ファイルを元に戻す | 同じバージョンのセットアップで「修復」を押します。欠けているファイルも復元します。 |
| アプリを削除する | 同じ版のセットアップで「アンインストール…」を選べます。Windows の「設定」→「アプリ」→「インストールされているアプリ」で対象を選ぶか、インストール先の `Uninstall.exe` を開きます。 |

削除後に既定のフォルダーが空にならなかった場合、次のセットアップ画面では別の保存先を提案します。インストール後に追加したファイルや、内容を変更した配布ファイルはアンインストール後も残ります。更新時に変更済みのファイルが見つかると処理を中止します。残したいファイルを別の場所に移してから、やり直してください。

## 開発者向けのビルド手順

Windows x64 で PowerShell 7 を開き、リポジトリのルートで次のコマンドを実行します。初回は [公式リリース](https://github.com/klassic/klassic/releases/tag/v0.17.0) から Klassic 0.17.0 を自動でダウンロードするため、インターネット接続が必要です。

```powershell
.\build.ps1
```

引数を省略すると、[サンプルアプリ](examples/hello.kl) のセットアップが `build\HelloKlassic-Setup.exe` にできます。

ビルド、テスト、プレビュー、CI は [共通スクリプト](tools/resolve-klassic.ps1) を使います。ZIP の SHA-256 を照合してから展開し、`build\toolchains\klassic-0.17.0\` に保存します。次回からは毎回 EXE の SHA-256 を確認し、オフラインでも再利用できます。隣のリポジトリや PATH は検索しません。

公式版を別途用意した場合は `-Compiler` または環境変数 `KLASSIC_EXE` に EXE のパスを指定できます。引数が優先され、同じ公式版とハッシュが一致する場合のみ使用します。検証に失敗したら指定を確認してください。キャッシュが破損した場合は該当バージョンのフォルダーを退避して再実行すると、公式版を再取得します。

### 手元のアプリを配布する

Klassic でビルドした実行ファイルを配布専用のフォルダーに置きます。たとえば `dist\Notes.exe` と `dist\help\使い方.txt` をまとめて配布するには、次のように指定します。

```powershell
.\build.ps1 `
  -SourceDir .\dist `
  -Entry Notes.exe `
  -AppId org.example.notes `
  -Name "メモ帳" `
  -Publisher "Example" `
  -Version 1.2.0 `
  -Output .\build\Notes-Setup.exe
```

配布するのは `Notes-Setup.exe` だけです。入力フォルダーの全ファイルが入るため、開発用の設定や個人データは配布フォルダーに置かないでください。

- **`-AppId`** は更新時にも同じ値を使います。先頭を英数字とし、ASCII の英数字と `.`、`_`、`-` を合わせて 60 文字まで使用できます。Windows の予約名と末尾のピリオドは使えません。
- **`-Entry`** には配布フォルダー直下の EXE のファイル名を、大文字・小文字も含めて正確に指定します。
- **`-Name`** は画面とショートカットに使います。同名の別のショートカットは上書きしません。`-Output` の既定値は `build\<アプリID>-Setup.exe` です。

入力に隠しファイル、システムファイル、ドットで始まる名前、リンク、ジャンクション、`Uninstall.exe` があるとビルドを中止します。空のディレクトリは含みません。配布フォルダーに `LICENSE-Klassic.txt` がなければ、[Klassic のライセンス](LICENSE-Klassic.txt) を追加します。

### 設定を保存する

[設定例](examples/setup.json) を配布フォルダー `dist` の隣にコピーし、製品情報を書き換えて `.\build.ps1 -Config .\setup.json` を実行します。JSON 内の相対パスは設定ファイルの場所が基準です。引数で指定した値を優先します。ビルドの最後に出力ファイルの SHA-256 を表示します。

- `LicenseFile` または `-LicenseFile` に UTF-8 のテキスト（最大 256 KiB）を指定すると、導入・修復・更新の前に使用許諾を表示します。アプリと一緒に `License-Agreement.txt` として保存します。
- `IconFile` または `-IconFile` にはセットアップとアンインストーラーのアイコン用に正方形の PNG または ICO を指定できます。
- `Version` は `1.9`、`1.10` のように数字をピリオドで区切ると順序を判定できます。

### 無人実行

引数なしで GUI が開き、`/?` で使い方を表示します。PowerShell で終了コードを取得する例です。

```powershell
$p = Start-Process .\Notes-Setup.exe -ArgumentList '/quiet /log install.log' -Wait -PassThru
$p.ExitCode
```

| 引数 | 動作 |
| --- | --- |
| `/quiet` | 既定の場所に導入します。導入済みなら現在の場所で更新または修復します。旧版や順序不明の別の版への変更は拒否します。 |
| `/quiet /repair` | 登録済みの版と表記が一致する場合だけ修復します。 |
| `/quiet /uninstall` | 同じ版のセットアップから削除します。インストール先の `Uninstall.exe` は `/quiet` だけで削除します。 |
| `/desktop` | デスクトップにも追加します。更新時は以前の選択を引き継ぎます。 |
| `/acceptlicense` | 使用許諾を確認して同意した場合に付けます。契約書付きの導入・更新・修復では必須です。 |
| `/log <新規ファイル.log>` | 進捗と結果を UTF-8 で記録します。既存ファイルは上書きしません。ログにはインストール先が含まれます。 |

終了コードは成功が `0`、引数の誤りや同意不足が `87`、処理失敗が `1603`、未導入が `1605`、ログ作成失敗が `1622`、版の不一致が `1638` です。

## 仕組みと制限

- GUI、ファイル操作、ショートカット作成、Windows への登録と削除は [Klassic のソース](src) にあります。PowerShell はビルド時に一時フォルダーとファイル一覧を用意し、Klassic の `Dir#embedded` と `FileInput#embedded` で配布物を組み込みます。ビルドには `build.ps1` を使います。
- インストール先の `.kinstaller` にファイルごとの SHA-256 を記録し、一覧自体のハッシュとアプリ情報を現在のユーザーのレジストリに保存します。セットアップは未署名です。ハッシュは変更の検出に使い、配布元の本人確認には使えません。
- 初回は新しいフォルダーか空のフォルダーを選びます。UNC パスやリンクを経由する場所は対象外です。1 ファイルの上限は 512 MiB で、配布ファイル全体をメモリに読み込みます。
- 処理中のキャンセルと通常のエラーでは、ファイルの変更を取り消します。強制終了や停電の後の自動復旧には対応していません。インストール先に `.rollback-…` が残っている場合は、旧版のファイルが元の相対パスで入っています。
- 実行中のアンインストーラーは、同じドライブにあるユーザーの一時フォルダーに `KInstaller-<UUID>.tmp` として移します。別ドライブなどで移動できない場合は、終了後に残った `Uninstall.exe` を削除するよう表示します。
- Windows Installer の MSI 形式、全ユーザー向けインストールには対応していません。

画面設計では [Microsoft のセットアップ指針](https://learn.microsoft.com/en-us/windows/win32/uxguide/exper-setup)、[Windows のダイアログ](https://learn.microsoft.com/en-us/windows/apps/develop/ui/controls/dialogs-and-flyouts/dialogs)、[WiX の標準ダイアログ](https://docs.firegiant.com/wix/tools/wixext/wixui/) を参考にしました。設定を最初の画面にまとめ、進行中は現在の作業と進捗を表示します。

## テスト

```powershell
.\test.ps1
```

テストは一意な名前のアプリを現在のユーザーに登録し、終了時にテスト用の登録とファイルを削除します。GUI テストではキャンセル、インストール、完了画面からの起動、使用中のファイルによる失敗と復元、修復、削除と再導入、ユーザーファイルの保持を確認します。デスクトップを使えない環境では `-SkipGui` で GUI テストを省けます。

画面だけを確認する場合は、PowerShell 7 で `.\tools\preview.ps1 -State all` を実行します。アプリをインストールせず、セットアップの各画面を `build\preview` に PNG で保存します。README の画像はこの方法で撮影したもので、フォルダー名やディスク容量、進捗はテスト用の値です。

Klassic 0.17.0 ではフォルダー選択の初期位置とウィンドウのサイズ固定に標準 API を使います。[EXE の製品情報](https://github.com/klassic/klassic/issues/1037) を追加提案しました。以前の提案は [フォルダー選択の初期位置](https://github.com/klassic/klassic/issues/981)、[既知のフォルダーと空き容量](https://github.com/klassic/klassic/issues/982)、[Windows ショートカットの作成と確認](https://github.com/klassic/klassic/issues/983)、[ウィンドウのサイズ変更と最大化の制御](https://github.com/klassic/klassic/issues/990) です。
