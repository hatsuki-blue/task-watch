# Task Watch

Windows のタスクバーに常駐する、タイマーとストップウォッチです。
残り時間や経過時間がいつもタスクバーに見えていて、その場で開始や停止ができます。

<img src="docs/task-watch.png" width="701" alt="タスクバー上の表示と操作パネル。左はタイマー（明るい配色）、右はストップウォッチ（暗い配色）">

- インストール不要。`TaskWatch.exe` 1 つだけで動きます
- Windows 10 / 11 に対応。明るい配色と暗い配色、アクセントカラーに自動で合わせます
- タスクバーのボタンを押しても、作業中のアプリへの入力は途切れません
- 動画やゲームを全画面で表示している間は、タスクバーと一緒に隠れます

## はじめかた

1. [TaskWatch.exe をダウンロード](https://github.com/hatsuki-blue/task-watch/releases/latest/download/TaskWatch.exe)して、
   好きなフォルダーに置き、ダブルクリックします。
2. 時計や通知のアイコンの左側に、タイマー（上段）とストップウォッチ（下段）が表示されます。

アプリのアイコンと重なるときは、時間の部分をドラッグして、空いている場所へ動かしてください。
モニターが複数あるときは、メインのモニターのタスクバーに表示します。

署名のない exe のため、ダウンロードするときや初めて起動するときに、警告が表示されることがあります。
「Windows によって PC が保護されました」と表示されたら、［詳細情報］→［実行］を選んでください。
Windows 11 の「スマート アプリ コントロール」がオンの PC では、起動できないことがあります。

これまでのバージョンは [Releases](https://github.com/hatsuki-blue/task-watch/releases) にあります。

## 使いかた

### タスクバー上で

| 操作 | 動き |
| --- | --- |
| ▶ / ⏸ を押す | 開始、一時停止、再開 |
| ↺ を押す | リセット |
| 旗のボタンを押す（ストップウォッチの計測中） | ラップを記録し、2 秒間ラップタイムを表示 |
| 時間を押す | 操作パネルを開く / 閉じる |
| タイマーの時間の上でホイールを回す（開始前） | 1 分ずつ増減 |
| 時間をドラッグ | 位置を変える |
| 右クリック | 設定のメニュー |

時間になると、タスクバーの表示が赤く点滅し、音と通知でお知らせします。
点滅している部分を押すと止まります（音は 1 分で自動的に止まります）。
全画面のアプリを使っているときは、Windows キーを押すとタスクバーと一緒に出てくるので、そこで止められます。

### 操作パネルで

- **タイマー**: 時間・分・秒の欄に直接入力するか、よく使う時間のボタンから選びます。
  パネルを開いてそのまま `7` `Enter` と打つと、7 分のタイマーが始まります。
  計測中は、+30秒、+1分などのボタンで延長できます。
- **ストップウォッチ**: 1/100 秒まで表示し、ラップを一覧にします。
  ［ラップをコピー］で、Excel などにそのまま貼り付けられます。

| キー | 動き |
| --- | --- |
| `Space` / `Enter` | 開始、一時停止、再開 |
| `L` | ラップを記録 |
| `Ctrl` + `Tab` | タイマーとストップウォッチの切り替え |
| `Esc` | 閉じる |

### 設定

右クリックのメニューで、次の設定を切り替えられます。

- タイマー、ストップウォッチの片方だけを表示する
- 2 段に重ねず、横に並べて大きく表示する
- 時間になったら音を鳴らす
- Windows へのサインイン時に自動で起動する

設定は `%APPDATA%\TaskWatch\settings.ini` に保存されます。
使うのをやめるときは、自動起動をオフにしてからメニューで終了し、exe とこのフォルダーを削除してください。

## ビルド

[.NET SDK](https://dotnet.microsoft.com/ja-jp/download) 10 以降が必要です。

```
dotnet build src/TaskWatch -c Release
```

`src/TaskWatch/bin/Release/net48/TaskWatch.exe` ができます。

### テスト

```
dotnet test tests/TaskWatch.Tests
```

`tests/ui-test.ps1` は、実際のタスクバー上でマウスとキーボードを動かして確かめるスクリプトです。
Explorer の再起動や配色の変更も行うので、普段使っている PC では実行しないでください。
[Actions](https://github.com/hatsuki-blue/task-watch/actions/workflows/build.yml) の［Run workflow］で手動実行すると、
Windows Server 2022、2025 と Windows 11 (ARM) の上で動き、途中の画面も保存されます。

### 配布

[Actions](https://github.com/hatsuki-blue/task-watch/actions/workflows/build.yml) の［Run workflow］で、
「配布するバージョン」に `1.0.1` のように入れて実行します。画面のテストまで行い、すべて通った exe を
[Releases](https://github.com/hatsuki-blue/task-watch/releases) に載せます。

### 構成

| フォルダー | 内容 |
| --- | --- |
| `src/TaskWatch/Core` | 計時、時間の表記、配置の計算など、画面に依存しない部分 |
| `src/TaskWatch/Shell` | タスクバー、通知領域、自動起動など、Windows との連携 |
| `src/TaskWatch/ViewModels` | 画面に出す内容 |
| `src/TaskWatch/Views` | タスクバー上の表示と操作パネル |
