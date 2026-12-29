# KInstaller

[Klassic](https://github.com/klassic/klassic) で作った Windows x64 向けの GUI インストーラーです。アプリ本体と必要なファイル、アンインストーラーを 1 本の `-Setup.exe` にまとめます。利用者の PC に Klassic や PowerShell の実行環境を用意する必要はありません。

![Hello Klassic のセットアップ画面](docs/setup.png)

[ダークモード](docs/setup-dark.png) ・ [インストール中](docs/progress.png) ・ [完了](docs/complete.png)

## アプリをインストールする

1. 配布元から受け取った `-Setup.exe` を開き、アプリ名とバージョンを確認します。
2. 保存先を変えたい場合は「変更」を押します。キーボードでは Alt+B でフォルダー選択を開けます。デスクトップからも開きたい場合は、ショートカットの項目にチェックを入れます。
3. **「インストール」** を押します。完了後は「起動する」を押すか、スタート メニューからアプリを開けます。

既定のインストール先は `%LOCALAPPDATA%\Programs\<アプリID>` です。現在のユーザーだけが対象で、通常は管理者権限が不要です。別の場所を選ぶと、その下にアプリ専用のフォルダーを作ります。空き容量と必要な容量は画面で確認できます。

### 更新・修復・削除

| 目的 | 操作 |
| --- | --- |
| 別のバージョンに切り替える | アプリを終了し、新しいセットアップを開きます。変更前後のバージョンを確認し、「バージョン変更」を押します。旧版への変更もできます。 |
| 配布ファイルを元に戻す | 同じバージョンのセットアップで「再インストール」を押します。欠けているファイルも復元します。 |
| アプリを削除する | Windows の「設定」→「アプリ」→「インストールされているアプリ」で対象を選ぶか、インストール先の `Uninstall.exe` を開きます。 |

インストール後に追加したファイルや、内容を変更した配布ファイルはアンインストール後も残ります。更新時に変更済みのファイルが見つかると処理を中止します。残したいファイルを別の場所に移してから、やり直してください。

## 開発者向けのビルド手順

Windows x64 と [Klassic 0.14.0 の Windows 版](https://github.com/klassic/klassic/releases/download/v0.14.0/klassic-v0.14.0-x86_64-pc-windows-msvc.zip) で動作を確認しています。リポジトリのルートで PowerShell を開き、コンパイラーを指定します。`klassic.exe` が PATH にある場合は、1 行目を省略できます。

```powershell
$env:KLASSIC_EXE = 'C:\Tools\Klassic\klassic.exe'
.\build.ps1
```

引数を省略すると、[サンプルアプリ](examples/hello.kl) のセットアップが `build\HelloKlassic-Setup.exe` にできます。コンパイラーは `-Compiler`、環境変数 `KLASSIC_EXE`、隣のディレクトリの `klassic\target\release\klassic.exe`、PATH の順に探します。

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

## 仕組みと制限

- GUI、ファイル操作、ショートカット作成、Windows への登録と削除は [Klassic のソース](src) にあります。PowerShell はビルド時に一時フォルダーとファイル一覧を用意し、Klassic の `Dir#embedded` と `FileInput#embedded` で配布物を組み込みます。ビルドには `build.ps1` を使います。
- インストール先の `.kinstaller` にファイルごとの SHA-256 を記録し、一覧自体のハッシュとアプリ情報を現在のユーザーのレジストリに保存します。セットアップは未署名です。ハッシュは変更の検出に使い、配布元の本人確認には使えません。
- 初回は新しいフォルダーか空のフォルダーを選びます。UNC パスやリンクを経由する場所は対象外です。1 ファイルの上限は 512 MiB で、配布ファイル全体をメモリに読み込みます。
- 処理中のキャンセルと通常のエラーでは、ファイルの変更を取り消します。強制終了や停電の後の自動復旧には対応していません。インストール先に `.rollback-…` が残っている場合は、旧版のファイルが元の相対パスで入っています。
- 実行中のアンインストーラーは、同じドライブにあるユーザーの一時フォルダーに `KInstaller-<UUID>.tmp` として移します。別ドライブなどで移動できない場合は、終了後に残った `Uninstall.exe` を削除するよう表示します。
- Windows Installer の MSI 形式、全ユーザー向けインストール、無人インストールには対応していません。

画面設計では [Microsoft のセットアップ指針](https://learn.microsoft.com/en-us/windows/win32/uxguide/exper-setup)、[Windows のダイアログ](https://learn.microsoft.com/en-us/windows/apps/develop/ui/controls/dialogs-and-flyouts/dialogs)、[WiX の標準ダイアログ](https://docs.firegiant.com/wix/tools/wixext/wixui/) を参考にしました。設定を最初の画面にまとめ、進行中は現在の作業と進捗を表示します。

## テスト

```powershell
.\test.ps1
```

テストは一意な名前のアプリを現在のユーザーに登録し、終了時にテスト用の登録とファイルを削除します。GUI テストではキャンセル、インストール、完了画面からの起動、使用中のファイルによる失敗と復元、再インストール、削除、ユーザーファイルの保持を確認します。デスクトップを使えない環境では `-SkipGui` で GUI テストを省けます。

画面だけを確認する場合は、PowerShell 7 で `.\tools\preview.ps1 -State all` を実行します。アプリをインストールせず、セットアップの各画面を `build\preview` に PNG で保存します。README の画像はこの方法で撮影したもので、フォルダー名やディスク容量、進捗はテスト用の値です。

Klassic への機能提案は [フォルダー選択の初期位置](https://github.com/klassic/klassic/issues/981)、[既知のフォルダーと空き容量](https://github.com/klassic/klassic/issues/982)、[Windows ショートカットの作成と確認](https://github.com/klassic/klassic/issues/983)、[ウィンドウのサイズ変更と最大化の制御](https://github.com/klassic/klassic/issues/990) です。
