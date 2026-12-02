# MotoLink Talk — バイクツーリング向け 自動再接続インカム通話アプリ

山間部・トンネル・弱電界エリアで回線が切れても、**スマホを操作せずに完全自動で通話に再参加**できる、iPhone / Android 対応のツーリンググループ通話アプリ（＋軽量 WebRTC シグナリングサーバー）です。

> **なぜ LINE ではなく専用アプリなのか？**
> iOS のサンドボックス制限および LINE の仕様上、外部アプリから「LINE通話が切れたのを検知して自動で再参加ボタンを押す」操作は OS 側で禁止されています。専用通話アプリとして作ることで、**圏外監視・画面オフ時のバックグラウンド維持・Bluetoothインカムへの自動音声復帰・TTS音声案内**まで一気通貫で実現できます。

---

## 主な特徴

1. **圏外からの完全自動再接続（無制限リトライ）**
   - `connectivity_plus` による電波復帰の即時検知（トンネルを抜けた瞬間に即リトライ）
   - WebSocket 5秒ハートビート + 指数バックオフ（1s → 2s → 4s → ... 最大12s）
   - サーバー側で同一 `peerId` の古いソケットを自動置換（ゴースト重複なし）
   - WebRTC Perfect Negotiation + ICE Restart + Opus FEC/DTX（32kbps 低帯域最適化）

2. **Bluetooth インカム対応＆バックグラウンド維持**
   - **Android**: `TouringCallService`（Foreground Service `microphone|mediaPlayback` + Partial WakeLock + WifiLock + `AudioManager` Bluetooth SCO/Communication ルーティング）により、ポケットやタンクバッグに画面オフで入れても通信を維持します。
   - **iOS**: `AVAudioSession`（`.playAndRecord`, `.voiceChat`, `.allowBluetooth`, `.allowBluetoothA2DP`）+ `UIBackgroundModes`（`audio`, `voip`）を設定済み。

3. **音声アナウンス（日本語 TTS）**
   - 運転中に画面を見なくても、インカムへ直接状況をアナウンスします。
   - 例：「圏外になりました。電波が戻り次第、自動で再接続します」「回線が復帰し、通話に再接続しました」「〇〇さんが参加しました」

4. **グローブ対応の大型UI**
   - 高コントラストのダークコックピット画面
   - **常時通話（ワンタップミュート）** と **PTT（長押し送信トランシーバー）** を即切替
   - 誤操作による通話終了を防ぐ大型確認ダイアログ

5. **アカウント登録不要 ＆ QRコード招待対応**
   - ライダー名とルームコード（例: `HAKONE1`）を決めるだけ。連絡先を交換していない相手とも、**招待QRを表示 → カメラで読み取るだけ**で即合流できます（アプリ未導入の相手も標準カメラでブラウザ版へ直行可能）。

---

## ディレクトリ構成

```text
moto_talk/
├── server/          # Node.js 軽量 WebRTC シグナリング & ICE 設定サーバー (+ Docker / coturn)
└── mobile/          # Flutter 製 iOS / Android アプリ
```

---

## 1. シグナリングサーバーの起動・デプロイ (`server/`)

### ローカル起動（Node.js 20+）

```bash
cd server
npm install
npm test
npm start
```

デフォルトではポート `8080` で起動します。
- ヘルスチェック: `GET /health`
- ICE (STUN/TURN) 設定: `GET /ice-config`
- 緊急用ブラウザ参加ページ: `GET /join`（アプリ版と同じルームへ参加可能）
- WebSocket シグナリング: `ws://<host>:8080`

### 無料クラウドへのデプロイ（Render / Docker）

- **Render（無料枠）**: ルートの `render.yaml` を使ってそのままデプロイできます。
- **VPS / 自宅サーバー**: `server/Dockerfile` / `server/docker-compose.yml` を利用できます。

> **キャリア回線（4G/5G）同士でP2Pが繋がりにくい場合**
> モバイル回線の対称型NAT越えのため、`server/docker-compose.yml` 内の `coturn` 設定（または無料の TURN サービス）を有効にし、`TURN_URLS`, `TURN_USERNAME`, `TURN_CREDENTIAL` 環境変数を設定してください。アプリ側は `/ice-config` から自動で読み取ります。

---

## 2. アプリの自動ビルド・完全無料配布（GitHub Actions ＋ SideStore）

`.github/workflows/build-release.yml` により、**Mac を持っていなくても** GitHub（Publicリポジトリ推奨・無料）へ push するだけで以下を自動生成して GitHub Releases に公開します：

- `MotoLinkTalk.apk`（Android 配布用・期限なし無料）
- `MotoLinkTalk.ipa`（iPhone SideStore 用・未署名 IPA）
- `source.json`（SideStore オンライン配布・更新用ソース）

- **友人・一般ライダー向け（図解付きマニュアル）**: [docs/FRIEND_GUIDE.md](docs/FRIEND_GUIDE.md) をそのまま共有してご利用ください。
- **iPhone SideStore 詳細手順（技術向けメモ）**: [docs/SIDESTORE_GUIDE.md](docs/SIDESTORE_GUIDE.md)

---

## 3. ローカル環境での手動ビルド (`mobile/`)

### Android 実機・APKビルド

```bash
cd mobile
flutter pub get
flutter test
flutter build apk --release
```

生成された `build/app/outputs/flutter-apk/app-release.apk` を Android 端末へインストールできます。

> **Android ツーリング前の推奨設定**
> 端末の「設定 → アプリ → MotoLink Talk → バッテリー」を **「制限なし」** に設定しておくと、長時間の画面オフ走行でも OS による強制終了を防げます。

### iPhone (iOS) 実機ビルド（Mac + Xcode がある場合）

```bash
cd mobile
flutter pub get
flutter build ios
```

Xcode で `mobile/ios/Runner.xcworkspace` を開き、Signing & Capabilities でご自身の Apple Developer Team を設定して実機へインストールしてください（`Info.plist` のマイク・Bluetooth権限および `UIBackgroundModes: audio, voip` は設定済みです）。

