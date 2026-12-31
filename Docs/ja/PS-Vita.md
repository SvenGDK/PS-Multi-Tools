<!-- This guide comes from Translations/Guides/ja.po. Change its texts there, see Docs/Translations.md. -->

# PS Vita

## ライブラリ

アプリのフォルダー（例: `PCSB00360`）またはパッケージが入ったフォルダーを追加します。カバー画像はカバー画像のリポジトリから、背景と音楽はバックアップゲームから取得します。

大きなボタンを押すと、エミュレーターVita3Kでゲームをプレイできます。プログラムは、**エミュレーター**ページで変更できます。

## ツール

### PS Vitaパッケージ展開

プログラムpkg2zipでパッケージを展開します。Vitaのゲームを使うには、そのzRIFキーが必要です。キーは自分で入力します。PS Multi Toolsはキーを検索しません。PSPゲーム、PS1ゲーム、テーマのパッケージには、キーは不要です。

### PFSコンテンツを復号

プログラムpsvpfsparserで、ゲームフォルダー内の保護されたファイルを復号します。フォルダーには`sce_pfs`が必要です。ゲームのzRIFキーを入力してください。NoNpDrmで作成したダンプの場合も同様です。キーなしで復号できるのは、専用のキーファイル（`sealedkey`）が入ったフォルダーだけです。

psvpfsparserは、ファイルに応じたキーをサービス`cma.henkaku.xyz`に問い合わせます。このサービスは第三者のもので、利用できないことがあります。psvpfsparserは、WindowsとLinuxで動作します。

### リソースファイル（RCO）

RCOファイルの画像、サウンド、テキストを表示、保存します。[PS5](PS5.md#リソースファイルrco)を参照してください。
