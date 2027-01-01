<div align="center">
<img src="docs/icon.png" width="112" alt="MIC-D Studio">

# MIC-D Studio

**Live microscopy on Apple silicon with the Olympus MIC-D**

**[Mac版をダウンロード / Download for Mac · 0.6.3 beta (ZIP)](https://github.com/kameluke/MIC-D-Studio/releases/download/v0.6.3/MIC-D-Studio-0.6.3.zip)**

[Release notes](https://github.com/kameluke/MIC-D-Studio/releases/tag/v0.6.3) · [日本語ガイド](docs/guide.ja.md) · [Report compatibility](https://github.com/kameluke/MIC-D-Studio/issues/new/choose)

Apple silicon · macOS 26+ · Japanese interface · GPL-2.0-or-later
</div>

Connect the Olympus MIC-D over USB to view and record specimens. The app controls the OV511+ directly through IOUSBHost. No separate Olympus driver, virtual machine or runtime is required. This independent project is unaffiliated with Olympus.

![MIC-D Studioの静止画タブと実機で撮影した花模様の拡大像](docs/preview.png)

*MIC-Dで撮影した640 × 480の画像を表示した操作画面です。*  
*Interface preview with a previously captured 640 × 480 MIC-D image.*

## Installation

### 日本語で始める

1. [MIC-D-Studio-0.6.3.zip](https://github.com/kameluke/MIC-D-Studio/releases/download/v0.6.3/MIC-D-Studio-0.6.3.zip) を展開し、`MIC-D-Studio-0.6.3.app` を「アプリケーション」に移します。Xcodeは不要です。GitHubの「Code → Download ZIP」はソースコード用です。
2. MIC-DをUSB接続します。同じUSB IDの別のカメラは外し、旧版での観察は停止してください。
3. アプリを開き「観察開始」をクリックします。ピント合わせには320 × 240、細部を撮るには640 × 480が便利です。

**配布版はApple Silicon搭載MacのmacOS 26以降向けです。** 実機確認は1台です。ベータ版はローカル署名のみでApple未公証のため、初回起動時にブロックされる場合があります。[Appleの案内](https://support.apple.com/ja-jp/102445)をご確認ください。組織のセキュリティ設定は変更しないでください。

[撮影・スケールバー校正・制限事項](docs/guide.ja.md) · [動作報告・不具合](https://github.com/kameluke/MIC-D-Studio/issues/new/choose)

### 初回起動時にブロックされた場合 / First launch

開発元を確認できない場合は、入手元とZIPのハッシュを確認してください。信頼できる場合に限り、一度起動を試した後、Appleの案内に沿って「システム設定」→「プライバシーとセキュリティ」→「このまま開く」を使えます。

**ターミナルでの照合** — ダウンロードフォルダにある元のZIPが対象です。次の結果を下のSHA-256と照合します。

```sh
shasum -a 256 "$HOME/Downloads/MIC-D-Studio-0.6.3.zip"
```

`da50ff262e1140175b193b01b726984b0f71737a3fada5a8988c93bda0754ff1`

**任意の代替手順** — このリリースのZIPと一致し、配布元を信頼でき、未公証による警告のみの場合に限ります。次のコマンドは対象アプリから隔離属性を削除し、ダウンロード時の保護を回避します。安全性を保証する操作ではありません。破損やマルウェアの警告、ハッシュ不一致、管理者による制限がある場合は実行しないでください。

Only use the optional command below if you trust this release, verified the ZIP above and the only issue is an unidentified developer or missing notarization. It removes the quarantine attribute from this app. Never use it for malware or damage warnings, a checksum mismatch or to override organizational policy.

```sh
xattr -d com.apple.quarantine "/Applications/MIC-D-Studio-0.6.3.app"
```

### First use

[Download the app ZIP](https://github.com/kameluke/MIC-D-Studio/releases/download/v0.6.3/MIC-D-Studio-0.6.3.zip), extract it, move the app to Applications and connect one MIC-D. Xcode is only needed to build from source. Quit any other app using the device. Open the app and click **観察開始**. Stop observation before changing resolution. If the connection drops, reconnect and click **接続確認**.

The published beta is ad hoc signed and has no Apple notarization. macOS may block it. Review [Apple’s guidance](https://support.apple.com/102445) or inspect and build the source locally. Keep system protections enabled.

| Control | What it does |
| --- | --- |
| 静止画 | Save 8-bit RGB PNG or TIFF |
| 動画 | Record silent MP4 |
| 間隔撮影 | Save sequential PNGs and a CSV with elapsed times |
| 自動調整 / 連続AUTO | Apply image correction once or continuously |
| シャッター | Set automatic exposure or a manual target. Displayed times are estimates. |

On one MIC-D (USB 05A9:A511) with macOS 26.7.1 we observed about 5 fps at 320 × 240 and 1.5 fps at 640 × 480. Other revisions are unverified. Frame arrival limits the capture interval. This app does not register a system webcam.

## Scale bars

Enable **距離を測る**, drag across a known distance on a stage micrometer, enter its length in µm and click **校正**. Check **スケールバーを付けて保存** before saving or recording. Uncheck it to keep a separate clean image. Adjustments affect exports. Recalibrate after changing zoom or resolution. The app cannot detect optical zoom changes. Validate against a known standard before quantitative use.

## Build

On an Apple silicon Mac with Xcode and the macOS SDK, run these commands from the repository root.

```sh
sh build.sh
open build/MIC-D-Studio-0.6.3.app
```

The build runs a synthetic YUV-to-PNG test without USB hardware. The application uses Objective-C, AppKit, IOUSBHost and AVFoundation. Swift generates the icon when Microscope.png is available.

## License and credits

[GPL-2.0-or-later](LICENSE) · [Notices](NOTICE). USB register and packet handling draws on [Linux gspca ov519.c](https://github.com/torvalds/linux/blob/master/drivers/media/usb/gspca/ov519.c). No proprietary Olympus driver is included. The app icon was created with generative AI.

If MIC-D Studio helped you reuse a microscope, [share a compatibility report](https://github.com/kameluke/MIC-D-Studio/issues/new/choose) or support development on [Ko-fi](https://ko-fi.com/R5R01LNAG4) or [Buy Me a Coffee](https://www.buymeacoffee.com/takeshikamel).
